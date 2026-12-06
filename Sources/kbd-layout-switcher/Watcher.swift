import Carbon
import Foundation
import IOKit
import IOKit.hid

import SwitcherCore

enum SwitchOutcome {
    case switched
    /// Nothing was touched: the target is a third-party layout the user
    /// hasn't enabled.
    case skipped
    case failed
}

/// IOKit device events in, input source switches out, and the redirect away
/// from a blocked layout.
///
/// Everything here runs on the main run loop: the IOKit callbacks, the layout
/// change observer and the delayed work items. Once started, a watcher lives
/// until the process exits; a config change restarts the process rather than
/// reconfiguring it.
final class Watcher {
    private let config: Config
    private var blockedLayout: BlockedLayout?   // layout that must not be used right now
    private var lastSelectedID: String?         // previously selected layout
    private var tracker = ConnectionTracker()
    private var pendingDisconnect: DispatchWorkItem?

    init(config: Config) {
        self.config = config
    }

    /// True while a disconnect waits out `disconnectDelay`.
    var hasPendingDisconnect: Bool { pendingDisconnect != nil }

    /// Registers for keyboard and layout events and applies the state the
    /// keyboard is in right now. The caller runs the main run loop.
    func start() {
        let port = IONotificationPortCreate(kIOMainPortDefault)
        CFRunLoopAddSource(CFRunLoopGetMain(),
                           IONotificationPortGetRunLoopSource(port).takeUnretainedValue(),
                           .defaultMode)

        // C callbacks can't capture, so they get the watcher back through the
        // refcon. It is retained here and never released: see the type's note.
        let refcon = Unmanaged.passRetained(self).toOpaque()
        var addIt: io_iterator_t = 0
        var remIt: io_iterator_t = 0
        let addKR = IOServiceAddMatchingNotification(
            port, kIOFirstMatchNotification, keyboardMatching(config.keyboard),
            { refcon, it in Watcher.from(refcon).drain(it, added: true) }, refcon, &addIt)
        let remKR = IOServiceAddMatchingNotification(
            port, kIOTerminatedNotification, keyboardMatching(config.keyboard),
            { refcon, it in Watcher.from(refcon).drain(it, added: false) }, refcon, &remIt)
        // Without these the watcher would run but never react; exit so launchd
        // (KeepAlive) restarts it instead.
        guard addKR == KERN_SUCCESS, remKR == KERN_SUCCESS else {
            log("IOServiceAddMatchingNotification failed: add=\(addKR) remove=\(remKR)")
            exit(1)
        }

        // React when the user switches layouts (menu bar, Ctrl-Space, etc.)
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main) { [self] _ in onSelectionChanged() }

        // Draining arms the notifications and applies the correct state at startup.
        drain(addIt, added: true)
        drain(remIt, added: false)

