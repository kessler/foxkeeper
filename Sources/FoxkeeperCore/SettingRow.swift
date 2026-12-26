import Foundation

/// One setting as the window shows it: what everyone has, and where a profile does something else.
public struct SettingRow: Equatable, Sendable, Identifiable {
    /// What a set of values amounts to, in words where possible.
    public enum Value: Equatable, Sendable {
        case option(Int)
        /// Something that matches no option, or a typed value. nil: not set, and the default isn't known.
        case other(PrefValue?)
    }

    public struct InProfile: Equatable, Sendable, Identifiable {
        public var id: String
        public var value: Value
        public var isOwn: Bool
        public var status: PrefStatus
        /// What Firefox has now, if it was changed there.
        public var changedTo: Value?
    }

    public var id: String { item.id }
    public var item: Catalog.Item
    /// Set in master. Otherwise Firefox's default applies.
    public var isSetForEveryone: Bool
    public var everyone: Value
    public var profiles: [InProfile]

    public var isManaged: Bool { isSetForEveryone || profiles.contains(where: \.isOwn) }
    public var isDifferentSomewhere: Bool { profiles.contains(where: \.isOwn) }
    public var isChangedInFirefox: Bool { profiles.contains { $0.changedTo != nil } }

    public func text(_ v: Value, _ labels: FirefoxLabels) -> String {
        switch v {
        case .option(let i): return item.options[i].name.text(labels)
        case .other(let v?): return v.display
        case .other(nil): return "Firefox's default"
        }
    }

    /// Matches Firefox's label, its options, its page and the about:config names, so any of them finds it.
    public func matches(_ search: Search, _ labels: FirefoxLabels) -> Bool {
        search.matches(([item.name.text(labels), item.page.title(labels)] + (item.kind == .choice ? item.options.map { $0.name.text(labels) } : []) + item.prefs).joined(separator: " "))
    }
}

/// What was typed into the search field. Every word has to appear, in any order.
public struct Search: Equatable, Sendable {
    public let text: String
    let words: [String]
    public init(_ text: String) {
        self.text = text.trimmingCharacters(in: .whitespaces)
        // "containers" should find "Use Container Tabs".
        words = self.text.lowercased().split(separator: " ").map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : String($0) }
    }
    public var isEmpty: Bool { words.isEmpty }
    func matches(_ text: String) -> Bool { let t = text.lowercased(); return words.allSatisfy(t.contains) }
}

extension Snapshot {
    /// Every setting in the settings files, in the order of Firefox's pages, then the rest of the catalog.
    public func rows() -> [SettingRow] {
        let entries = master.entries
        let used = Set(entries.keys).union(profiles.flatMap(\.override.entries.keys)).filter { KnownPrefs.telemetryOff[$0] == nil }
        var other: [Catalog.Item] = []
        for name in used.sorted() {
            let value: PrefValue? = ([entries[name]] + profiles.map { $0.override.entries[name] }).lazy.compactMap { if case .value(let v)?? = $0 { return v }; return nil }.first
            let i = Catalog.item(for: name, type: value)
            if !i.isKnown { other.append(i) }
        }
        return (Catalog.items + other).map(row)
    }

    public static let shownFromAboutConfig = 40

    /// Everything else in about:config that matches: what Firefox has a default for, and what a profile has set.
    /// Leaves out what isn't for people to set. Returns the first ones, and how many there are.
    public func aboutConfigRows(_ search: Search) -> (rows: [SettingRow], total: Int) {
        guard search.text.count >= 3 else { return ([], 0) }
        let names = Set(RecordedDefaults.values.keys).union(profiles.first?.defaults.values.keys.map(\.self) ?? []).union(profiles.flatMap(\.current.keys))
        let used = Set(master.entries.keys).union(profiles.flatMap(\.override.entries.keys))
        let typed = search.text.lowercased()
        func rank(_ n: String) -> Int { let n = n.lowercased(); return n == typed ? 0 : n.hasPrefix(typed) ? 1 : n.hasPrefix("services.sync.prefs.") ? 3 : 2 }
        let found = names.filter { n in
            search.matches(n) && !used.contains(n) && !Catalog.isKnown(n) && KnownPrefs.telemetryOff[n] == nil && !KnownPrefs.isInternal(n) && !Catalog.isLeftOut(n) && !profiles.contains { $0.shared[n] != nil }
        }.sorted { rank($0) == rank($1) ? $0 < $1 : rank($0) < rank($1) }
        return (found.prefix(Self.shownFromAboutConfig).map { n in row(Catalog.item(for: n, type: normal(n) ?? profiles.lazy.compactMap { $0.current[n] }.first)) }, found.count)
    }

