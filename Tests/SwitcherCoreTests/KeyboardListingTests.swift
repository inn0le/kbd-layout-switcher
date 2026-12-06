import Testing

@testable import SwitcherCore

@Suite struct KeyboardListingTests {
    @Test func idsAreReadyToPasteIntoTheConfig() {
        let text = keyboardListing(name: "Example Keyboard", transport: "USB",
                                   vendorID: 0x1234, productID: 0xABCD)
        #expect(text == """
            Example Keyboard (USB)
              keyboard: { vendorID: 0x1234, productID: 0xABCD },
            """)
    }

    @Test func shortIDsArePaddedToFourDigits() {
        #expect(hexID(0x5AC) == "0x05AC")
        #expect(hexID(0) == "0x0000")
        #expect(hexID(0xFFFF) == "0xFFFF")
    }
}
