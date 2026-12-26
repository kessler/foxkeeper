import Foundation

/// Everything the app shows about one profile.
public struct ProfileSnapshot: Equatable, Sendable, Identifiable {
    public var id: String { profile.id }
    public var profile: FirefoxProfile
    public var overrideURL: URL
    public var override: SettingsFile
    public var settings: CompiledSettings
    public var userJS: UserJS.Content
    /// prefs.js.
    public var current: [String: PrefValue]
    public var shared: [String: PrefValue]
    public var runningPID: pid_t?
    public var startedSinceApply: Bool
    public var cleanupCount: Int
    /// `firefox_default` settings that were already reset.
    public var resetsDone: Set<String>
    var cleanupNames: Set<String>
    public var shortcuts: Shortcuts.Status
    /// The profile's own custom shortcuts.
    public var ownShortcuts: Shortcuts?
    public var styling: Styling.Status
    public var stylingChoice: Styling.Choice?
    /// The files in the profile now.
    public var stylingFiles: Styling
    /// It has styling of its own to go back to.
    public var hasSavedStyling: Bool
    public var defaults: FirefoxDefaults

    public var applied: [String: PrefValue] { if case .ours(let v) = userJS { return v }; return [:] }
    public var isRunning: Bool { runningPID != nil }

    public func status(_ name: String) -> PrefStatus {
        if settings.resets.contains(name) {
            guard resetsDone.contains(name), applied[name] == nil else { return .notApplied }
            if cleanupNames.contains(name) { return .waitingForRestart }
            return current[name] == nil || current[name] == defaults.values[name] ? .inSync : .changedInFirefox(current[name])
        }
        return PrefStatus.of(name, desired: settings.values[name], applied: applied[name], current: current[name],
                      startedSinceApply: startedSinceApply, defaults: defaults, shared: shared)
    }

    /// Every setting that is, or was, managed in this profile.
    public var names: Set<String> { Set(settings.values.keys).union(applied.keys).union(settings.resets) }
    public func count(where matches: (PrefStatus) -> Bool) -> Int { names.count { matches(status($0)) } }

    public var telemetryStillOn: [String] {
        KnownPrefs.sharedTelemetry.keys.filter { status($0) == .telemetryOn }.sorted()
    }
}

public struct Snapshot: Equatable, Sendable {
    public var master: SettingsFile
    public var masterShortcuts: Shortcuts?
    public var sharedStyling: Styling
    public var profiles: [ProfileSnapshot]
    /// Files in the profiles folder that belong to no profile, usually a typo in the name.
    public var strayFiles: [String]
}

/// Reads and writes everything. No UI; `paths` points tests at a temporary home.
public struct Engine: Sendable {
    public let paths: Paths
    public let defaults: FirefoxDefaults
    public init(paths: Paths = Paths(), defaults: FirefoxDefaults = .init()) { self.paths = paths; self.defaults = defaults }

    /// `state.json` is read, changed and saved in one go, while the window, a refresh and a restart run on different threads.
    private static let turn = NSRecursiveLock()

    // MARK: Reading

    public func load() throws -> Snapshot {
        Self.turn.lock(); defer { Self.turn.unlock() }
        let firefox = try FirefoxInstallation.read(firefoxFolder: paths.firefox)
        var state = try AppState.load(paths.state)
        try matchOverrideFiles(firefox.profiles, &state)
        let master = try file(paths.master, .master)
        let masterShortcuts = try Shortcuts.read(paths.masterShortcuts)
        let sharedStyling = try Styling.read(paths.sharedStyling)
        let chrome = try firefox.profiles.map { try Styling.read($0.chrome) }
        try recognizeStyling(sharedStyling, firefox.profiles, chrome, &state)
        let profiles = try zip(firefox.profiles, chrome).map { p, chrome in
            try snapshot(p, state: state.profiles[p.id] ?? .init(), master: master, masterShortcuts: masterShortcuts, sharedStyling: sharedStyling, chrome: chrome, shared: firefox.shared[p.id] ?? [:])
        }
        let known = Set(state.profiles.values.compactMap { $0.overrideFile?.lowercased() })
        let files = (try? FileManager.default.contentsOfDirectory(atPath: paths.overrides.path)) ?? []
        return Snapshot(master: master, masterShortcuts: masterShortcuts, sharedStyling: sharedStyling, profiles: profiles,
                        strayFiles: files.filter { $0.hasSuffix(".js") && !known.contains($0.lowercased()) }.sorted())
    }

