import Foundation

/// The user's settings: one keyboard and the pair of layouts swapped around it.
public struct Config: Equatable, Sendable {
    public struct Keyboard: Equatable, Sendable {
        public var vendorID: Int
        public var productID: Int

        public init(vendorID: Int, productID: Int) {
            self.vendorID = vendorID
            self.productID = productID
        }
    }

    public struct Sources: Equatable, Sendable {
        /// Input source ID used while the keyboard is connected.
        public var connected: String
        /// Input source ID used while it is not.
        public var disconnected: String

        public init(connected: String, disconnected: String) {
            self.connected = connected
            self.disconnected = disconnected
        }
    }

    /// The config directory, relative to the home directory. Fixed on purpose:
    /// launchd doesn't set XDG_CONFIG_HOME, so honoring it would make the agent
    /// and the terminal read different files.
    public static let directoryInHome = ".config/kbd-layout-switcher"
    public static let fileName = "config.json5"

    public var keyboard: Keyboard
    public var sources: Sources
    public var notifications: Bool
    /// Seconds to wait before a disconnect counts, so brief drops cause no switch.
    public var disconnectDelay: Double

    public init(keyboard: Keyboard, sources: Sources, notifications: Bool = true, disconnectDelay: Double = 1.0) {
        self.keyboard = keyboard
        self.sources = sources
        self.notifications = notifications
        self.disconnectDelay = disconnectDelay
    }

    /// Parses JSON5 (plain JSON is JSON5 too) and validates the values.
    public static func decode(_ data: Data) throws(ConfigError) -> Config {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        do {
            return try decoder.decode(Config.self, from: data)
        } catch let error as ConfigError {
            throw error
        } catch let DecodingError.dataCorrupted(context) {
            let detail = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            throw .syntax(detail ?? context.debugDescription)
        } catch {
            throw .syntax(String(describing: error))
        }
    }

    func validate() throws(ConfigError) {
        let ids = [("keyboard.vendorID", keyboard.vendorID), ("keyboard.productID", keyboard.productID)]
        for (key, id) in ids where !(0...0xFFFF).contains(id) {
            throw .outOfRange(key: key, allowed: "0...0xFFFF")
        }
        let layouts = [("sources.connected", sources.connected), ("sources.disconnected", sources.disconnected)]
        for (key, layout) in layouts where layout.isEmpty {
            throw .emptyValue(key: key)
        }
        guard sources.connected != sources.disconnected else { throw .sameSources }
        // The range check also rejects NaN, which JSON5 can spell.
        guard (0...60).contains(disconnectDelay) else {
            throw .outOfRange(key: "disconnectDelay", allowed: "0...60")
        }
    }
}

/// What is wrong with a config file. Keys are dotted paths, e.g. `keyboard.vendorID`.
public enum ConfigError: Error, Equatable, Sendable {
    case syntax(String)
    case missingKey(String)
    /// Reported instead of ignored, so a typo doesn't silently fall back to a default.
    case unknownKey(String)
    /// `key` is empty for the file as a whole.
    case wrongType(key: String, expected: String)
    case outOfRange(key: String, allowed: String)
    case emptyValue(key: String)
    case sameSources

    public var message: String {
        switch self {
        case let .syntax(detail): "not valid JSON5: \(detail)"
        case let .missingKey(key): "\(key) is missing"
        case let .unknownKey(key): "unknown key \(key)"
        case let .wrongType(key, expected):
            key.isEmpty ? "the file must contain \(expected)" : "\(key) must be \(expected)"
        case let .outOfRange(key, allowed): "\(key) must be in \(allowed)"
        case let .emptyValue(key): "\(key) must not be empty"
        case .sameSources: "sources.connected and sources.disconnected must be different layouts"
        }
    }
}

extension Config: Decodable {
    // Decoded by hand rather than synthesized: unknown keys have to be
    // rejected, and every failure reported with its key path.
    public init(from decoder: Decoder) throws {
        let root = try ConfigObject(path: "", keys: ["keyboard", "sources", "notifications", "disconnectDelay"]) {
            try decoder.container(keyedBy: ConfigKey.self)
        }
        let keyboard = try root.object("keyboard", keys: ["vendorID", "productID"])
        let sources = try root.object("sources", keys: ["connected", "disconnected"])
        self.init(
            keyboard: Keyboard(vendorID: try keyboard.required("vendorID", "a whole number"),
                               productID: try keyboard.required("productID", "a whole number")),
            sources: Sources(connected: try sources.required("connected", "a string"),
                             disconnected: try sources.required("disconnected", "a string")),
            notifications: try root.optional("notifications", "true or false") ?? true,
            disconnectDelay: try root.optional("disconnectDelay", "a number") ?? 1.0
        )
        try validate()
    }
}

private struct ConfigKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }

    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// A JSON object together with its key path, so errors can name the key.
private struct ConfigObject {
    let container: KeyedDecodingContainer<ConfigKey>
    let path: String

    init(path: String, keys: [String], _ open: () throws -> KeyedDecodingContainer<ConfigKey>) throws {
        do {
            container = try open()
        } catch {
            throw ConfigError.wrongType(key: path, expected: "an object")
        }
        self.path = path
        // Sorted, so the same file always reports the same key.
        let unknown = container.allKeys.map(\.stringValue).filter { !keys.contains($0) }.sorted()
        if let first = unknown.first { throw ConfigError.unknownKey(keyPath(first)) }
    }

    func keyPath(_ name: String) -> String {
        path.isEmpty ? name : "\(path).\(name)"
    }

    func object(_ name: String, keys: [String]) throws -> ConfigObject {
        guard container.contains(ConfigKey(name)) else { throw ConfigError.missingKey(keyPath(name)) }
        return try ConfigObject(path: keyPath(name), keys: keys) {
            try container.nestedContainer(keyedBy: ConfigKey.self, forKey: ConfigKey(name))
        }
    }

    func optional<T: Decodable>(_ name: String, _ expected: String) throws -> T? {
        guard container.contains(ConfigKey(name)) else { return nil }
        do {
            return try container.decode(T.self, forKey: ConfigKey(name))
        } catch {
            throw ConfigError.wrongType(key: keyPath(name), expected: expected)
        }
    }

    func required<T: Decodable>(_ name: String, _ expected: String) throws -> T {
        guard let value: T = try optional(name, expected) else { throw ConfigError.missingKey(keyPath(name)) }
        return value
    }
}

/// The result of reading the config file.
public enum ConfigLoad: Equatable, Sendable {
    case loaded(Config)
    case missing
    /// Unreadable or not valid; the text says why.
    case invalid(String)
}

public func loadConfig(at url: URL) -> ConfigLoad {
    let data: Data
    do {
        data = try Data(contentsOf: url)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
        return .missing
    } catch {
        return .invalid(withoutFinalPeriod("cannot be read: \(error.localizedDescription)"))
    }
    do {
        return .loaded(try Config.decode(data))
    } catch {
        return .invalid(withoutFinalPeriod(error.message))
    }
}

/// Reasons that come from Foundation are whole sentences, and ours are not.
/// They all get embedded into longer messages, where a period in the middle
/// reads as "…column 1.; waiting for a fix".
private func withoutFinalPeriod(_ text: String) -> String {
    text.hasSuffix(".") ? String(text.dropLast()) : text
}
