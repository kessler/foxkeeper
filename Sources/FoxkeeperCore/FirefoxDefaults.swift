import Foundation

/// Firefox's default values, as far as they are published in files inside Firefox.app. Many defaults are
/// compiled into Firefox itself; those are missing here, and callers must treat them as unknown.
public struct FirefoxDefaults: Equatable, Sendable {
    public var values: [String: PrefValue]
    /// These stay in prefs.js even when they equal the default.
    public var sticky: Set<String>
    public init(values: [String: PrefValue] = [:], sticky: Set<String> = []) { self.values = values; self.sticky = sticky }

    public struct ReadError: Error, CustomStringConvertible { public var description: String }

    public static func read(app: URL) throws -> FirefoxDefaults {
        let resources = app.appending(path: "Contents/Resources")
        // Later files win, as in Firefox.
        let text = try unzip(resources.appending(path: "omni.ja"), ["greprefs.js", "defaults/pref/*.js"])
            + "\n" + unzip(resources.appending(path: "browser/omni.ja"), ["defaults/preferences/*.js"])
        return from(text)
    }

    static func from(_ text: String) -> FirefoxDefaults {
        let parsed = PrefParser.parse(text)
        return FirefoxDefaults(values: parsed.values, sticky: Set(parsed.statements.filter { $0.kind == .stickyPref }.map(\.name)))
    }

    /// Foundation can't read zip files; the system's unzip can, including Firefox's reordered ones.
    private static func unzip(_ archive: URL, _ patterns: [String]) throws -> String {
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
            throw ReadError(description: "can't read Firefox's defaults from \(archive.path) (unzip exit \(p.terminationStatus))")
        }
        return String(decoding: data, as: UTF8.self)
    }
}
