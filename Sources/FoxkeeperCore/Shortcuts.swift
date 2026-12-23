import Foundation

/// Firefox's custom keyboard shortcuts (`customKeys.json`): key id -> modifiers and key. An empty entry
/// means the shortcut is switched off.
public struct Shortcuts: Codable, Equatable, Sendable {
    public var keys: [String: [String: String]]
    public init(keys: [String: [String: String]] = [:]) { self.keys = keys }

    public init(from decoder: Decoder) throws { keys = try decoder.singleValueContainer().decode([String: [String: String]].self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(keys) }

    public struct Unreadable: Error, CustomStringConvertible { public var description: String }

    static func read(_ url: URL) throws -> Shortcuts? {
        guard let text = try Files.readIfPresent(url) else { return nil }
        do { return try JSONDecoder().decode(Shortcuts.self, from: Data(text.utf8)) } catch {
            throw Unreadable(description: "can't read the shortcuts in \(url.path)")
        }
    }

    func data() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    public enum Status: Equatable, Sendable {
        /// There are no master shortcuts.
        case notManaged
        case inSync
        case notApplied
        /// Waiting for the profile to close.
        case waiting
        /// Changed in Firefox since we wrote them, or the profile had its own. Never overwritten without asking.
        case different
    }

    static func status(master: Shortcuts?, profile: Shortcuts?, applied: Shortcuts?, pending: Bool) -> Status {
        guard let master else { return .notManaged }
        let own = profile ?? Shortcuts()
        if own == master { return .inSync }
        if pending { return .waiting }
        return own == (applied ?? Shortcuts()) ? .notApplied : .different
    }
}
