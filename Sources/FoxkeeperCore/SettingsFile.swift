import Foundation

/// The text of master.js or an override file. Edits change one setting and leave comments,
/// order and formatting alone.
public struct SettingsFile: Equatable, Sendable {
    public enum Role: Sendable { case master, override }

    public enum Entry: Equatable, Sendable {
        case value(PrefValue)
        case firefoxDefault
    }

    public private(set) var text: String
    public let role: Role
    public private(set) var parsed: ParsedPrefs

    public init(text: String, role: Role) {
        self.text = text
        self.role = role
        parsed = Self.check(text, role)
    }

    public var problems: [PrefProblem] { parsed.problems }
    public var errors: [PrefProblem] { parsed.errors }

    /// What the file says about each setting; the last line wins.
    public var entries: [String: Entry] {
        var out: [String: Entry] = [:]
        for s in parsed.statements {
            switch s.kind {
            case .firefoxDefault: out[s.name] = .firefoxDefault
            case .userPref: if let v = s.value { out[s.name] = .value(v) }
            default: break
            }
        }
        return out
    }

    /// Changes the setting in place, or adds it at the end.
    public mutating func set(_ name: String, to entry: Entry) {
        let line: String
        switch entry {
        case .value(let v): line = "user_pref(\(PrefValue.quote(name)), \(v.literal));"
        case .firefoxDefault: line = "firefox_default(\(PrefValue.quote(name)));"
        }
        var bytes = Array(text.utf8)
        if let s = parsed.statements.last(where: { $0.name == name && $0.kind != .setOnce }) {
            if case .value(let v) = entry, s.kind == .userPref, let r = s.valueRange {
                bytes.replaceSubrange(r, with: Array(v.literal.utf8))
            } else {
                bytes.replaceSubrange(s.range, with: Array(line.utf8))
            }
        } else {
            if let last = bytes.last, last != UInt8(ascii: "\n") { bytes.append(UInt8(ascii: "\n")) }
            bytes += Array((line + "\n").utf8)
        }
        update(bytes)
    }

    /// Removes every line that sets it, with the comment on the same line.
    public mutating func remove(_ name: String) {
        while let s = parsed.statements.last(where: { $0.name == name }) {
            var bytes = Array(text.utf8)
            bytes.removeSubrange(rangeToRemove(s, in: bytes))
            update(bytes)
        }
    }

    private func rangeToRemove(_ s: PrefStatement, in bytes: [UInt8]) -> Range<Int> {
        let nl = UInt8(ascii: "\n")
        let lineStart = bytes[..<s.range.lowerBound].lastIndex(of: nl).map { $0 + 1 } ?? 0
        let lineEnd = bytes[s.range.upperBound...].firstIndex(of: nl).map { $0 + 1 } ?? bytes.count
        let before = String(decoding: bytes[lineStart..<s.range.lowerBound], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        let after = String(decoding: bytes[s.range.upperBound..<lineEnd], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let onlyComment = after.isEmpty || after.hasPrefix("//") || after.hasPrefix("#") || (after.hasPrefix("/*") && after.hasSuffix("*/") && after.count(of: "*/") == 1)
        return before.isEmpty && onlyComment ? lineStart..<lineEnd : s.range
    }

    private mutating func update(_ bytes: [UInt8]) {
        text = String(decoding: bytes, as: UTF8.self)
        parsed = Self.check(text, role)
    }

    private static func check(_ text: String, _ role: Role) -> ParsedPrefs {
        var p = PrefParser.parse(text)
        var seen: [String: Int] = [:]
        for s in p.statements {
            switch s.kind {
            case .pref, .stickyPref:
                p.problems.append(PrefProblem(line: s.line, message: "use user_pref instead of \(s.kind.rawValue)", severity: .error))
            case .setOnce:
                p.problems.append(PrefProblem(line: s.line, message: "set_once isn't supported yet", severity: .error))
            case .firefoxDefault where role == .master:
                p.problems.append(PrefProblem(line: s.line, message: "firefox_default only works in a profile's file; to use Firefox's default everywhere, delete the setting", severity: .error))
            default: break
            }
            if let first = seen[s.name] {
                p.problems.append(PrefProblem(line: s.line, message: "\(s.name) is already set on line \(first); this line wins", severity: .warning))
            }
            seen[s.name] = s.line
        }
        p.problems.sort { $0.line < $1.line }
        return p
    }
}

extension String {
    func count(of part: String) -> Int { components(separatedBy: part).count - 1 }
}
