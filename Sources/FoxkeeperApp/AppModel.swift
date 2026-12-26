import AppKit
import FoxkeeperCore
import Observation

@MainActor @Observable final class AppModel {
    enum Phase: Equatable {
        case loading
        case ready
        case needsAccess(canRead: Bool)
        case failed(String)
    }

    private(set) var phase = Phase.loading
    private(set) var snapshot: Snapshot?
    /// Why the last apply failed, by profile id.
    private(set) var applyErrors: [String: String] = [:]
    /// The profile we're asking about before restarting it.
    var askToRestart: ProfileSnapshot?
    private(set) var restarting: Set<String> = []
    /// "Later", by profile id: how many changes were waiting then. More changes ask again.
    private var postponed: [String: Int] = [:]
    /// Something the user asked for that didn't work.
    var alert: String?

    let paths: Paths
    private(set) var defaults = FirefoxDefaults()
    private(set) var labels = FirefoxLabels()
    var engine: Engine { Engine(paths: paths, defaults: defaults) }

    @ObservationIgnored private var watchers: [FileWatcher] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var applyAfterRefresh = false

    nonisolated static let firefoxID = "org.mozilla.firefox"

    init() {
        paths = .app
        FolderAccess.restore()
        Task {
            await start()
            #if DEBUG
            if let folder = DebugShots.folder { await DebugShots.run(self, to: folder) }
            if DebugUITest.isOn { await DebugUITest.run(self) }
            #endif
        }
    }

    var profiles: [ProfileSnapshot] { snapshot?.profiles ?? [] }

    // MARK: Loading

