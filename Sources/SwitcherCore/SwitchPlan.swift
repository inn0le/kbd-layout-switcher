/// What to do to move from the `replaced` layout to the `target` one.
public struct SwitchPlan: Equatable, Sendable {
    /// Call TISEnableInputSource on the target. Only ever set for an Apple
    /// layout that is disabled: for third-party layouts the call shows a consent
    /// prompt, even when they're already enabled.
    public var enableTarget: Bool
    /// Move the selection. Only if the user is on the layout being replaced;
    /// on any other layout, e.g. ABC, stay put.
    public var selectTarget: Bool
    /// Really disable the replaced layout. Only Apple layouts: re-enabling a
    /// third-party one later would trigger the consent prompt.
    public var disableReplaced: Bool
    /// The third-party layout kept enabled but blocked instead, if any.
    public var blocked: BlockedLayout?

    public init(enableTarget: Bool, selectTarget: Bool, disableReplaced: Bool, blocked: BlockedLayout?) {
        self.enableTarget = enableTarget
        self.selectTarget = selectTarget
        self.disableReplaced = disableReplaced
        self.blocked = blocked
    }
}

/// A layout that stays enabled but must not be used, and the layout to send
/// the user to when they select it: the one that replaced it.
public struct BlockedLayout: Equatable, Sendable {
    public var id: String
    public var fallback: String

    public init(id: String, fallback: String) {
        self.id = id
        self.fallback = fallback
    }
}

/// Returns nil when the switch must be skipped as a whole: the target is a
/// third-party layout that isn't enabled. Enabling it is left to the user
/// (Input Sources in System Settings), and without the target nothing else
/// may change either, or the user would lose the layout being replaced.
///
/// A replaced layout that isn't installed is neither disabled nor blocked,
/// but the target is still brought back.
public func planSwitch(to target: String, from replaced: String, targetEnabled: Bool,
                       replacedInstalled: Bool, current: String?) -> SwitchPlan? {
    guard targetEnabled || isAppleLayout(target) else { return nil }
    let replacedIsApple = isAppleLayout(replaced)
    return SwitchPlan(
        enableTarget: !targetEnabled,
        selectTarget: current == replaced,
        disableReplaced: replacedInstalled && replacedIsApple,
        blocked: replacedInstalled && !replacedIsApple
            ? BlockedLayout(id: replaced, fallback: target) : nil
    )
}

/// What happened to each step of a plan. A status is nil for a step that
/// wasn't run, either because the plan didn't ask for it or because an
/// earlier step failed.
public struct SwitchResult: Equatable, Sendable {
    public var enable: Int32?
    public var select: Int32?
    public var disable: Int32?
    /// The target is enabled and, where the plan asked, selected. Only then
    /// is the replaced layout touched, and only then may it be blocked.
    public var targetInPlace: Bool

    public init(enable: Int32? = nil, select: Int32? = nil, disable: Int32? = nil, targetInPlace: Bool = false) {
        self.enable = enable
        self.select = select
        self.disable = disable
        self.targetInPlace = targetInPlace
    }
}

/// The block to keep after a switch to `target` failed before the target was
/// in place. A block left over from the previous keyboard state may sit on the
/// very layout that should now be in use; kept, it would bounce the user off
/// that layout each time they pick it by hand. Any other block stays.
public func blockAfterFailedSwitch(to target: String, current: BlockedLayout?) -> BlockedLayout? {
    current?.id == target ? nil : current
}

/// Runs the steps of `plan` in order and stops at the first failure of the
/// target's steps. Each closure returns a status, 0 for success.
///
/// The replaced layout is disabled last, and not at all unless the target is
/// in place: otherwise a failed switch would take away the layout the user is
/// typing in and leave them with neither of the pair.
public func carryOut(_ plan: SwitchPlan, enable: () -> Int32, select: () -> Int32,
                     disable: () -> Int32) -> SwitchResult {
    var result = SwitchResult()
    if plan.enableTarget {
        result.enable = enable()
        guard result.enable == 0 else { return result }
    }
    if plan.selectTarget {
        result.select = select()
        guard result.select == 0 else { return result }
    }
    result.targetInPlace = true
    if plan.disableReplaced { result.disable = disable() }
    return result
}

func isAppleLayout(_ id: String) -> Bool {
    id.hasPrefix("com.apple.")
}