    private func snapshot(_ p: FirefoxProfile, state: AppState.Profile, master: SettingsFile, masterShortcuts: Shortcuts?, sharedStyling: Styling, chrome: Styling,
                          shared: [String: PrefValue]) throws -> ProfileSnapshot {
        let url = paths.overrides.appending(path: state.overrideFile ?? "")
        let override = try file(url, .override)
        let keys = try Shortcuts.read(p.customKeys)
        let start = ProfileLock.lastStart(of: p), applied = modificationDate(p.userJS)
        let pid = try ProfileLock.owner(of: p)
        return ProfileSnapshot(
            profile: p, overrideURL: url, override: override,
            settings: CompiledSettings(master: master, override: override, defaults: defaults, shared: shared),
            userJS: UserJS.read(try Files.readIfPresent(p.userJS)),
            current: PrefParser.parse(try Files.readIfPresent(p.prefsJS) ?? "").values,
            shared: shared, runningPID: pid,
            startedSinceApply: start.flatMap { s in applied.map { s > $0 } } ?? false,
            cleanupCount: state.cleanup.count, resetsDone: state.resets, cleanupNames: Set(state.cleanup.keys),
            shortcuts: Shortcuts.status(master: masterShortcuts, profile: keys, applied: state.shortcuts, pending: state.shortcutsPending),
            ownShortcuts: keys,
            styling: Styling.status(master: sharedStyling, profile: chrome, applied: state.styling, choice: state.stylingChoice, written: state.stylingWritten, runningSince: pid == nil ? nil : start),
            stylingChoice: state.stylingChoice, stylingFiles: chrome, hasSavedStyling: state.ownStyling != nil,
            defaults: defaults)
    }

    private func file(_ url: URL, _ role: SettingsFile.Role) throws -> SettingsFile {
        SettingsFile(text: try Files.readIfPresent(url) ?? "", role: role)
    }

    /// A profile that already has the same styling, copied there by hand, follows it from now on.
    private func recognizeStyling(_ shared: Styling, _ profiles: [FirefoxProfile], _ chrome: [Styling], _ state: inout AppState) throws {
        guard !shared.isEmpty else { return }
        let before = state
        for (p, files) in zip(profiles, chrome) where files == shared {
            if [nil, .shared].contains(state.profiles[p.id]?.stylingChoice) { state.profiles[p.id, default: .init()].styling = shared }
        }
        if state != before { try state.save(paths.state) }
    }

    func oneAtATime<T>(_ body: () throws -> T) rethrows -> T {
        Self.turn.lock(); defer { Self.turn.unlock() }
        return try body()
    }

    // MARK: Editing the settings files

    /// Re-reads the file first, so an edit made elsewhere a moment ago isn't lost.
    public func edit(_ url: URL, _ role: SettingsFile.Role, _ change: (inout SettingsFile) -> Void) throws {
        var f = try file(url, role)
        let before = f.text
        change(&f)
        if f.text.isEmpty && !FileManager.default.fileExists(atPath: url.path) { return }
        if f.text != before { try Files.write(Data(f.text.utf8), to: url) }
    }

    /// Creates master.js with a short explanation if there is none.
    public func createMasterIfMissing() throws {
        guard !FileManager.default.fileExists(atPath: paths.master.path) else { return }
        try Files.write(Data("""
        // Firefox settings for every profile. A file in profiles/ can change them for one profile.
        // Foxkeeper writes these to Firefox when you click Apply; each profile picks them up when it restarts.


        """.utf8), to: paths.master)
    }

