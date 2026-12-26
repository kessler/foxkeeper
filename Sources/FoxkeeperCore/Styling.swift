import CryptoKit
import Foundation

/// The files in a `chrome` folder: `userChrome.css`, `userContent.css` and whatever they use. Path -> SHA-256.
public struct Styling: Codable, Equatable, Sendable {
    public var files: [String: String]
    public init(files: [String: String] = [:]) { self.files = files }
    public var isEmpty: Bool { files.isEmpty }

    /// Where a profile's styling comes from.
    public enum Choice: String, Codable, Sendable { case shared, own, none }

    public enum Status: Equatable, Sendable {
        /// There is no shared styling.
        case notManaged
        case inSync
        case notApplied
        /// Written, but Firefox only reads it when it starts.
        case waiting
        /// The user chose the profile's own styling.
        case own
        /// The profile had its own, or it was edited there. Never overwritten without asking.
        case different
    }

    /// Hidden files are left out: they are Finder's or git's.
    static func read(_ folder: URL) throws -> Styling {
        var files: [String: String] = [:]
        func walk(_ url: URL, _ prefix: String, _ depth: Int) throws {
            guard depth < 10 else { return }  // A link may lead back to its own folder.
            for name in try FileManager.default.contentsOfDirectory(atPath: url.path) where !name.hasPrefix(".") {
                let item = url.appending(path: name)
                var isFolder: ObjCBool = false
                guard FileManager.default.fileExists(atPath: item.path, isDirectory: &isFolder) else { continue }  // A dead link.
                if isFolder.boolValue { try walk(item, prefix + name + "/", depth + 1); continue }
                files[prefix + name] = SHA256.hash(data: try Data(contentsOf: item)).map { String(format: "%02x", $0) }.joined()
            }
        }
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue { try walk(folder, "", 0) }
        return Styling(files: files)
    }

    static func status(master: Styling, profile: Styling, applied: Styling?, choice: Choice?, written: Date?, runningSince: Date?) -> Status {
        if choice == .own { return .own }
        if master.isEmpty && choice != Choice.none { return .notManaged }
        if profile == (choice == Choice.none ? Styling() : master) {
            if let written, let runningSince, runningSince < written { return .waiting }
            return .inSync
        }
        return profile == (applied ?? Styling()) ? .notApplied : .different
    }
}

extension ProfileSnapshot {
    /// Firefox ignores the files unless this setting is on.
    public var loadsStyling: Bool { (settings.values[Engine.loadsStyling] ?? current[Engine.loadsStyling]) == .bool(true) }
}

extension Engine {
    static let loadsStyling = "toolkit.legacyUserProfileCustomizations.stylesheets"

    /// Shares a profile's styling with everyone, and has Firefox load it.
    public func importStyling(from profile: FirefoxProfile) throws {
        try oneAtATime {
            let new = try Styling.read(profile.chrome)
            guard !new.isEmpty else { return }
            var state = try AppState.load(paths.state)
            var s = state.profiles[profile.id] ?? .init()
            // Its styling is everyone's now. A copy stays behind to go back to.
            if new != s.styling { s.ownStyling = try saveCopy(of: profile.chrome, for: profile.directory.lastPathComponent) }
            s.styling = new
            s.stylingChoice = .shared

            // The folder may be, or contain, links into someone's dotfiles, so only the files in it change.
            let old = try Styling.read(paths.sharedStyling)
            if !old.isEmpty, old != new { _ = try saveCopy(of: paths.sharedStyling.resolvingSymlinksInPath(), for: "Everyone") }
            state.profiles[profile.id] = s
            try state.save(paths.state)
            for name in new.files.keys {
                try Files.write(Data(contentsOf: profile.chrome.appending(path: name)), to: paths.sharedStyling.appending(path: name).resolvingSymlinksInPath())
            }
            for name in old.files.keys where new.files[name] == nil { try FileManager.default.removeItem(at: paths.sharedStyling.appending(path: name)) }

            try createMasterIfMissing()
            try edit(paths.master, .master) { $0.set(Self.loadsStyling, to: .value(.bool(true))) }
        }
    }

    /// Brings a profile up to date with the shared styling. Leaves it alone if it has its own.
    public func applyStyling(_ p: ProfileSnapshot) throws {
        guard p.styling == .notApplied else { return }
        try useStyling(p.stylingChoice ?? .shared, in: p.profile)
    }

    /// Changes where a profile's styling comes from. What it had is kept, so this can be undone.
    /// Safe while Firefox runs: it reads these files only when it starts, and never writes them.
    public func useStyling(_ choice: Styling.Choice, in profile: FirefoxProfile) throws {
        try oneAtATime {
            let fm = FileManager.default
            var state = try AppState.load(paths.state)
            var s = state.profiles[profile.id] ?? .init()
            let now = try Styling.read(profile.chrome)
            let source: URL?
            switch choice {
            case .shared: source = paths.sharedStyling
            case .none: source = nil
            case .own:
                // Already there, unless ours replaced it.
                guard now == s.styling, let name = s.ownStyling else {
                    s.stylingChoice = .own
                    state.profiles[profile.id] = s
                    return try state.save(paths.state)
                }
                source = paths.backups.appending(path: "\(profile.directory.lastPathComponent)/\(name)")
            }

            let fresh = profile.directory.appending(path: "chrome.foxkeeper-new")
            try? fm.removeItem(at: fresh)  // Left by a crash. Never holds anything that isn't saved elsewhere.
            defer { try? fm.removeItem(at: fresh) }
            var wanted = Styling()
            if let source, choice == .own { try fm.copyItem(at: source, to: fresh); wanted = try Styling.read(fresh) } else if let source {
                for name in try Styling.read(source).files.keys { try Files.write(Data(contentsOf: source.appending(path: name)), to: fresh.appending(path: name)) }
                wanted = try Styling.read(fresh)
            }

            // The copy and the record of it come first, so nothing is lost if we stop halfway.
            if now != s.styling || hasHiddenFiles(profile.chrome), exists(profile.chrome) { s.ownStyling = try saveCopy(of: profile.chrome, for: profile.directory.lastPathComponent) }
            s.stylingChoice = choice
            s.styling = choice == .own ? nil : wanted
            s.stylingWritten = .now
            state.profiles[profile.id] = s
            try state.save(paths.state)

            // Swaps the folder itself, so if it's a link, the files behind it stay as they are.
            if !exists(fresh) { if exists(profile.chrome) { try fm.removeItem(at: profile.chrome) } } else {
                let flags = exists(profile.chrome) ? UInt32(RENAME_SWAP) : UInt32(RENAME_EXCL)
                guard renamex_np(fresh.path, profile.chrome.path, flags) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            }
        }
    }

    /// True for a dead link too, which `fileExists` misses.
    private func exists(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil }
    private func hasHiddenFiles(_ folder: URL) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasPrefix(".") && $0 != ".DS_Store" }
    }

    /// Unlike the other backups these are never thinned out: each one is styling that somebody made.
    private func saveCopy(of folder: URL, for owner: String) throws -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        let name = "chrome \(f.string(from: .now))", dir = paths.backups.appending(path: owner)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.copyItem(at: folder, to: dir.appending(path: name))
        return name
    }
}