    private func normal(_ name: String) -> PrefValue? { profiles.first?.defaults.values[name] ?? RecordedDefaults.values[name] }

    public func row(_ item: Catalog.Item) -> SettingRow {
        let entries = master.entries
        func inMaster(_ n: String) -> PrefValue? { if case .value(let v)? = entries[n] { return v }; return nil }
        func value(_ set: (String) -> PrefValue?) -> SettingRow.Value {
            let get = item.isKnown ? set : { set($0) ?? normal($0) }
            if let i = item.option(get) { return .option(i) }
            return .other(get(item.prefs[0]) ?? Catalog.assumedDefaults[item.prefs[0]])
        }
        return SettingRow(item: item, isSetForEveryone: item.prefs.contains { entries[$0] != nil }, everyone: value(inMaster), profiles: profiles.map { p in
            let own = p.override.entries
            let statuses = item.prefs.filter(p.names.contains).map { ($0, p.status($0)) }
            let worst = statuses.map(\.1).max { $0.rank < $1.rank } ?? .inSync
            var changedTo: SettingRow.Value?
            if statuses.contains(where: { if case .changedInFirefox = $0.1 { return true }; return false }) { changedTo = value { p.current[$0] ?? p.defaults.values[$0] } }
            return .init(id: p.id, value: value { p.settings.values[$0] }, isOwn: item.prefs.contains { own[$0] != nil }, status: worst, changedTo: changedTo)
        })
    }
}

extension PrefStatus {
    /// Which one to show when a setting stands for several.
    var rank: Int {
        switch self {
        case .inSync: return 0
        case .unknown: return 1
        case .waitingForRestart: return 2
        case .notApplied: return 3
        case .changedInFirefox: return 4
        case .telemetryOn: return 5
        }
    }
}

extension Engine {
    /// Sets a setting for everyone (`profile` nil) or for one profile. nil values leave it to Firefox.
    /// A profile that ends up the same as everyone simply loses its own value.
    public func set(_ values: [String: PrefValue?], for profile: ProfileSnapshot?) throws {
        guard let profile else {
            try createMasterIfMissing()
            return try edit(paths.master, .master) { f in
                for (name, v) in values.sorted(by: { $0.key < $1.key }) { if let v { f.set(name, to: .value(v)) } else { f.remove(name) } }
            }
        }
        let master = SettingsFile(text: try Files.readIfPresent(paths.master) ?? "", role: .master).entries
        try edit(profile.overrideURL, .override) { f in
            for (name, v) in values.sorted(by: { $0.key < $1.key }) {
                switch (v, master[name]) {
                case (let v?, .value(let m)?) where v == m: f.remove(name)
                case (let v?, nil) where v == (defaults.values[name] ?? Catalog.assumedDefaults[name]): f.remove(name)
                case (let v?, _): f.set(name, to: .value(v))
                case (nil, nil): f.remove(name)
                case (nil, _): f.set(name, to: .firefoxDefault)
                }
            }
        }
    }

    public func makeSameAsEveryone(_ item: Catalog.Item, _ profile: ProfileSnapshot) throws {
        try edit(profile.overrideURL, .override) { f in item.prefs.forEach { f.remove($0) } }
    }

    /// Takes over what was changed inside Firefox, for that profile or for everyone.
    public func keepChange(_ item: Catalog.Item, in profile: ProfileSnapshot, forEveryone: Bool) throws {
        var values: [String: PrefValue?] = [:]
        for name in item.prefs {
            if case .changedInFirefox(let now) = profile.status(name) { values[name] = .some(now) }
        }
        try set(values, for: forEveryone ? nil : profile)
        if forEveryone { try makeSameAsEveryone(item, profile) }
    }
}
