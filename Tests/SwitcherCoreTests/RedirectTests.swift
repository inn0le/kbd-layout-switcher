import Testing

@testable import SwitcherCore

@Suite struct RedirectTests {
    let blocked = "org.example.keyboardlayout.custom"
    let fallback = "com.apple.keylayout.Dvorak"
    let abc = "com.apple.keylayout.ABC"
    let greek = "com.apple.keylayout.Greek"

    func target(previous: String?, order: [String]) -> String {
        redirectTarget(blocked: blocked, previous: previous, fallback: fallback, order: order)
    }

    @Test func fromOtherLayoutGoesToFallback() {
        #expect(target(previous: abc, order: [abc, fallback, blocked]) == fallback)
    }

    @Test func unknownPreviousGoesToFallback() {
        #expect(target(previous: nil, order: [abc, fallback, blocked]) == fallback)
    }

    @Test func fromFallbackMovesForwardPastBlocked() {
        #expect(target(previous: fallback, order: [fallback, blocked, greek, abc]) == greek)
    }

    @Test func forwardWrapsAroundEnd() {
        // Cycling ABC → fallback → blocked must reach ABC, not bounce back to
        // the fallback.
        #expect(target(previous: fallback, order: [abc, fallback, blocked]) == abc)
    }

    @Test func takesPreviousNeighborWhenNextIsFallback() {
        #expect(target(previous: fallback, order: [abc, blocked, fallback]) == abc)
    }

    @Test func repeatedEntriesInTheOrderAreIgnored() {
        // Without that, the "neighbor" would be the blocked layout itself in
        // the first case and the fallback in the second.
        #expect(target(previous: fallback, order: [blocked, blocked, fallback, abc]) == abc)
        #expect(target(previous: fallback, order: [abc, fallback, blocked, fallback]) == abc)
    }

    @Test func onlyTwoLayoutsStaysOnFallback() {
        #expect(target(previous: fallback, order: [fallback, blocked]) == fallback)
    }

    @Test func blockedMissingFromOrderGoesToFallback() {
        #expect(target(previous: fallback, order: [abc, fallback, greek]) == fallback)
    }
}
