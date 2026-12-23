import Foundation

/// One `user_pref(…);` style statement, with its place in the text so it can be edited in place.
public struct PrefStatement: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case userPref = "user_pref"
        /// Foxkeeper only: ignore master, use Firefox's own default.
        case firefoxDefault = "firefox_default"
        /// Foxkeeper only: planned, not supported yet.
        case setOnce = "set_once"
        /// Firefox's own default files.
        case pref = "pref"
        case stickyPref = "sticky_pref"

        var takesValue: Bool { self != .firefoxDefault }
    }
    public var kind: Kind
    public var name: String
    public var value: PrefValue?
    public var line: Int
    /// UTF-8 offsets of the whole statement, including the semicolon.
    public var range: Range<Int>
    /// UTF-8 offsets of the value.
    public var valueRange: Range<Int>?
}

public struct PrefProblem: Equatable, Hashable, Sendable, CustomStringConvertible {
    public enum Severity: Sendable { case warning, error }
    public var line: Int
    public var message: String
    public var severity: Severity
    public init(line: Int, message: String, severity: Severity) {
        self.line = line; self.message = message; self.severity = severity
    }
    public var description: String { "line \(line): \(message)" }
}

public struct ParsedPrefs: Equatable, Sendable {
    public var statements: [PrefStatement] = []
    public var problems: [PrefProblem] = []
    public var errors: [PrefProblem] { problems.filter { $0.severity == .error } }

    /// Final value per name; the last line wins, as in Firefox.
    public var values: [String: PrefValue] {
        var out: [String: PrefValue] = [:]
        for s in statements { if let v = s.value { out[s.name] = v } }
        return out
    }
}

/// Parses Firefox pref syntax: prefs.js, user.js, Firefox's default files and Foxkeeper's settings files.
/// Unlike Firefox, which skips a broken line almost silently, every problem is reported.
public struct PrefParser {
    private struct Failure: Error { var message: String; var line: Int }

    private let b: [UInt8]
    private var i = 0
    private var line = 1

    private init(_ text: String) { b = Array(text.utf8) }

    public static func parse(_ text: String) -> ParsedPrefs {
        var p = PrefParser(text)
        return p.run()
    }

    private mutating func run() -> ParsedPrefs {
        var out = ParsedPrefs()
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { i = 3 }
        while true {
            do {
                try skipSpace()
                guard i < b.count else { break }
                out.statements.append(try statement())
            } catch let f as Failure {
                out.problems.append(PrefProblem(line: f.line, message: f.message, severity: .error))
                recover()
            } catch { fatalError("unexpected error: \(error)") }
        }
        return out
    }

    /// Continue on the next line, or after the next semicolon, whichever comes first.
    private mutating func recover() {
        while i < b.count {
            let c = b[i]
            advance()
            if c == UInt8(ascii: "\n") || c == UInt8(ascii: ";") { return }
        }
    }

    private mutating func advance() {
        if b[i] == UInt8(ascii: "\n") { line += 1 }
        i += 1
    }

    private func peek(_ offset: Int = 0) -> UInt8? { i + offset < b.count ? b[i + offset] : nil }

    private mutating func skipSpace() throws {
        while let c = peek() {
            switch c {
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r"), UInt8(ascii: "\n"), 0x0B, 0x0C:
                advance()
            case UInt8(ascii: "#"):
                while let d = peek(), d != UInt8(ascii: "\n") { _ = d; advance() }
            case UInt8(ascii: "/") where peek(1) == UInt8(ascii: "/"):
                while let d = peek(), d != UInt8(ascii: "\n") { _ = d; advance() }
            case UInt8(ascii: "/") where peek(1) == UInt8(ascii: "*"):
                let start = line
                advance(); advance()
                while !(peek() == UInt8(ascii: "*") && peek(1) == UInt8(ascii: "/")) {
                    guard i < b.count else { throw Failure(message: "this comment is never closed with */", line: start) }
                    advance()
                }
                advance(); advance()
            default:
                return
            }
        }
    }

    private mutating func expect(_ c: Character, after what: String) throws {
        let at = line
        try skipSpace()
        guard peek() == c.asciiValue else { throw Failure(message: "expected \"\(c)\" after \(what)", line: at) }
        advance()
    }

    private mutating func word() -> String {
        let start = i
        while let c = peek(), c == UInt8(ascii: "_") || (c | 0x20 >= UInt8(ascii: "a") && c | 0x20 <= UInt8(ascii: "z")) { advance() }
        return String(decoding: b[start..<i], as: UTF8.self)
    }