    // MARK: Override file names

    /// Gives every profile an override file named after it, and renames the file when the profile is renamed.
    private func matchOverrideFiles(_ profiles: [FirefoxProfile], _ state: inout AppState) throws {
        let before = state
        let fm = FileManager.default
        for p in profiles {
            var s = state.profiles[p.id] ?? .init()
            let taken = Set(state.profiles.filter { $0.key != p.id }.values.compactMap { $0.overrideFile?.lowercased() })
            let base = Self.fileName(p.name)
            var wanted = base + ".js"
            if taken.contains(wanted.lowercased()) { wanted = "\(base) (\(Self.fileName(p.directory.lastPathComponent))).js" }
            guard s.overrideFile != wanted else { continue }
            if let old = s.overrideFile {
                let from = paths.overrides.appending(path: old), to = paths.overrides.appending(path: wanted)
                if fm.fileExists(atPath: from.path) {
                    // Someone else's file is in the way: keep using the old name instead of overwriting it.
                    if fm.fileExists(atPath: to.path) && old.lowercased() != wanted.lowercased() { continue }
                    try fm.moveItem(at: from, to: to)
                }
            }
            s.overrideFile = wanted
            state.profiles[p.id] = s
        }
        if state != before { try state.save(paths.state) }
    }

    static func fileName(_ name: String) -> String {
        var s = name.map { "/:\\".contains($0) || $0.isNewline ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        return s.isEmpty ? "profile" : String(s.prefix(100))
    }

    // MARK: Applying

    public enum ApplyError: Error, Equatable, CustomStringConvertible {
        case settingsHaveErrors
        case foreignUserJS(String)
        case editedUserJS(String)
        case brokenPrefsJS(String)
        public var description: String {
            switch self {
            case .settingsHaveErrors: return "the settings files have errors"
            case .foreignUserJS(let p): return "this profile already has a user.js that Foxkeeper didn't create. Move it away first: \(p)"
            case .editedUserJS(let p): return "user.js was edited by hand. Move those changes to your settings files, then delete it: \(p)"
            case .brokenPrefsJS(let p): return "Firefox's prefs.js has lines Foxkeeper can't read, so it wasn't changed: \(p)"
            }
        }
    }

    /// Writes user.js, and puts back settings that were dropped if the profile is closed. Safe while Firefox
    /// runs: it reads user.js only at startup, and prefs.js is never touched while the profile is open.
    public func apply(_ p: ProfileSnapshot) throws {
        Self.turn.lock(); defer { Self.turn.unlock() }
        guard !p.settings.hasErrors else { throw ApplyError.settingsHaveErrors }
        let profile = p.profile
        let applied: [String: PrefValue]
        switch UserJS.read(try Files.readIfPresent(profile.userJS)) {
        case .missing: applied = [:]
        case .ours(let v): applied = v
        case .foreign: throw ApplyError.foreignUserJS(profile.userJS.path)
        case .editedByHand: throw ApplyError.editedUserJS(profile.userJS.path)
        }
        let wanted = p.settings.values
        let current = PrefParser.parse(try Files.readIfPresent(profile.prefsJS) ?? "").values

        var state = try AppState.load(paths.state)
        var s = state.profiles[profile.id] ?? .init()
        for name in wanted.keys {
            // Dropped and added again before the cleanup ran: the value to go back to is still the first one.
            let waiting = s.cleanup.removeValue(forKey: name)
            if s.earlier[name] == nil { s.earlier[name] = .init(value: waiting.map(\.earlier) ?? current[name]) }
        }
        let resets = p.settings.resets
        for name in resets.subtracting(s.resets) { s.cleanup[name] = .init(earlier: nil, applied: nil) }
        for name in s.resets.subtracting(resets) where wanted[name] == nil { s.earlier[name] = nil }
        s.resets = resets
        for (name, old) in applied where wanted[name] == nil && !resets.contains(name) {
            s.cleanup[name] = .init(earlier: s.earlier.removeValue(forKey: name)?.value, applied: old)
        }
        state.profiles[profile.id] = s
        // State first: if writing user.js then fails, nothing needed to undo a setting is lost.
        try state.save(paths.state)

        if wanted != applied || p.userJS == .missing {
            try Files.write(Data(UserJS.render(p.settings).utf8), to: profile.userJS, mode: 0o600)
        }
        try finishWaitingChanges(profile)
    }

    /// Does what had to wait until the profile was closed. Returns false if it is still open.
    @discardableResult
    public func finishWaitingChanges(_ profile: FirefoxProfile) throws -> Bool {
        Self.turn.lock(); defer { Self.turn.unlock() }
        var state = try AppState.load(paths.state)
        guard var s = state.profiles[profile.id], !s.cleanup.isEmpty || s.shortcutsPending else { return true }
        do {
            s = try ProfileLock.hold(profile) { [s] in
                var s = s
                try cleanUp(profile, &s)
                if s.shortcutsPending { try writeShortcuts(profile, &s) }
                return s
            }
        } catch is ProfileLock.Busy { return false }
        state.profiles[profile.id] = s
        try state.save(paths.state)
        return true
    }

    private func cleanUp(_ profile: FirefoxProfile, _ s: inout AppState.Profile) throws {
        guard !s.cleanup.isEmpty else { return }
        // A setting that is still in user.js isn't dropped (writing the new user.js failed). Keep it for later.
        let stillApplied: [String: PrefValue]
        if case .ours(let v) = UserJS.read(try Files.readIfPresent(profile.userJS)) { stillApplied = v } else { stillApplied = [:] }
        guard let text = try Files.readIfPresent(profile.prefsJS) else { s.cleanup = [:]; return }
        var prefs = SettingsFile(text: text, role: .master)
        guard prefs.errors.isEmpty else { throw ApplyError.brokenPrefsJS(profile.prefsJS.path) }
        let current = prefs.parsed.values
        for (name, c) in s.cleanup.sorted(by: { $0.key < $1.key }) where stillApplied[name] == nil {
            // A different value means it was changed in Firefox, or never took effect. Leave it.
            if let a = c.applied, let now = current[name], now != a { continue }
            if let v = c.earlier { prefs.set(name, to: .value(v)) } else { prefs.remove(name) }
        }
        if prefs.text != text {
            try Files.backUp(profile.prefsJS, of: profile, to: paths.backups)
            try Files.write(Data(prefs.text.utf8), to: profile.prefsJS)
        }
        s.cleanup = s.cleanup.filter { stillApplied[$0.key] != nil }
    }

    // MARK: Shortcuts

    /// Copies a profile's shortcuts to master.
    public func importShortcuts(from profile: FirefoxProfile) throws {
        guard let k = try Shortcuts.read(profile.customKeys) else { return }
        try Files.write(k.data(), to: paths.masterShortcuts)
    }

    /// Gives a profile the master shortcuts, now or when it closes. `replacingOwn` is needed to overwrite
    /// shortcuts that were set in Firefox. Returns false if it has to wait.
    @discardableResult
    public func applyShortcuts(_ p: ProfileSnapshot, replacingOwn: Bool = false) throws -> Bool {
        Self.turn.lock(); defer { Self.turn.unlock() }
        switch p.shortcuts {
        case .notManaged, .inSync: return true
        case .different where !replacingOwn: return true
        default: break
        }
        var state = try AppState.load(paths.state)
        state.profiles[p.id, default: .init()].shortcutsPending = true
        try state.save(paths.state)
        return try finishWaitingChanges(p.profile)
    }

    private func writeShortcuts(_ profile: FirefoxProfile, _ s: inout AppState.Profile) throws {
        s.shortcutsPending = false
        guard let master = try Shortcuts.read(paths.masterShortcuts) else { return }
        try Files.backUp(profile.customKeys, of: profile, to: paths.backups)
        try Files.write(master.data(), to: profile.customKeys)
        s.shortcuts = master
    }
}
