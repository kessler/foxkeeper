import Foundation
import Testing
@testable import FoxkeeperCore

private let firefox = URL(filePath: "/Applications/Firefox.app")

@Suite struct CatalogTests {
    @Test func readsLabelsTermsAndDescriptions() {
        let l = FirefoxLabels.from("""
        # comment
        -brand-short-name = Firefox
        a =
            .label = Allow { -brand-short-name } to run
                on two lines
            .accesskey = A
            .description = Why.
        b = Plain
        home = { -firefox-home-brand-name } (Default)
        many = { $count ->
            [one] One tab
           *[other] Tabs
        }
        """)
        #expect(l.texts["a"] == .init(label: "Allow Firefox to run on two lines", description: "Why."))
        #expect(l.texts["b"]?.label == "Plain")
        #expect(l.texts["home"]?.label == "Firefox Home (Default)")
        #expect(l.texts["many"]?.label == nil)
    }

    /// Fails when a Firefox update renames a label, so the catalog can be brought up to date.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: firefox.path))) func everyLabelExistsInTheInstalledFirefox() throws {
        let l = try FirefoxLabels.read(app: firefox)
        let ids = Catalog.items.flatMap { [$0.name.id, $0.detailID] + $0.options.flatMap { [$0.name.id, $0.inFirefox?.name.id, $0.inFirefox?.box.id] } }.compactMap { $0 } + Catalog.Page.allCases.compactMap(\.labelID)
        for id in Set(ids) { #expect(l.texts[id] != nil, "\(id)") }
        for i in Catalog.items { if let id = i.name.id { #expect(l.texts[id]?.label == i.name.fallback, "\(id)") } }
    }

    @Test func renamedOptionsSayWhatFirefoxCallsThem() {
        let dns = Catalog.item(for: "network.trr.mode", type: nil), l = FirefoxLabels()
        let strict = dns.options[dns.option { _ in .int(3) }!]
        #expect(strict.name.text(l) == "Always encrypted")
        #expect(strict.inFirefox?.text(l) == "Custom, with “Always warn me if secure DNS isn’t available” ticked")
        #expect(dns.options[dns.option { _ in .int(2) }!].inFirefox?.text(l).hasSuffix("not ticked") == true)
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: firefox.path))) func assumedDefaultsMatchFirefoxsFiles() throws {
        let files = try FirefoxDefaults.read(app: firefox)
        for (name, v) in Catalog.assumedDefaults { if let real = files.values[name] { #expect(real == v, "\(name)") } }
    }

    @Test func catalogIsConsistent() {
        let all = Catalog.items.flatMap(\.prefs)
        #expect(Set(all).count == all.count, "a setting belongs to one item")
        for i in Catalog.items {
            #expect(i.kind == .value || i.options.count >= 2, "\(i.id)")
            for o in i.options { #expect(Set(o.values.keys) == Set(i.prefs), "\(i.id)") }
            for n in i.prefs { #expect(!KnownPrefs.isInternal(n) && KnownPrefs.telemetryOff[n] == nil, "\(n)") }
            if i.kind != .value { #expect(i.option { _ in nil } != nil, "\(i.id) shows its default") }
        }
    }
}

extension EngineTests {
    private func row(_ id: String) throws -> SettingRow { try #require(try engine.load().rows().first { $0.id == id }) }

    @Test func groupedSettingsActAsOneSwitch() throws {
        let safe = Catalog.item(for: "browser.safebrowsing.phishing.enabled", type: nil)
        #expect(try row(safe.id).everyone == .option(1), "on by default")
        #expect(try !row(safe.id).isManaged)
        try engine.set(safe.options[0].values, for: one())
        var r = try row(safe.id)
        #expect(r.everyone == .option(1) && r.profiles[0].value == .option(0) && r.profiles[0].isOwn)
        #expect(try one().override.entries.count == 2)
        try engine.set(safe.options[1].values, for: one())
        r = try row(safe.id)
        #expect(!r.profiles[0].isOwn && !r.isManaged, "the same as everyone again, so nothing of its own")
    }

    @Test func strictTrackingProtectionSetsEverythingItMeans() throws {
        let etp = Catalog.item(for: "browser.contentblocking.category", type: nil)
        try engine.set(etp.options[1].values, for: nil)
        #expect(try row(etp.id).everyone == .option(1))
        #expect(try engine.load().master.entries.count == 11)
        try engine.edit(h.paths.master, .master) { $0.set("privacy.query_stripping.enabled", to: .value(.bool(false))) }
        #expect(try row(etp.id).everyone == .other(.string("strict")), "changed by hand, so it's neither level")
    }

    @Test func leavingItToFirefoxWorksInBothPlaces() throws {
        let density = Catalog.item(for: "browser.uidensity", type: nil)
        try engine.set(density.options[2].values, for: nil)
        try engine.set(density.options[0].values, for: one())
        #expect(try one().override.entries == ["browser.uidensity": .firefoxDefault])
        #expect(try row(density.id).profiles[0].value == .option(0))
        try engine.set(density.options[0].values, for: nil)
        #expect(try engine.load().master.entries.isEmpty)
    }

    @Test func aChangeInFirefoxCanBeKeptOrShared() throws {
        let tabs = Catalog.item(for: "sidebar.verticalTabs", type: nil)
        try engine.set(tabs.options[1].values, for: nil)
        try engine.apply(one())
        try h.start(p)
        try h.write(h.read(p.prefsJS).replacingOccurrences(of: "verticalTabs\", true", with: "verticalTabs\", false"), p.prefsJS)
        #expect(try row(tabs.id).profiles[0].changedTo == .option(0))
        try engine.keepChange(tabs, in: one(), forEveryone: false)
        #expect(try row(tabs.id).profiles[0].isOwn && row(tabs.id).everyone == .option(1))
        try engine.makeSameAsEveryone(tabs, one())
        try engine.keepChange(tabs, in: one(), forEveryone: true)
        #expect(try row(tabs.id).everyone == .option(0) && !row(tabs.id).profiles[0].isOwn)
    }

    @Test func unknownSettingsStillShowUpAndSearchFindsAnyName() throws {
        try h.write("user_pref(\"some.unknown\", true);\nuser_pref(\"signon.rememberSignons\", false);\nuser_pref(\"toolkit.telemetry.unified\", false);\n", h.paths.master)
        let rows = try engine.load().rows().filter(\.isManaged)
        #expect(rows.map(\.id) == ["signon.rememberSignons", "some.unknown"])
        #expect(rows[1].item.kind == .toggle && rows[1].everyone == .option(1))
        let none = FirefoxLabels()
        #expect(rows[0].matches("save pass", none) && rows[0].matches("signon.rem", none) && rows[0].matches("autofill", none) && !rows[0].matches("cookie", none))
    }
}