        log("Watching for keyboard \(hexID(config.keyboard.vendorID)):\(hexID(config.keyboard.productID))")
    }

    private static func from(_ refcon: UnsafeMutableRawPointer?) -> Watcher {
        guard let refcon else { preconditionFailure("IOKit callback without the watcher refcon") }
        return Unmanaged<Watcher>.fromOpaque(refcon).takeUnretainedValue()
    }

    // ---------- Keyboard events ----------

    private func drain(_ it: io_iterator_t, added: Bool) {
        var ids: [UInt64] = []
        while case let s = IOIteratorNext(it), s != 0 {
            var id: UInt64 = 0
            // An entry without an ID can't be tracked; counting it as ID 0
            // would corrupt the set of connected interfaces.
            if IORegistryEntryGetRegistryEntryID(s, &id) == KERN_SUCCESS {
                ids.append(id)
            } else {
                log("Could not read the registry ID of a keyboard interface, ignoring it")
            }
            IOObjectRelease(s)
        }
        // Any device event supersedes a pending disconnect; the tracker re-decides.
        pendingDisconnect?.cancel()
        pendingDisconnect = nil
        handle(added ? tracker.update(added: ids) : tracker.update(removed: ids))
    }

    private func handle(_ action: ConnectionTracker.Action) {
        switch action {
        case .none:
            break
        case let .apply(connected, isStartup):
            apply(connected: connected, isStartup: isStartup)
        case .scheduleDisconnect:
            log("Keyboard gone, confirming in \(config.disconnectDelay)s")
            let work = DispatchWorkItem { [self] in
                pendingDisconnect = nil
                handle(tracker.confirmDisconnect())
            }
            pendingDisconnect = work
            DispatchQueue.main.asyncAfter(deadline: .now() + config.disconnectDelay, execute: work)
        }
    }

    // ---------- Switching ----------

    private func apply(connected: Bool, isStartup: Bool) {
        log(connected ? "Keyboard connected" : "Keyboard disconnected")

        let target = connected ? config.sources.connected : config.sources.disconnected
        let other  = connected ? config.sources.disconnected : config.sources.connected
        switch switchTo(target, from: other) {
        case .failed:
            notifyUser(failureNotification(layoutID: target, logPath: logDisplayPath))
        case .skipped:
            break
        case .switched:
            guard !isStartup else { break }   // no notification for the initial check at login
            notifyUser(switchNotification(connected: connected, layoutName: displayName(target)))
        }
    }

    private func notifyUser(_ text: NotificationText) {
        if config.notifications { notify(text) }
    }

    private func switchTo(_ enableID: String, from disableID: String) -> SwitchOutcome {
        guard let on = inputSource(enableID) else {
            log("Not found: \(enableID)")
            blockedLayout = blockAfterFailedSwitch(to: enableID, current: blockedLayout)
            return .failed
        }
        // A replaced layout that isn't installed must not keep the target from
        // coming back; there is just nothing to disable or block.
        let off = inputSource(disableID)
        if off == nil { log("Not found: \(disableID), nothing to replace") }

        guard let plan = planSwitch(to: enableID, from: disableID, targetEnabled: isEnabled(on),
                                    replacedInstalled: off != nil, current: currentSourceID()) else {
            blockedLayout = nil
            log("\(enableID) is not enabled in Input Sources, switch skipped")
            return .skipped
        }
        if !plan.enableTarget { log("\(enableID) already enabled, skipping enable") }
        if !plan.selectTarget { log("Current layout is not \(disableID), keeping it") }

        let result = carryOut(
            plan,
            enable: { TISEnableInputSource(on) },
            select: { TISSelectInputSource(on) },
            disable: { off.map { TISDisableInputSource($0) } ?? noErr })
        guard result.targetInPlace else {
            log("Switch to \(enableID) failed: enable=\(status(result.enable)) select=\(status(result.select))"
                + "  (0 = OK); \(disableID) left as it is")
            blockedLayout = blockAfterFailedSwitch(to: enableID, current: blockedLayout)
            return .failed
        }
        blockedLayout = plan.blocked
        if let blocked = plan.blocked { log("\(blocked.id) kept enabled but blocked") }

        lastSelectedID = currentSourceID()
        log("enable \(enableID)=\(status(result.enable)) select=\(status(result.select))"
            + " disable \(disableID)=\(status(result.disable))  (0 = OK)")
        // The target is in place, so the switch worked. A replaced layout that
        // couldn't be disabled only stays in the input menu.
        if let code = result.disable, code != 0 {
            log("Could not disable \(disableID); it stays enabled")
        }
        return .switched
    }

    private func status(_ code: Int32?) -> String {
        code.map(String.init) ?? "skipped"
    }

    // ---------- Blocking a layout without disabling it ----------

    private func onSelectionChanged() {
        guard let cur = currentSourceID() else { return }
        log("Selected: \(cur)")
        guard let blocked = blockedLayout, cur == blocked.id else { lastSelectedID = cur; return }

        let previous = lastSelectedID
        // Redirecting while macOS is still finishing its own switch can get
        // overridden and land on another layout, so wait a moment first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            // A keyboard event during the wait may have lifted or changed the
            // block; the layout the user is on could be the wanted one by now.
            guard blockedLayout == blocked, currentSourceID() == blocked.id else { return }
            let target = redirectTarget(blocked: blocked.id, previous: previous,
                                        fallback: blocked.fallback, order: selectableSourceIDs())
            guard let src = inputSource(target) else {
                log("Blocked \(blocked.id), but redirect target \(target) not found")
                return
            }
            let status = TISSelectInputSource(src)
            log("Blocked \(blocked.id), redirected to \(target): select=\(status)  (0 = OK)")
        }
    }
}
