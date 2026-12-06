import Testing

@testable import SwitcherCore

@Suite struct SwitchPlanTests {
    let thirdParty = "org.example.keyboardlayout.custom"
    let otherThirdParty = "org.example.keyboardlayout.other"
    let apple = "com.apple.keylayout.Dvorak"
    let abc = "com.apple.keylayout.ABC"

    @Test func appleReplacedIsDisabled() {
        let plan = planSwitch(to: thirdParty, from: apple, targetEnabled: true,
                              replacedInstalled: true, current: apple)
        #expect(plan == SwitchPlan(enableTarget: false, selectTarget: true, disableReplaced: true, blocked: nil))
    }

    @Test func thirdPartyReplacedIsBlockedInsteadOfDisabled() {
        let plan = planSwitch(to: apple, from: thirdParty, targetEnabled: false,
                              replacedInstalled: true, current: thirdParty)
        #expect(plan == SwitchPlan(enableTarget: true, selectTarget: true, disableReplaced: false,
                                   blocked: BlockedLayout(id: thirdParty, fallback: apple)))
    }

    @Test func alreadyEnabledTargetIsNotEnabledAgain() {
        // Enabling a third-party layout prompts even when it's already enabled.
        let plan = planSwitch(to: thirdParty, from: apple, targetEnabled: true,
                              replacedInstalled: true, current: apple)
        #expect(plan?.enableTarget == false)
    }

    @Test func alreadyEnabledAppleTargetIsNotEnabledAgain() {
        let plan = planSwitch(to: apple, from: thirdParty, targetEnabled: true,
                              replacedInstalled: true, current: thirdParty)
        #expect(plan?.enableTarget == false)
    }

    @Test func disabledAppleTargetIsEnabled() {
        let plan = planSwitch(to: apple, from: thirdParty, targetEnabled: false,
                              replacedInstalled: true, current: abc)
        #expect(plan?.enableTarget == true)
    }

    @Test(arguments: ["com.apple.keylayout.Dvorak", "com.apple.keylayout.ABC", nil])
    func disabledThirdPartyTargetSkipsSwitch(current: String?) {
        // Never enabled by us: no selection, no disabling, no blocking either.
        #expect(planSwitch(to: thirdParty, from: apple, targetEnabled: false,
                           replacedInstalled: true, current: current) == nil)
    }

    @Test(arguments: ["com.apple.keylayout.ABC", nil])
    func otherCurrentLayoutIsKept(current: String?) {
        let plan = planSwitch(to: thirdParty, from: apple, targetEnabled: true,
                              replacedInstalled: true, current: current)
        #expect(plan?.selectTarget == false)
    }

    @Test func twoThirdPartyLayoutsFallBackToTarget() {
        // The fallback must be the target, never the layout being blocked.
        let connecting = planSwitch(to: thirdParty, from: otherThirdParty, targetEnabled: true,
                                    replacedInstalled: true, current: otherThirdParty)
        #expect(connecting?.blocked == BlockedLayout(id: otherThirdParty, fallback: thirdParty))

        let disconnecting = planSwitch(to: otherThirdParty, from: thirdParty, targetEnabled: true,
                                       replacedInstalled: true, current: thirdParty)
        #expect(disconnecting?.blocked == BlockedLayout(id: thirdParty, fallback: otherThirdParty))
    }

    @Test func missingThirdPartyReplacedStillBringsTargetBack() {
        let plan = planSwitch(to: apple, from: thirdParty, targetEnabled: false,
                              replacedInstalled: false, current: abc)
        #expect(plan == SwitchPlan(enableTarget: true, selectTarget: false, disableReplaced: false, blocked: nil))
    }

    @Test func missingAppleReplacedIsNotDisabled() {
        let plan = planSwitch(to: thirdParty, from: apple, targetEnabled: true,
                              replacedInstalled: false, current: abc)
        #expect(plan == SwitchPlan(enableTarget: false, selectTarget: false, disableReplaced: false, blocked: nil))
    }
}