    private func start() async {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.firefoxID) {
            do {
                (defaults, labels) = try await Task.detached { (try FirefoxDefaults.read(app: app), try FirefoxLabels.read(app: app)) }.value
            } catch { alert = "\(error)" }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.firefoxID else { return }
                MainActor.assumeIsolated { self?.refreshSoon() }
            })
        }
        checkAccess()
    }

    func checkAccess() {
        let folder = paths.firefox
        guard FileManager.default.fileExists(atPath: folder.path) else {
            phase = .failed("Firefox's data folder isn't there yet. Start Firefox once, then try again.")
            return
        }
        guard FolderAccess.canWrite(folder) else {
            phase = .needsAccess(canRead: FileManager.default.isReadableFile(atPath: folder.appending(path: "profiles.ini").path))
            return
        }
        startWatching()
        refresh()
    }

    func grantAccess() { if FolderAccess.request(paths.firefox) { checkAccess() } }

    private func startWatching() {
        guard watchers.isEmpty else { return }
        do { try FileManager.default.createDirectory(at: paths.overrides, withIntermediateDirectories: true) } catch { alert = "\(error.localizedDescription)" }
        watchers = [
            FileWatcher([paths.config]) { [weak self] _ in self?.refresh() },
            // Firefox writes here all the time; only these files matter.
            FileWatcher([paths.firefox], latency: 1) { [weak self] changed in
                let wanted: Set = ["prefs.js", "user.js", "customKeys.json", ".parentlock", "profiles.ini"]
                if changed.contains(where: { wanted.contains(($0 as NSString).lastPathComponent) || $0.contains("/Profile Groups/") || $0.contains("/chrome/") || $0.hasSuffix("/chrome") }) { self?.refresh() }
            },
        ]
    }

    /// Firefox needs a moment after launching or quitting to take or release its lock.
    private func refreshSoon() {
        Task { try? await Task.sleep(for: .milliseconds(700)); refresh() }
    }

    func refresh() {
        guard !refreshing else { refreshAgain = true; return }
        refreshing = true
        let engine = engine
        Task {
            do {
                let s = try await Task.detached {
                    let s = try engine.load()
                    // Changes that waited for a profile to close.
                    let waiting = s.profiles.filter { !$0.isRunning && ($0.cleanupCount > 0 || $0.shortcuts == .waiting) }
                    guard !waiting.isEmpty else { return s }
                    for p in waiting { try engine.finishWaitingChanges(p.profile) }
                    return try engine.load()
                }.value
                if s != snapshot { snapshot = s }
                phase = .ready
                if applyAfterRefresh { applyAfterRefresh = false; applyAll() }
            } catch {
                phase = error.isPermissionDenied || (error as? FirefoxInstallation.AccessError)?.denied == true
                    ? .needsAccess(canRead: false) : .failed("\(error)")
            }
            refreshing = false
            if refreshAgain { refreshAgain = false; refresh() }
        }
    }

    // MARK: Restarting

    /// Open profiles that only a restart brings up to date.
    var needRestart: [ProfileSnapshot] { profiles.filter { $0.isRunning && $0.waitingChanges > 0 && !needsApply($0) } }
    func isPostponed(_ p: ProfileSnapshot) -> Bool { p.waitingChanges <= postponed[p.id] ?? 0 }
    func postpone(_ p: ProfileSnapshot) { postponed[p.id] = p.waitingChanges }

    func restart(_ p: ProfileSnapshot) {
        guard restarting.insert(p.id).inserted else { return }
        let engine = engine
        Task {
            do { try await Task.detached { try await engine.restart(p.profile) }.value } catch { alert = "\(error)" }
            restarting.remove(p.id)
            postponed[p.id] = nil
            // Firefox reads the settings a moment after it takes the profile.
            refreshSoon()
        }
    }

    // MARK: Actions

    func needsApply(_ p: ProfileSnapshot) -> Bool { p.userJS == .missing || p.count { $0 == .notApplied } > 0 || p.shortcuts == .notApplied || p.styling == .notApplied }
    var profilesToApply: [ProfileSnapshot] { profiles.filter(needsApply) }

    func applyAll() { apply(profilesToApply) }

    func apply(_ list: [ProfileSnapshot]) {
        for p in list {
            do {
                try engine.apply(p)
                try engine.applyShortcuts(p)
                try engine.applyStyling(p)
                applyErrors[p.id] = nil
            } catch { applyErrors[p.id] = "\(error)" }
        }
        refresh()
    }

    /// Runs a change to the settings files and shows an alert if it fails.
    func perform(_ body: (Engine) throws -> Void) {
        do { try body(engine) } catch { alert = "\(error)" }
        refresh()
    }

    /// A change made in the window. It counts right away, like any switch: it is saved and applied.
    func change(_ body: (Engine) throws -> Void) {
        applyAfterRefresh = true
        perform(body)
    }

    func name(_ id: String) -> String? { profiles.first { $0.id == id }?.profile.name }
    func look(_ id: String) -> ProfileLook { ProfileLook(name: name(id) ?? "?", index: profiles.firstIndex { $0.id == id } ?? 0) }

    /// The line under a profile's name: the one thing worth knowing about it.
    func summary(_ p: ProfileSnapshot) -> String {
        let rows = snapshot?.rows().filter(\.isManaged) ?? []
        if p.settings.hasErrors { return "Its settings have mistakes" }
        if needsApply(p) { return "Not applied yet" }
        if restarting.contains(p.id) { return "Restarting…" }
        if p.isRunning && (p.cleanupCount > 0 || p.shortcuts == .waiting) { return "Restart it to finish a change" }
        let changed = rows.count { r in r.profiles.contains { $0.id == p.id && $0.changedTo != nil } }
        if changed > 0 { return "\(changed) changed inside Firefox" }
        if p.isWaiting { return p.isRunning ? "Restart it to use these" : "Open it to start using these" }
        let own = rows.count { r in r.profiles.contains { $0.id == p.id && $0.isOwn } }
        return own == 0 ? "Same as everyone" : "\(own) setting\(own == 1 ? "" : "s") of its own"
    }

    func setMaster(_ name: String, _ value: PrefValue) {
        change { try $0.createMasterIfMissing(); try $0.edit(paths.master, .master) { $0.set(name, to: .value(value)) } }
    }
    func setOverride(_ name: String, _ entry: SettingsFile.Entry, _ p: ProfileSnapshot) {
        change { try $0.edit(p.overrideURL, .override) { $0.set(name, to: entry) } }
    }

    func openInEditor(_ url: URL) {
        perform { e in
            if url == paths.master { try e.createMasterIfMissing() } else if !FileManager.default.fileExists(atPath: url.path) {
                try Data("// Only what is different in this profile.\n".utf8).write(to: url)
            }
        }
        // .js files may be tied to a browser; open them as text.
        if let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText) {
            NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
