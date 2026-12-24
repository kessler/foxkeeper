import Foundation

/// Firefox's default values, from the files inside Firefox.app. Many defaults are compiled into Firefox itself;
/// the catalog fills those in for the settings it knows. The rest are missing, and callers must treat them as unknown.
public struct FirefoxDefaults: Equatable, Sendable {
    public var values: [String: PrefValue]
    /// These stay in prefs.js even when they equal the default.
    public var sticky: Set<String>
    public init(values: [String: PrefValue] = [:], sticky: Set<String> = []) { self.values = values; self.sticky = sticky }

    public static func read(app: URL) throws -> FirefoxDefaults {
        let resources = app.appending(path: "Contents/Resources")
        // Later files win, as in Firefox.
        let text = try OmniArchive.text(resources.appending(path: "omni.ja"), ["greprefs.js", "defaults/pref/*.js"])
            + "\n" + OmniArchive.text(resources.appending(path: "browser/omni.ja"), ["defaults/preferences/*.js"])
        return from(text)
    }

    static func from(_ text: String) -> FirefoxDefaults {
        let parsed = PrefParser.parse(text)
        return FirefoxDefaults(values: Catalog.compiledDefaults.merging(parsed.values) { $1 }, sticky: Set(parsed.statements.filter { $0.kind == .stickyPref }.map(\.name)))
    }
}
