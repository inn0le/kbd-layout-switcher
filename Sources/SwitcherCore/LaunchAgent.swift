import Foundation

/// The launchd agent definition that runs the watcher in the background.
public struct LaunchAgent: Equatable, Sendable {
    /// The launchd label, and the name of the plist and the log file.
    public static let label = "kbd-layout-switcher"

    /// The executable to start. Must be absolute: launchd runs agents with
    /// "/" as the working directory.
    public var program: String
    /// Receives both stdout and stderr. Must be absolute: launchd doesn't
    /// expand "~".
    public var logPath: String

    public init(program: String, logPath: String) {
        self.program = program
        self.logPath = logPath
    }

    /// The property list. RunAtLoad starts the watcher at login; KeepAlive
    /// restarts it after any exit, which is what the self-restart on an
    /// upgrade or a config change relies on.
    public func render() throws(LaunchAgentError) -> String {
        for (name, path) in [("program", program), ("log", logPath)] {
            guard path.hasPrefix("/") else { throw .notAbsolute(name: name, path: path) }
            // A control character can't be written into XML; whatever replaced
            // it would quietly name a different path.
            guard !path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                throw .notRepresentable(name: name, path: path)
            }
        }
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
            \t<key>Label</key>
            \t<string>\(Self.label)</string>
            \t<key>ProgramArguments</key>
            \t<array>
            \t\t<string>\(xmlEscaped(program))</string>
            \t\t<string>run</string>
            \t</array>
            \t<key>RunAtLoad</key>
            \t<true/>
            \t<key>KeepAlive</key>
            \t<true/>
            \t<key>StandardOutPath</key>
            \t<string>\(xmlEscaped(logPath))</string>
            \t<key>StandardErrorPath</key>
            \t<string>\(xmlEscaped(logPath))</string>
            </dict>
            </plist>

            """
    }
}

public enum LaunchAgentError: Error, Equatable, Sendable {
    case notAbsolute(name: String, path: String)
    case notRepresentable(name: String, path: String)

    public var message: String {
        switch self {
        case let .notAbsolute(name, path): "the \(name) path \"\(path)\" is not absolute"
        case let .notRepresentable(name, path):
            "the \(name) path \"\(path)\" contains characters a property list cannot hold"
        }
    }
}

private func xmlEscaped(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
}
