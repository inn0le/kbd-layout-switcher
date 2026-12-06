import Testing

@testable import SwitcherCore

@Suite struct SwitchResultTests {
    /// Runs a plan with canned statuses and records which steps were called.
    func run(_ plan: SwitchPlan, enable: Int32 = 0, select: Int32 = 0, disable: Int32 = 0)
        -> (result: SwitchResult, calls: [String]) {
        var calls: [String] = []
        let result = carryOut(
            plan,
            enable: { calls.append("enable"); return enable },
            select: { calls.append("select"); return select },
            disable: { calls.append("disable"); return disable })
        return (result, calls)
    }

    let everything = SwitchPlan(enableTarget: true, selectTarget: true, disableReplaced: true, blocked: nil)

    @Test func stepsRunInOrderAndTheReplacedLayoutGoesLast() {
        let (result, calls) = run(everything)
        #expect(calls == ["enable", "select", "disable"])
        #expect(result == SwitchResult(enable: 0, select: 0, disable: 0, targetInPlace: true))
    }

    @Test func onlyTheStepsThePlanAsksFor() {
        let plan = SwitchPlan(enableTarget: false, selectTarget: false, disableReplaced: false, blocked: nil)
        let (result, calls) = run(plan)
        #expect(calls.isEmpty)
        #expect(result == SwitchResult(targetInPlace: true))
    }

    @Test func failedEnableLeavesTheReplacedLayoutAlone() {
        let (result, calls) = run(everything, enable: -50)
        #expect(calls == ["enable"])
        #expect(result == SwitchResult(enable: -50))
        #expect(!result.targetInPlace)
    }

    @Test func failedSelectLeavesTheReplacedLayoutAlone() {
        // Otherwise the user would lose the layout they are typing in and
        // get nothing in its place.
        let (result, calls) = run(everything, select: -50)
        #expect(calls == ["enable", "select"])
        #expect(result == SwitchResult(enable: 0, select: -50))
        #expect(!result.targetInPlace)
    }

    @Test func failedDisableStillLeavesTheTargetInPlace() {
        // The user has the layout they need; a leftover entry in the input
        // menu is not a failed switch.
        let (result, calls) = run(everything, disable: -50)
        #expect(calls == ["enable", "select", "disable"])
        #expect(result == SwitchResult(enable: 0, select: 0, disable: -50, targetInPlace: true))
    }
}

@Suite struct BlockAfterFailedSwitchTests {
    let thirdParty = "org.example.keyboardlayout.custom"
    let apple = "com.apple.keylayout.Dvorak"

    @Test func staleBlockOnTheTargetIsLifted() {
        // Left in place, it would bounce the user off the layout that should
        // now be in use, each time they pick it by hand.
        let stale = BlockedLayout(id: thirdParty, fallback: apple)
        #expect(blockAfterFailedSwitch(to: thirdParty, current: stale) == nil)
    }

    @Test func blockOnAnotherLayoutStays() {
        let block = BlockedLayout(id: thirdParty, fallback: apple)
        #expect(blockAfterFailedSwitch(to: apple, current: block) == block)
    }

    @Test func noBlockStaysNoBlock() {
        #expect(blockAfterFailedSwitch(to: thirdParty, current: nil) == nil)
    }
}
