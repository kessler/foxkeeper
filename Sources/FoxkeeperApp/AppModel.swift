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
    /// Something the user asked for that didn't work.
    var alert: String?

    var autoApply: Bool {
        didSet {
            UserDefaults.standard.set(autoApply, forKey: "autoApply")
            if autoApply { applyAll() }
        }
    }

    let paths: Paths
    private(set) var defaults = FirefoxDefaults()
    var engine: Engine { Engine(paths: paths, defaults: defaults) }

    @ObservationIgnored private var watchers: [FileWatcher] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var applyAfterRefresh = false

    nonisolated static let firefoxID = "org.mozilla.firefox"

    init() {
        // For trying the app on made-up data: FOXKEEPER_HOME=/tmp/x build/Foxkeeper.app/Contents/MacOS/Foxkeeper
        let home = ProcessInfo.processInfo.environment["FOXKEEPER_HOME"].map { URL(filePath: $0) }
        paths = home.map { Paths(home: $0) } ?? Paths()
        autoApply = UserDefaults.standard.bool(forKey: "autoApply")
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
            do { defaults = try await Task.detached { try FirefoxDefaults.read(app: app) }.value } catch { alert = "\(error)" }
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
            FileWatcher([paths.config]) { [weak self] _ in
                guard let self else { return }
                applyAfterRefresh = applyAfterRefresh || autoApply
                refresh()
            },
            // Firefox writes here all the time; only these files matter.
            FileWatcher([paths.firefox], latency: 1) { [weak self] changed in
                let wanted: Set = ["prefs.js", "user.js", "customKeys.json", ".parentlock", "profiles.ini"]
                if changed.contains(where: { wanted.contains(($0 as NSString).lastPathComponent) || $0.contains("/Profile Groups/") }) { self?.refresh() }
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

    // MARK: Actions

    func needsApply(_ p: ProfileSnapshot) -> Bool { p.userJS == .missing || p.count { $0 == .notApplied } > 0 || p.shortcuts == .notApplied }
    var profilesToApply: [ProfileSnapshot] { profiles.filter(needsApply) }

    func applyAll() { apply(profilesToApply) }

    func apply(_ list: [ProfileSnapshot]) {
        for p in list {
            do {
                try engine.apply(p)
                try engine.applyShortcuts(p)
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

    func setMaster(_ name: String, _ value: PrefValue) {
        perform { try $0.createMasterIfMissing(); try $0.edit(paths.master, .master) { $0.set(name, to: .value(value)) } }
    }
    func removeFromMaster(_ name: String) { perform { try $0.edit(paths.master, .master) { $0.remove(name) } } }
    func setOverride(_ name: String, _ entry: SettingsFile.Entry, _ p: ProfileSnapshot) {
        perform { try $0.edit(p.overrideURL, .override) { $0.set(name, to: entry) } }
    }
    func removeOverride(_ name: String, _ p: ProfileSnapshot) { perform { try $0.edit(p.overrideURL, .override) { $0.remove(name) } } }
    func moveToMaster(_ name: String, _ value: PrefValue, _ p: ProfileSnapshot) { perform { try $0.moveToMaster(name, value, from: p) } }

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
