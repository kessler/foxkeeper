import Foundation

/// A Firefox pref value. Firefox knows only these three types.
public enum PrefValue: Hashable, Sendable {
    case bool(Bool)
    case int(Int32)
    case string(String)

    /// As written in a settings file or user.js.
    public var literal: String {
        switch self {
        case .bool(let b): return b ? "true" : "false"
        case .int(let i): return String(i)
        case .string(let s): return Self.quote(s)
        }
    }

    /// As shown to the user.
    public var display: String {
        if case .string(let s) = self { return s.isEmpty ? "(empty)" : s }
        return literal
    }

    public var typeName: String {
        switch self {
        case .bool: return "true/false"
        case .int: return "number"
        case .string: return "text"
        }
    }

    public static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            default:
                if u.value < 0x20 { out += String(format: "\\x%02X", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }
}

extension PrefValue: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let i = try? c.decode(Int32.self) { self = .int(i); return }
        self = .string(try c.decode(String.self))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let b): try c.encode(b)
        case .int(let i): try c.encode(i)
        case .string(let s): try c.encode(s)
        }
    }
}
