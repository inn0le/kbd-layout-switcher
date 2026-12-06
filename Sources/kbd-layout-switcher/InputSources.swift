// Text Input Sources (TIS) lookups. Stateless: what to do with the answers is
// decided in SwitcherCore and carried out in Watcher.swift.

import Carbon
import Foundation

import SwitcherCore

func layoutState(_ id: String) -> LayoutState {
    guard let source = inputSource(id) else { return LayoutState(installed: false, enabled: false) }
    return LayoutState(installed: true, enabled: isEnabled(source))
}

func inputSource(_ id: String) -> TISInputSource? {
    let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
    let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
    return list?.first
}

func isEnabled(_ src: TISInputSource) -> Bool {
    guard let p = TISGetInputSourceProperty(src, kTISPropertyInputSourceIsEnabled) else { return false }
    return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(p).takeUnretainedValue())
}

func sourceID(_ src: TISInputSource) -> String? {
    guard let p = TISGetInputSourceProperty(src, kTISPropertyInputSourceID) else { return nil }
    return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
}

func currentSourceID() -> String? {
    // The result is an implicitly unwrapped optional; without a GUI session
    // it may well be nil, and the callers all cope with "unknown".
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
    return sourceID(source)
}

// Human-readable name of an input source, e.g. "U.S." or "German".
func displayName(_ id: String) -> String {
    guard let src = inputSource(id),
          let p = TISGetInputSourceProperty(src, kTISPropertyLocalizedName) else { return id }
    return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
}

// Enabled, selectable layouts. Assumed to come in Input Sources order, which
// redirectTarget relies on for picking a neighbor (TIS doesn't document it).
func selectableSourceIDs() -> [String] {
    let filter: [String: Any] = [
        kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
        kTISPropertyInputSourceIsSelectCapable as String: kCFBooleanTrue as Any,
    ]
    guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?
        .takeRetainedValue() as? [TISInputSource] else { return [] }
    return list.compactMap(sourceID)
}

/// The `sources` command; returns the exit status.
func listSources() -> Int32 {
    let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String] as CFDictionary
    guard let all = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] else {
        fputs("kbd-layout-switcher sources: cannot list input sources\n", stderr)
        return 1
    }
    // TIS lists some input sources twice.
    var seen = Set<String>()
    for id in all.compactMap(sourceID) where seen.insert(id).inserted {
        print(id)
    }
    return 0
}
