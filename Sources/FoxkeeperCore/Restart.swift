import AppKit

extension ProfileSnapshot {
    /// How many changes, as the window counts them, wait for this profile to close or start.
    public var waitingChanges: Int {
        let names = names.filter { status($0) == .waitingForRestart }.union(cleanupNames)
        let settings = Set(names.map { KnownPrefs.telemetryOff[$0] != nil ? "telemetry" : Catalog.item(for: $0, type: nil).id })
        return settings.count + (shortcuts == .waiting ? 1 : 0) + (styling == .waiting ? 1 : 0)
    }

    /// Whether Firefox brings this profile's tabs back at its next start.
    public var reopensTabs: Bool {
        // user.js is read before Firefox decides, so what we applied beats what the profile has now.
        func next(_ name: String) -> PrefValue? { applied[name] ?? current[name] ?? defaults.values[name] }
        guard next("browser.startup.page") == .int(3), next("browser.privatebrowsing.autostart") != .bool(true) else { return false }
        // Clearing history when Firefox closes clears the tabs to reopen too.
        guard next("privacy.sanitize.sanitizeOnShutdown") == .bool(true) else { return true }
        return next("privacy.clearOnShutdown_v2.browsingHistoryAndDownloads") == .bool(false)
    }
}

public enum RestartError: Error, Equatable, CustomStringConvertible {
    case notFirefox, didNotQuit, didNotStart
    public var description: String {
        switch self {
        case .notFirefox: return "Another program is using this profile, so Foxkeeper left it alone. Close it yourself to finish."
        case .didNotQuit: return "Firefox didn't quit, so nothing was restarted. It may be asking you something. The change is finished once you close it."
        case .didNotStart: return "The change is finished, but Firefox didn't open again. Please open the profile yourself."
        }
    }
}

extension Engine {
    /// Quits one profile the normal way, finishes what was waiting, and opens it again. Other profiles stay open.
    /// Never forces Firefox to quit: it may be asking about a download, and it saves its settings on the way out.
    public func restart(_ profile: FirefoxProfile, quitTimeout: Duration = .seconds(120), environment: [String: String]? = nil) async throws {
        guard let pid = try ProfileLock.owner(of: profile) else { try finishWaitingChanges(profile); return }
        // The lock says which process has this profile, however it was started.
        guard let app = NSRunningApplication(processIdentifier: pid), let url = app.bundleURL, app.bundleIdentifier?.hasPrefix("org.mozilla.") == true else { throw RestartError.notFirefox }
        guard app.terminate() else { throw RestartError.didNotQuit }
        guard try await wait(quitTimeout, until: { try ProfileLock.owner(of: profile) == nil }) else { throw RestartError.didNotQuit }

        // Whatever happens to the change, the user gets their browser back.
        let finished = Result { try finishWaitingChanges(profile) }
        let c = NSWorkspace.OpenConfiguration()
        c.arguments = ["--profile", profile.directory.path]
        c.createsNewApplicationInstance = true  // Another profile may be open.
        if let environment { c.environment = environment }
        do { _ = try await NSWorkspace.shared.openApplication(at: url, configuration: c) } catch { throw RestartError.didNotStart }
        guard try await wait(.seconds(30), until: { try ProfileLock.owner(of: profile) != nil }) else { throw RestartError.didNotStart }
        _ = try finished.get()
    }

    private func wait(_ timeout: Duration, until done: () throws -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + timeout
        while ContinuousClock.now < end {
            if try done() { return true }
            try await Task.sleep(for: .milliseconds(200))
        }
        return try done()
    }
}
