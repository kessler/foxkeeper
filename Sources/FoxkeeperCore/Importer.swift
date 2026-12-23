import Foundation

/// Fills the settings files from a profile that is already tuned.
public enum Importer {
    public enum Target: Hashable, Sendable, CaseIterable { case master, thisProfile, skip }

    public struct Candidate: Equatable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String
        public var value: PrefValue
        /// Looks like something Firefox wrote for itself. Hidden unless asked for.
        public var looksLikeState: Bool
        public var target: Target
    }

    public static func candidates(_ p: ProfileSnapshot, master: SettingsFile) -> [Candidate] {
        let known = Set(master.entries.keys).union(p.override.entries.keys)
        return p.current.compactMap { name, value -> Candidate? in
            guard !known.contains(name), !KnownPrefs.isInternal(name), KnownPrefs.telemetryOff[name] == nil,
                  p.shared[name] == nil, p.defaults.values[name] != value else { return nil }
            let state = KnownPrefs.looksLikeState(name)
            return Candidate(name: name, value: value, looksLikeState: state,
                             target: state ? .skip : KnownPrefs.weakensSecurity(name) ? .thisProfile : .master)
        }.sorted { $0.name < $1.name }
    }
}

extension Engine {
    public func importSettings(_ candidates: [Importer.Candidate], from p: ProfileSnapshot) throws {
        func add(_ target: Importer.Target, _ url: URL, _ role: SettingsFile.Role) throws {
            let chosen = candidates.filter { $0.target == target }
            guard !chosen.isEmpty else { return }
            try edit(url, role) { f in for c in chosen { f.set(c.name, to: .value(c.value)) } }
        }
        try createMasterIfMissing()
        try add(.master, paths.master, .master)
        try add(.thisProfile, p.overrideURL, .override)
    }

    /// Makes one profile's value everyone's.
    public func moveToMaster(_ name: String, _ value: PrefValue, from p: ProfileSnapshot) throws {
        try createMasterIfMissing()
        try edit(paths.master, .master) { $0.set(name, to: .value(value)) }
        try edit(p.overrideURL, .override) { $0.remove(name) }
    }
}
