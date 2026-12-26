import Foundation

/// What Foxkeeper knows about particular settings: Firefox's name and page for them, their options and which
/// internal settings belong together. Checked against Firefox 162. Settings that aren't here still work; they
/// just show their about:config name.
public enum Catalog {
    /// Firefox's own settings pages, in its order.
    public enum Page: String, CaseIterable, Sendable {
        case home, search, privacy, passwords, appearance, downloads, tabs, accessibility, languages, ai, permissions, about, config

        var labelID: String? {
            switch self {
            case .home: return "pane-home-startup-title2"
            case .tabs: return "pane-tabs-browsing-title2"
            case .search: return "pane-search-title2"
            case .privacy: return "pane-privacy-title3"
            case .passwords: return "pane-passwords-autofill-title2"
            case .appearance: return "pane-appearance-title"
            case .languages: return "pane-languages-title2"
            case .downloads: return "pane-downloads-title2"
            case .accessibility: return "pane-accessibility-title"
            case .ai: return "pane-ai-controls-title2"
            case .permissions: return "pane-permissions-data-title2"
            case .about: return "pane-about-firefox-title"
            case .config: return nil
            }
        }
        var fallback: String {
            switch self {
            case .home: return "Home and startup"
            case .tabs: return "Tabs and browsing"
            case .search: return "Search"
            case .privacy: return "Privacy and security"
            case .passwords: return "Passwords and autofill"
            case .appearance: return "Appearance"
            case .languages: return "Languages"
            case .downloads: return "Downloads"
            case .accessibility: return "Accessibility"
            case .ai: return "AI controls"
            case .permissions: return "Permissions and data"
            case .about: return "About Firefox"
            case .config: return "Only in about:config"
            }
        }
        public func title(_ labels: FirefoxLabels) -> String { labelID.flatMap { labels.texts[$0]?.label } ?? fallback }
    }

    public struct Name: Hashable, Sendable {
        /// Firefox's id for the text. nil: Firefox has no text for it, so `fallback` is ours.
        var id: String?
        var fallback: String
        /// The heading Firefox shows it under, for names that say too little without one, such as "Copy".
        var heading: String?
        public func text(_ l: FirefoxLabels) -> String {
            let own = id.flatMap { l.texts[$0]?.label } ?? fallback
            return heading.map { "\($0): \(own)" } ?? own
        }
    }

    public struct Option: Equatable, Sendable {
        public var name: Name
        /// nil: leave it to Firefox.
        public var values: [String: PrefValue?]
        /// Only if we use a clearer name than Firefox does.
        public var inFirefox: InFirefox?
        /// Other items this option also changes. They don't count when working out which option is on.
        var also: [String: PrefValue?] = [:]
        public var toSet: [String: PrefValue?] { values.merging(also) { a, _ in a } }
    }

    /// Where to find an option we renamed: Firefox's name for it, and the box next to it if that makes the difference.
    public struct InFirefox: Equatable, Sendable {
        var name: Name
        var box: Name?
        var isTicked = false
        public func text(_ l: FirefoxLabels) -> String {
            guard let box else { return name.text(l) }
            return "\(name.text(l)), with “\(box.text(l))” \(isTicked ? "ticked" : "not ticked")"
        }
    }

    public enum Kind: Equatable, Sendable {
        /// Options are [off, on].
        case toggle
        case choice
        /// Any value, typed in.
        case value
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public var id: String { prefs[0] }
        public var page: Page
        public var name: Name
        /// Firefox's id for an explanation, and ours if it has none.
        var detailID: String?
        var detail: String?
        /// Every about:config setting it controls.
        public var prefs: [String]
        public var kind: Kind
        public var options: [Option]
        public var isKnown = true
        /// For a choice that also takes any text: what Firefox calls that.
        public var typed: Name?
        /// Label or control ids in Firefox that this item stands for, apart from its own.
        var covers: [String] = []

        public func explanation(_ l: FirefoxLabels) -> String? { detailID.flatMap { l.texts[$0]?.description } ?? detail }

        /// The option these values add up to; nil if they match none.
        public func option(_ value: (String) -> PrefValue?) -> Int? {
            options.firstIndex { o in o.values.allSatisfy { name, want in
                let normal = Catalog.assumedDefaults[name]
                return (value(name) ?? normal) == (want ?? normal)
            } }
        }
    }

    // MARK: Items

