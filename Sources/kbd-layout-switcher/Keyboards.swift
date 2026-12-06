import Foundation
import IOKit
import IOKit.hid

import SwitcherCore

func prop(_ s: io_service_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(s, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

/// The `keyboards` command; returns the exit status. A failed query is an
/// error, not an empty list: that would read as "no keyboard connected".
func listKeyboards() -> Int32 {
    let m = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary
    m[kIOHIDPrimaryUsagePageKey] = kHIDPage_GenericDesktop
    m[kIOHIDPrimaryUsageKey] = kHIDUsage_GD_Keyboard
    var it: io_iterator_t = 0
    let status = IOServiceGetMatchingServices(kIOMainPortDefault, m as CFDictionary, &it)
    guard status == KERN_SUCCESS else {
        fputs("kbd-layout-switcher keyboards: cannot list HID devices (IOKit status \(status))\n", stderr)
        return 1
    }
    while case let s = IOIteratorNext(it), s != 0 {
        let name = prop(s, kIOHIDProductKey) as? String ?? "?"
        let vid = prop(s, kIOHIDVendorIDKey) as? Int ?? 0
        let pid = prop(s, kIOHIDProductIDKey) as? Int ?? 0
        let transport = prop(s, kIOHIDTransportKey) as? String ?? "?"
        print(keyboardListing(name: name, transport: transport, vendorID: vid, productID: pid))
        IOObjectRelease(s)
    }
    IOObjectRelease(it)
    return 0
}

// Matches every HID interface of the keyboard, not only the one that reports
// itself as a keyboard: the watcher counts them all.
func keyboardMatching(_ keyboard: Config.Keyboard) -> CFDictionary {
    let m = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary
    m[kIOHIDVendorIDKey] = keyboard.vendorID
    m[kIOHIDProductIDKey] = keyboard.productID
    return m as CFDictionary
}

func isKeyboardConnected(_ keyboard: Config.Keyboard) -> Bool {
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, keyboardMatching(keyboard), &it) == KERN_SUCCESS else {
        return false
    }
    defer { IOObjectRelease(it) }
    let first = IOIteratorNext(it)
    guard first != 0 else { return false }
    IOObjectRelease(first)
    return true
}