    private mutating func statement() throws -> PrefStatement {
        let start = i, startLine = line
        let w = word()
        guard !w.isEmpty else { throw Failure(message: "expected a setting, such as user_pref(\"name\", value);", line: line) }
        guard let kind = PrefStatement.Kind(rawValue: w) else { throw Failure(message: "unknown function \"\(w)\"", line: line) }
        try expect("(", after: w)
        try skipSpace()
        guard peek() == UInt8(ascii: "\"") || peek() == UInt8(ascii: "'") else {
            throw Failure(message: "expected a setting name in quotes", line: line)
        }
        let name = try string()
        guard !name.isEmpty else { throw Failure(message: "the setting name is empty", line: startLine) }
        var v: PrefValue?
        var valueRange: Range<Int>?
        if kind.takesValue {
            try expect(",", after: "the setting name")
            try skipSpace()
            let vStart = i
            v = try value()
            valueRange = vStart..<i
            // Firefox's default files can add attributes: pref("a", 1, sticky, locked);
            if kind == .pref || kind == .stickyPref {
                try skipSpace()
                while peek() == UInt8(ascii: ",") { advance(); try skipSpace(); _ = word(); try skipSpace() }
            }
        }
        try expect(")", after: kind.takesValue ? "the value" : "the setting name")
        try expect(";", after: "\")\"")
        return PrefStatement(kind: kind, name: name, value: v, line: startLine, range: start..<i, valueRange: valueRange)
    }

    private mutating func value() throws -> PrefValue {
        guard let c = peek() else { throw Failure(message: "the value is missing", line: line) }
        if c == UInt8(ascii: "\"") || c == UInt8(ascii: "'") { return .string(try string()) }
        let start = i
        if c == UInt8(ascii: "-") || c == UInt8(ascii: "+") || (c >= 0x30 && c <= 0x39) {
            advance()
            while let d = peek(), d >= 0x30 && d <= 0x39 { _ = d; advance() }
            let s = String(decoding: b[start..<i], as: UTF8.self)
            if peek() == UInt8(ascii: ".") { throw Failure(message: "Firefox settings can't be decimals; put the number in quotes", line: line) }
            guard let n = Int32(s) else { throw Failure(message: "\"\(s)\" is not a number Firefox can store", line: line) }
            return .int(n)
        }
        switch word() {
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "": throw Failure(message: "the value is missing", line: line)
        case let w: throw Failure(message: "\"\(w)\" is not a value; text needs quotes", line: line)
        }
    }

    private mutating func string() throws -> String {
        let quote = b[i], startLine = line
        advance()
        var out: [UInt8] = []
        var units: [UInt16] = []  // \u escapes, joined so surrogate pairs work
        func flushed(_ units: [UInt16]) -> [UInt8] { Array(String(decoding: units, as: UTF16.self).utf8) }
        while true {
            guard let c = peek(), c != UInt8(ascii: "\n") else { throw Failure(message: "this text is missing its closing quote", line: startLine) }
            advance()
            if c == UInt8(ascii: "\\"), peek() == UInt8(ascii: "u") {
                advance()
                units.append(UInt16(try hex(4)))
                continue
            }
            if !units.isEmpty { out += flushed(units); units = [] }
            if c == quote { return String(decoding: out, as: UTF8.self) }
            guard c == UInt8(ascii: "\\") else { out.append(c); continue }
            guard let e = peek() else { continue }
            advance()
            switch e {
            case UInt8(ascii: "n"): out.append(0x0A)
            case UInt8(ascii: "r"): out.append(0x0D)
            case UInt8(ascii: "\""), UInt8(ascii: "'"), UInt8(ascii: "\\"): out.append(e)
            case UInt8(ascii: "x"): out += Array(String(UnicodeScalar(UInt8(try hex(2)))).utf8)
            default: throw Failure(message: "unknown escape \"\\\(String(decoding: [e], as: UTF8.self))\"; write \\\\ for a backslash", line: line)
            }
        }
    }

    private mutating func hex(_ digits: Int) throws -> UInt32 {
        guard i + digits <= b.count, let n = UInt32(String(decoding: b[i..<i + digits], as: UTF8.self), radix: 16) else {
            throw Failure(message: "expected \(digits) hexadecimal digits", line: line)
        }
        i += digits
        return n
    }
}
