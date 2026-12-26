import Foundation

/// The wording of Firefox's own settings pages, read from the installed Firefox so it always matches.
public struct FirefoxLabels: Equatable, Sendable {
    public struct Text: Equatable, Sendable { public var label: String?; public var description: String? }
    public var texts: [String: Text]
    public init(texts: [String: Text] = [:]) { self.texts = texts }

    public static func read(app: URL) throws -> FirefoxLabels {
        let resources = app.appending(path: "Contents/Resources")
        // The names of Firefox's products are in the other archive.
        return from(try OmniArchive.text(resources.appending(path: "omni.ja"), ["localization/en-US/toolkit/branding/*.ftl"])
            + "\n" + OmniArchive.text(resources.appending(path: "browser/omni.ja"), ["localization/en-US/*.ftl"]))
    }

    /// The part of Fluent these files need: messages with attributes. Texts with plurals or variables are left out.
    static func from(_ ftl: String) -> FirefoxLabels {
        var terms: [String: String] = [:]
        var messages: [String: [String: String]] = [:]
        var id = "", key = ""
        for raw in ftl.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            guard let first = line.first else { continue }
            if first == "#" { id = ""; continue }
            let t = line.trimmingCharacters(in: .whitespaces)
            if first.isLetter || first == "-" {
                guard let eq = line.firstIndex(of: "=") else { id = ""; continue }
                id = line[..<eq].trimmingCharacters(in: .whitespaces)
                key = "value"
                let v = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if id.hasPrefix("-") { terms[id] = v; id = ""; continue }
                messages[id] = v.isEmpty ? [:] : [key: v]
            } else if !id.isEmpty {
                if t.hasPrefix("."), let eq = t.firstIndex(of: "=") {
                    key = t[t.index(after: t.startIndex)..<eq].trimmingCharacters(in: .whitespaces)
                    messages[id, default: [:]][key] = t[t.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                } else { messages[id, default: [:]][key] = [messages[id]?[key], t].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }
            }
        }
        func label(_ m: [String: String]) -> String? { m["label"] ?? m["heading"] ?? m["aria-label"] ?? m["value"] }
        func resolve(_ s: String?, _ depth: Int = 0) -> String? {
            guard var s, !s.isEmpty else { return nil }
            // A label that is another label: "{ httpsonly-group.label }".
            if depth < 3, let m = s.wholeMatch(of: /\{\s*([a-z][a-zA-Z0-9-]*)(\.[a-z-]+)?\s*\}/), let other = messages[String(m.1)] { return resolve(label(other), depth + 1) }
            while let r = s.range(of: #"\{\s*-[a-z0-9-]+\s*\}"#, options: .regularExpression) {
                let term = s[r].trimmingCharacters(in: CharacterSet(charactersIn: "{} "))
                // Some names live elsewhere in Firefox: "-firefox-home-brand-name" -> "Firefox Home".
                s.replaceSubrange(r, with: terms[term].flatMap { $0.isEmpty ? nil : $0 } ?? term.dropFirst().replacingOccurrences(of: "-brand-name", with: "").split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " "))
            }
            return s.contains("{") || s.contains("<") ? nil : s
        }
        return FirefoxLabels(texts: messages.mapValues { m in
            Text(label: resolve(label(m)), description: resolve(m["description"] ?? m["message"]))
        })
    }
}

/// Firefox packs its files in omni.ja, a zip that Foundation can't read. The system's unzip can.
enum OmniArchive {
    struct ReadError: Error, CustomStringConvertible { var description: String }

    static func text(_ archive: URL, _ patterns: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/unzip")
        p.arguments = ["-p", archive.path] + patterns
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = try out.fileHandleForReading.readToEnd() ?? Data()
        p.waitUntilExit()
        // unzip warns (exit 1 or 2) about Firefox's archive layout but extracts correctly.
        guard p.terminationStatus <= 2, !data.isEmpty else {
            throw ReadError(description: "can't read \(archive.path) (unzip exit \(p.terminationStatus))")
        }
        return String(decoding: data, as: UTF8.self)
    }
}
