import Foundation

/// The settings one profile should have: master, then its override file, then telemetry off.
public struct CompiledSettings: Equatable, Sendable {
    public enum Origin: Sendable { case master, override, telemetry }

    public struct Problem: Equatable, Hashable, Sendable {
        public var role: SettingsFile.Role
        public var problem: PrefProblem
    }

    public private(set) var values: [String: PrefValue] = [:]
    public private(set) var origins: [String: Origin] = [:]
    /// Settings the override file sends back to Firefox's default.
    public private(set) var resets: Set<String> = []
    public private(set) var problems: [Problem] = []
    public var hasErrors: Bool { problems.contains { $0.problem.severity == .error } }

    public init(master: SettingsFile, override: SettingsFile, defaults: FirefoxDefaults = .init(), shared: [String: PrefValue] = [:]) {
        for file in [master, override] {
            problems += file.problems.map { Problem(role: file.role, problem: $0) }
            let lines = Dictionary(file.parsed.statements.map { ($0.name, $0.line) }, uniquingKeysWith: { $1 })
            for (name, entry) in file.entries.sorted(by: { $0.key < $1.key }) {
                func report(_ message: String, _ severity: PrefProblem.Severity) {
                    problems.append(Problem(role: file.role, problem: PrefProblem(line: lines[name] ?? 0, message: message, severity: severity)))
                }
                if let off = KnownPrefs.telemetryOff[name] {
                    if entry != .value(off) { report("\(name) is telemetry, which is always off; this line is ignored", .warning) }
                    continue
                }
                if KnownPrefs.isInternal(name) {
                    report("\(name) is Firefox's own bookkeeping and can't be managed", .error)
                    continue
                }
                if shared[name] != nil {
                    report("Firefox keeps \(name) the same in all profiles itself; this line is ignored", .warning)
                    continue
                }
                switch entry {
                case .value(let v):
                    if let d = defaults.values[name], d.typeName != v.typeName {
                        report("\(name) must be \(d.typeName), not \(v.typeName)", .error)
                        continue
                    }
                    values[name] = v
                    origins[name] = file.role == .master ? .master : .override
                case .firefoxDefault:
                    values[name] = nil
                    origins[name] = nil
                    resets.insert(name)
                }
            }
        }
        for (name, v) in KnownPrefs.telemetryOff {
            values[name] = v
            origins[name] = .telemetry
        }
    }
}

public enum PrefStatus: Equatable, Hashable, Sendable {
    /// Firefox has the value we want.
    case inSync
    /// The settings files changed since the last apply.
    case notApplied
    /// Written to user.js, but the profile hasn't started since.
    case waitingForRestart
    /// Changed inside Firefox, so it resets at the next start. `nil`: back to Firefox's default.
    case changedInFirefox(PrefValue?)
    /// Not in prefs.js and Firefox's default isn't published, so it's either the default or was reset.
    case unknown
    /// Firefox's shared copy has telemetry on, which wins over user.js.
    case telemetryOn

    public static func of(_ name: String, desired: PrefValue?, applied: PrefValue?, current: PrefValue?, startedSinceApply: Bool,
                          defaults: FirefoxDefaults, shared: [String: PrefValue]) -> PrefStatus {
        if let off = KnownPrefs.sharedTelemetry[name], let s = shared[name], s != off { return .telemetryOn }
        guard desired == applied else { return .notApplied }
        // Firefox puts its shared copy back at every start, but this one has no effect of its own.
        if name == KnownPrefs.studies, shared[name] != nil { return .inSync }
        guard let want = desired, current != want else { return .inSync }
        // prefs.js leaves out what equals the default, so a missing setting may already have the value we want.
        if current == nil, defaults.values[name] == want { return .inSync }
        guard startedSinceApply else { return .waitingForRestart }
        if let current { return .changedInFirefox(current) }
        return defaults.values[name] == nil ? .unknown : .changedInFirefox(nil)
    }
}
