/// One keyboard as the `keyboards` command prints it: a line naming it, then
/// its IDs written as the `keyboard` entry of the config file, ready to paste.
public func keyboardListing(name: String, transport: String, vendorID: Int, productID: Int) -> String {
    """
    \(name) (\(transport))
      keyboard: { vendorID: \(hexID(vendorID)), productID: \(hexID(productID)) },
    """
}

/// USB IDs are 16-bit and conventionally shown as four hex digits.
public func hexID(_ id: Int) -> String {
    let digits = String(id, radix: 16, uppercase: true)
    return "0x" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits
}
