import Foundation

/// What Foxkeeper knows about particular settings: Firefox's name and page for them, their options and which
/// internal settings belong together. Checked against Firefox 162. Settings that aren't here still work; they
/// just show their about:config name.
public enum Catalog {
    /// Firefox's own settings pages, in its order.
    public enum Page: String, CaseIterable, Sendable {
        case home, tabs, search, privacy, passwords, appearance, languages, about, config

        var labelID: String? {
            switch self {
            case .home: return "pane-home-startup-title2"
            case .tabs: return "pane-tabs-browsing-title2"
            case .search: return "pane-search-title2"
            case .privacy: return "pane-privacy-title3"
            case .passwords: return "pane-passwords-autofill-title2"
            case .appearance: return "pane-appearance-title"
            case .languages: return "pane-languages-title2"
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
        public func text(_ l: FirefoxLabels) -> String { id.flatMap { l.texts[$0]?.label } ?? fallback }
    }

    public struct Option: Equatable, Sendable {
        public var name: Name
        /// nil: leave it to Firefox.
        public var values: [String: PrefValue?]
        /// Only if we use a clearer name than Firefox does.
        public var inFirefox: InFirefox?
    }

    /// Where to find an option we renamed: Firefox's name for it, and the box next to it that makes the difference.
    public struct InFirefox: Equatable, Sendable {
        var name: Name, box: Name, isTicked: Bool
        public func text(_ l: FirefoxLabels) -> String { "\(name.text(l)), with “\(box.text(l))” \(isTicked ? "ticked" : "not ticked")" }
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

    /// Firefox calls two different levels "Custom", which says nothing about either.
    private static var encryptedDNS: Item {
        var i = choice(.privacy, "dns-over-https-group2", "DNS over HTTPS", "network.trr.mode",
                       [("preferences-doh-radio-default", "Default", .int(0)), (nil, "Encrypted when possible", .int(2)), (nil, "Always encrypted", .int(3)), ("preferences-doh-radio-off", "Off", .int(5))])
        for (n, warns) in [(1, false), (2, true)] {
            i.options[n].inFirefox = InFirefox(name: Name(id: "preferences-doh-radio-custom", fallback: "Custom"),
                                               box: Name(id: "preferences-doh-fallback-label", fallback: "Always warn me if secure DNS isn’t available"), isTicked: warns)
        }
        return i
    }

    private static func toggle(_ page: Page, _ id: String?, _ name: String, _ pref: String, on: PrefValue = .bool(true), off: PrefValue = .bool(false), detailID: String? = nil, _ detail: String? = nil) -> Item {
        many(page, id, name, on: [pref: on], off: [pref: off], prefs: [pref], detailID: detailID, detail)
    }
    private static func many(_ page: Page, _ id: String?, _ name: String, on: [String: PrefValue?], off: [String: PrefValue?], prefs: [String], detailID: String? = nil, _ detail: String? = nil) -> Item {
        Item(page: page, name: Name(id: id, fallback: name), detailID: detailID ?? id, detail: detail, prefs: prefs, kind: .toggle,
             options: [Option(name: Name(fallback: "Off"), values: off), Option(name: Name(fallback: "On"), values: on)])
    }
    private static func choice(_ page: Page, _ id: String?, _ name: String, _ pref: String, _ options: [(String?, String, PrefValue?)], detailID: String? = nil, _ detail: String? = nil) -> Item {
        Item(page: page, name: Name(id: id, fallback: name), detailID: detailID ?? id, detail: detail, prefs: [pref], kind: .choice,
             options: options.map { Option(name: Name(id: $0.0, fallback: $0.1), values: [pref: $0.2]) })
    }
    private static func value(_ page: Page, _ id: String?, _ name: String, _ pref: String, _ detail: String? = nil) -> Item {
        Item(page: page, name: Name(id: id, fallback: name), detailID: id, detail: detail, prefs: [pref], kind: .value, options: [])
    }

    /// What Firefox sets for each level of tracking protection. Setting only the level makes Firefox call it "Custom".
    private static let strict: [String: PrefValue] = [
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
    private static let standard: [String: PrefValue] = Dictionary(uniqueKeysWithValues: strict.keys.map { ($0, assumedDefaults[$0]!) })

    public static let items: [Item] = [
        toggle(.home, "startup-restore-windows-and-tabs", "Open previous windows and tabs", "browser.startup.page", on: .int(3), off: .int(1)),
        choice(.home, "home-homepage-new-windows", "New windows", "browser.startup.homepage",
               [("home-mode-choice-default-fx", "Firefox Home (Default)", .string("about:home")), ("home-mode-choice-blank", "Blank Page", .string("chrome://browser/content/blanktab.html"))], "The page a new window opens with."),
        choice(.home, "home-homepage-new-tabs", "New tabs", "browser.newtabpage.enabled",
               [("home-mode-choice-default-fx", "Firefox Home (Default)", .bool(true)), ("home-mode-choice-blank", "Blank Page", .bool(false))], "The page a new tab opens with."),

        toggle(.tabs, "browser-layout-vertical-tabs2", "Vertical tabs", "sidebar.verticalTabs", "Tabs on the side, in the sidebar."),
        toggle(.tabs, "ctrl-tab-recently-used-order", "Ctrl+Tab cycles through tabs in recently used order", "browser.ctrlTab.sortByRecentlyUsed"),
        toggle(.tabs, "settings-tabs-show-group-and-tab-suggestions", "Use AI to suggest tabs and a name for tab groups", "browser.tabs.groups.smart.userEnabled"),
        toggle(.tabs, "browsing-cfr-recommendations", "Recommend extensions as you browse", "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.addons"),
        toggle(.tabs, "browsing-cfr-features", "Recommend features as you browse", "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.features"),

        toggle(.search, "search-show-search-term-option-2", "Show search terms in the address bar on results pages", "browser.urlbar.showSearchTerms.enabled"),

        Item(page: .privacy, name: Name(id: "preferences-etp-status-header", fallback: "Enhanced Tracking Protection"), detailID: "preferences-etp-status-header", detail: nil,
             prefs: ["browser.contentblocking.category"] + strict.keys.filter { $0 != "browser.contentblocking.category" }.sorted(), kind: .choice,
             options: [Option(name: Name(id: "preferences-etp-level-standard", fallback: "Standard (default)"), values: standard.mapValues { $0 }),
                       Option(name: Name(id: "preferences-etp-level-strict", fallback: "Strict"), values: strict.mapValues { $0 })]),
        toggle(.privacy, "content-blocking-convenience-exceptions-3", "Fix minor site issues", "privacy.trackingprotection.allow_list.convenience.enabled"),
        many(.privacy, "security-enable-safe-browsing", "Block dangerous and deceptive content",
             on: ["browser.safebrowsing.malware.enabled": .bool(true), "browser.safebrowsing.phishing.enabled": .bool(true)],
             off: ["browser.safebrowsing.malware.enabled": .bool(false), "browser.safebrowsing.phishing.enabled": .bool(false)],
             prefs: ["browser.safebrowsing.malware.enabled", "browser.safebrowsing.phishing.enabled"], detailID: "security-safe-browsing-warning"),
        many(.privacy, "security-block-uncommon-software", "Warn you about unwanted and uncommon software",
             on: ["browser.safebrowsing.downloads.remote.block_potentially_unwanted": .bool(true), "browser.safebrowsing.downloads.remote.block_uncommon": .bool(true), "urlclassifier.malwareTable": nil],
             off: ["browser.safebrowsing.downloads.remote.block_potentially_unwanted": .bool(false), "browser.safebrowsing.downloads.remote.block_uncommon": .bool(false),
                   "urlclassifier.malwareTable": .string("goog-malware-proto,moztest-harmful-simple,moztest-malware-simple")],
             prefs: ["browser.safebrowsing.downloads.remote.block_potentially_unwanted", "browser.safebrowsing.downloads.remote.block_uncommon", "urlclassifier.malwareTable"], "Checks downloaded programs before you open them."),
        toggle(.privacy, "httpsonly-radio-enabled", "Enable HTTPS-Only Mode in all windows", "dom.security.https_only_mode", "Asks before opening a site that has no secure connection."),
        toggle(.privacy, "global-privacy-control-description", "Tell websites not to sell or share my data", "privacy.globalprivacycontrol.enabled"),
        encryptedDNS,
        value(.privacy, nil, "DNS over HTTPS provider", "network.trr.uri", "The address of the service that looks up sites for you."),
        toggle(.privacy, "privacy-panel-breach-alerts", "Show breach messages", "browser.urlbar.trustPanel.breachAlerts"),
        toggle(.privacy, "certs-thirdparty-toggle", "Allow Firefox to automatically trust third-party root certificates you install", "security.enterprise_roots.enabled"),

        toggle(.passwords, "forms-ask-to-save-passwords", "Ask to save passwords", "signon.rememberSignons"),
        toggle(.passwords, "forms-breach-alerts", "Show alerts about passwords for breached websites", "signon.management.page.breach-alerts.enabled"),
        toggle(.passwords, "autofill-payment-methods-checkbox-message-2", "Save and autofill payment info", "extensions.formautofill.creditCards.enabled"),

        choice(.appearance, "web-appearance-group", "Website appearance", "layout.css.prefers-color-scheme.content-override",
               [("preferences-web-appearance-choice-auto3", "System", .int(2)), ("preferences-web-appearance-choice-light2", "Light", .int(1)), ("preferences-web-appearance-choice-dark2", "Dark", .int(0))]),
        choice(.appearance, "appearance-window-density-group", "Window density", "browser.uidensity",
               [("appearance-window-density-automatic-no-touch", "Automatic (default)", nil), ("appearance-window-density-standard", "Standard", .int(0)), ("appearance-window-density-compact", "Compact", .int(1))]),

        toggle(.languages, "check-user-spelling", "Check your spelling as you type", "layout.spellcheckDefault", on: .int(1), off: .int(0)),
        value(.languages, "settings-translations-subpage-never-translate-header", "Never translate these languages", "browser.translations.neverTranslateLanguages", "Language codes, separated by commas."),

        toggle(.about, "update-application-auto-2", "Automatically install updates (recommended)", "app.update.auto"),

        toggle(.config, nil, "Shorten addresses in the address bar", "browser.urlbar.trimURLs", "Hides https:// and the slash at the end."),
        choice(.config, nil, "Bookmarks toolbar", "browser.toolbars.bookmarks.visibility",
               [(nil, "Always", .string("always")), (nil, "Only on new tabs", .string("newtab")), (nil, "Never", .string("never"))], "Also in Firefox's View menu, under Toolbars."),
        toggle(.config, nil, "Warn before opening about:config", "browser.aboutConfig.showWarning"),
        toggle(.config, nil, "Offer to refresh Firefox after a long break", "browser.disableResetPrompt", on: .bool(false), off: .bool(true)),
        toggle(.config, nil, "Forget what I typed in forms when Firefox closes", "privacy.clearOnShutdown_v2.formdata"),
        toggle(.config, nil, "Load userChrome.css and userContent.css", "toolkit.legacyUserProfileCustomizations.stylesheets", "Your own styling for Firefox's windows and pages."),
        choice(.config, nil, "Firefox Relay email masks", "signon.firefoxRelay.feature", [(nil, "Offered", .string("available")), (nil, "Off", .string("disabled"))], "Suggests a masked address when a site asks for your email."),
        value(.config, nil, "Tools in the sidebar", "sidebar.main.tools", "The buttons in Firefox's sidebar, separated by commas."),
        toggle(.config, nil, "Akamai firewall telemetry", "network.http.akamai_waf_telemetry.enabled", "Counts how often Akamai's firewall blocks a page."),
    ]

    private static let byPref: [String: Item] = Dictionary(items.flatMap { i in i.prefs.map { ($0, i) } }, uniquingKeysWith: { a, _ in a })

    /// The catalog's entry, or a plain one with the setting's about:config name.
    public static func item(for pref: String, type: PrefValue?) -> Item {
        if let i = byPref[pref] { return i }
        var i: Item
        if case .bool? = type { i = toggle(.config, nil, pref, pref) } else { i = value(.config, nil, pref, pref) }
        i.isKnown = false
        return i
    }

    // MARK: Defaults

    /// Defaults that are compiled into Firefox, read from a running Firefox 162.
    public static let compiledDefaults: [String: PrefValue] = [
        "browser.newtabpage.enabled": .bool(true), "browser.safebrowsing.malware.enabled": .bool(true), "browser.safebrowsing.phishing.enabled": .bool(true),
        "browser.safebrowsing.downloads.remote.block_potentially_unwanted": .bool(true), "browser.safebrowsing.downloads.remote.block_uncommon": .bool(true),
        "browser.startup.homepage": .string("about:home"), "browser.startup.page": .int(1), "dom.security.https_only_mode": .bool(false),
        "layout.css.prefers-color-scheme.content-override": .int(2), "layout.spellcheckDefault": .int(1), "network.http.akamai_waf_telemetry.enabled": .bool(true),
        "network.http.referer.disallowCrossSiteRelaxingDefault.top_navigation": .bool(false), "network.trr.mode": .int(0),
        "privacy.annotate_channels.strict_list.enabled": .bool(false), "privacy.bounceTrackingProtection.mode": .int(3), "privacy.fingerprintingProtection": .bool(false),
        "privacy.globalprivacycontrol.enabled": .bool(false), "privacy.query_stripping.enabled": .bool(false), "privacy.query_stripping.enabled.pbmode": .bool(false),
        "privacy.trackingprotection.allow_list.convenience.enabled": .bool(true), "privacy.trackingprotection.consentmanager.skip.pbmode.enabled": .bool(true),
        "privacy.trackingprotection.emailtracking.enabled": .bool(false), "privacy.trackingprotection.enabled": .bool(false), "privacy.trackingprotection.socialtracking.enabled": .bool(false),
        "security.enterprise_roots.enabled": .bool(true),
    ]

    /// For showing what an unset setting amounts to. Two of these have no real default in Firefox, only a meaning.
    static let assumedDefaults: [String: PrefValue] = compiledDefaults.merging([
        "app.update.auto": .bool(true), "browser.aboutConfig.showWarning": .bool(true), "browser.contentblocking.category": .string("standard"), "browser.disableResetPrompt": .bool(false),
        "browser.ctrlTab.sortByRecentlyUsed": .bool(false), "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.addons": .bool(true),
        "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.features": .bool(true), "browser.tabs.groups.smart.userEnabled": .bool(true),
        "browser.toolbars.bookmarks.visibility": .string("newtab"), "browser.translations.neverTranslateLanguages": .string(""), "browser.urlbar.showSearchTerms.enabled": .bool(true),
        "browser.urlbar.trimURLs": .bool(true), "browser.urlbar.trustPanel.breachAlerts": .bool(true), "extensions.formautofill.creditCards.enabled": .bool(true),
        "network.trr.uri": .string(""), "privacy.clearOnShutdown_v2.formdata": .bool(false), "sidebar.main.tools": .string(""), "sidebar.verticalTabs": .bool(false),
        "signon.firefoxRelay.feature": .string("available"), "signon.management.page.breach-alerts.enabled": .bool(true), "signon.rememberSignons": .bool(true),
        "toolkit.legacyUserProfileCustomizations.stylesheets": .bool(false),
    ]) { $1 }
}