    static func toggle(_ page: Page, _ id: String?, _ name: String, _ pref: String, on: PrefValue = .bool(true), off: PrefValue = .bool(false), in heading: String? = nil, _ detail: String? = nil, covers: [String] = []) -> Item {
        many(page, id, name, on: [pref: on], off: [pref: off], prefs: [pref], in: heading, detail, covers: covers)
    }
    static func many(_ page: Page, _ id: String?, _ name: String, on: [String: PrefValue?], off: [String: PrefValue?], prefs: [String], detailID: String? = nil, in heading: String? = nil, _ detail: String? = nil, covers: [String] = []) -> Item {
        Item(page: page, name: Name(id: id, fallback: name, heading: heading), detailID: detailID ?? id, detail: detail, prefs: prefs, kind: .toggle,
             options: [Option(name: Name(fallback: "Off"), values: off), Option(name: Name(fallback: "On"), values: on)], covers: covers)
    }
    static func choice(_ page: Page, _ id: String?, _ name: String, _ pref: String, _ options: [(String?, String, PrefValue?)], _ detail: String? = nil, typed: Name? = nil, covers: [String] = []) -> Item {
        Item(page: page, name: Name(id: id, fallback: name), detailID: id, detail: detail, prefs: [pref], kind: .choice,
             options: options.map { Option(name: Name(id: $0.0, fallback: $0.1), values: [pref: $0.2]) }, typed: typed, covers: covers)
    }
    static func value(_ page: Page, _ id: String?, _ name: String, _ pref: String, _ detail: String? = nil, in heading: String? = nil, covers: [String] = []) -> Item {
        Item(page: page, name: Name(id: id, fallback: name, heading: heading), detailID: id, detail: detail, prefs: [pref], kind: .value, options: [], covers: covers)
    }

    /// What Firefox sets for each level of tracking protection. Setting only the level makes Firefox call it "Custom".
    static let strict: [String: PrefValue] = [
        "browser.contentblocking.category": .string("strict"),
        "privacy.annotate_channels.strict_list.enabled": .bool(true),
        "privacy.bounceTrackingProtection.mode": .int(1),
        "privacy.fingerprintingProtection": .bool(true),
        "privacy.query_stripping.enabled": .bool(true),
        "privacy.query_stripping.enabled.pbmode": .bool(true),
        "privacy.trackingprotection.consentmanager.skip.pbmode.enabled": .bool(false),
        "privacy.trackingprotection.emailtracking.enabled": .bool(true),
        "privacy.trackingprotection.enabled": .bool(true),
        "privacy.trackingprotection.socialtracking.enabled": .bool(true),
        "network.http.referer.disallowCrossSiteRelaxingDefault.top_navigation": .bool(true),
    ]
    static let standard: [String: PrefValue] = Dictionary(uniqueKeysWithValues: strict.keys.map { ($0, RecordedDefaults.values[$0] ?? .string("standard")) })

    private static let byPref: [String: Item] = Dictionary(items.flatMap { i in i.prefs.map { ($0, i) } }, uniquingKeysWith: { a, _ in a })

    static func isKnown(_ pref: String) -> Bool { byPref[pref] != nil }

    /// The catalog's entry, or a plain one with the setting's about:config name.
    public static func item(for pref: String, type: PrefValue?) -> Item {
        if let i = byPref[pref] { return i }
        var i: Item
        if case .bool? = type { i = toggle(.config, nil, pref, pref) } else { i = value(.config, nil, pref, pref) }
        i.isKnown = false
        i.detail = "Only in about:config, so Firefox has no description of it. Change it only if you know what it does."
        return i
    }

    // MARK: Defaults

    private static let ours = Set(items.flatMap(\.prefs))

    /// Defaults of the settings above that aren't in Firefox's files. `FirefoxDefaults` prefers the files.
    public static let compiledDefaults: [String: PrefValue] = RecordedDefaults.values.filter { ours.contains($0.key) }

    /// For showing what an unset setting amounts to. These have no default Firefox would tell us, only a meaning.
    static let assumedDefaults: [String: PrefValue] = RecordedDefaults.values.filter { ours.contains($0.key) }.merging([
        "browser.contentblocking.category": .string("standard"), "browser.disableResetPrompt": .bool(false), "browser.download.deletePrivate.chosen": .bool(false),
        "browser.newtabpage.activity-stream.feeds.topsites": .bool(true), "browser.newtabpage.activity-stream.feeds.section.topstories": .bool(true),
        "browser.newtabpage.activity-stream.showSponsored": .bool(true), "browser.newtabpage.activity-stream.showSponsoredTopSites": .bool(true),
    ]) { $1 }
}
