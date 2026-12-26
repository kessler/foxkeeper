import Foundation

/// What Foxkeeper remembers between runs. What is applied is read from each user.js itself, so the two can't disagree.
public struct AppState: Codable, Equatable, Sendable {
    /// A setting's value before Foxkeeper managed it; nil if it wasn't set.
    public struct Earlier: Codable, Equatable, Sendable { public var value: PrefValue? }

    /// A setting that was dropped and still has to be put back in prefs.js.
    public struct Cleanup: Codable, Equatable, Sendable {
        public var earlier: PrefValue?
        /// Only put back if the profile still has this value. nil: always (`firefox_default`).
        public var applied: PrefValue?
    }

    public struct Profile: Codable, Equatable, Sendable {
        public var overrideFile: String?
        public var earlier: [String: Earlier] = [:]
        public var cleanup: [String: Cleanup] = [:]
        /// Settings already reset for a `firefox_default` line. Reset once, not on every apply.
        public var resets: Set<String> = []
        /// The shortcuts last written to the profile.
        public var shortcuts: Shortcuts?
        /// Shortcuts are waiting for the profile to close.
        public var shortcutsPending = false
        // Anything added later must be optional, or files written by an older Foxkeeper can't be read.
        /// nil: not chosen, so shared unless the profile has its own.
        public var stylingChoice: Styling.Choice?
        /// The styling last written to the profile, and when.
        public var styling: Styling?
        public var stylingWritten: Date?
        /// The folder in Backups with the styling the profile had before ours.
        public var ownStyling: String?
        public init() {}
    }

    public var version = 1
    /// By profile id.
    public var profiles: [String: Profile] = [:]
    public init() {}

    public struct Unreadable: Error, CustomStringConvertible { public var description: String }

    static func load(_ url: URL) throws -> AppState {
        guard FileManager.default.fileExists(atPath: url.path) else { return AppState() }
        let s: AppState
        do { s = try JSONDecoder().decode(AppState.self, from: Data(contentsOf: url)) } catch {
            // Never start over silently: the file holds the values needed to undo settings.
            throw Unreadable(description: "can't read \(url.path): \(error)")
        }
        guard s.version == 1 else { throw Unreadable(description: "\(url.path) was written by a newer Foxkeeper") }
        return s
    }

    func save(_ url: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try Files.write(e.encode(self), to: url, mode: 0o600)
    }
}

enum Files {
    /// Atomic, and keeps the existing file's permissions unless `mode` is given.
    static func write(_ data: Data, to url: URL, mode: Int? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
        try data.write(to: url, options: .atomic)
        if let m = mode ?? old { try fm.setAttributes([.posixPermissions: m], ofItemAtPath: url.path) }
    }

    /// nil if the file doesn't exist; throws if it exists but can't be read.
    static func readIfPresent(_ url: URL) throws -> String? {
        do { return try String(contentsOf: url, encoding: .utf8) } catch let e as CocoaError where e.code == .fileReadNoSuchFile { return nil }
    }

    static let keptBackups = 10

    /// Copies a profile file before it is changed. Readable only by the user: prefs.js holds account details.
    static func backUp(_ file: URL, of profile: FirefoxProfile, to backups: URL, now: Date = .now) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return }
        let dir = backups.appending(path: profile.directory.lastPathComponent)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stem = file.deletingPathExtension().lastPathComponent, ext = file.pathExtension
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        try write(Data(contentsOf: file), to: dir.appending(path: "\(stem) \(f.string(from: now)).\(ext)"), mode: 0o600)
        let old = try fm.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix(stem + " ") }.sorted().dropLast(keptBackups)
        for name in old { try fm.removeItem(at: dir.appending(path: name)) }
    }
}
