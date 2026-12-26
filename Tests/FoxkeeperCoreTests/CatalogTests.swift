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
        same = { a.label }
        many = { $count ->
            [one] One tab
           *[other] Tabs
        }
        """)
        #expect(l.texts["a"] == .init(label: "Allow Firefox to run on two lines", description: "Why."))
        #expect(l.texts["b"]?.label == "Plain")
        #expect(l.texts["home"]?.label == "Firefox Home (Default)")
        #expect(l.texts["same"]?.label == "Allow Firefox to run on two lines")
        #expect(l.texts["many"]?.label == nil)
    }

    /// Fails when a Firefox update renames a label, so the catalog can be brought up to date.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: firefox.path))) func everyLabelExistsInTheInstalledFirefox() throws {
        let l = try FirefoxLabels.read(app: firefox)
        var ids = Set(Catalog.Page.allCases.compactMap(\.labelID))
        for i in Catalog.items {
            ids.formUnion([i.name.id, i.detailID, i.typed?.id].compactMap { $0 })
            for o in i.options { ids.formUnion([o.name.id, o.inFirefox?.name.id, o.inFirefox?.box?.id].compactMap { $0 }) }
        }
        for id in ids { #expect(l.texts[id] != nil, "\(id)") }
        let names: [Catalog.Name] = Catalog.items.flatMap { i in [i.name] + i.options.flatMap { [$0.name, $0.inFirefox?.name].compactMap { $0 } } }
        for n in names + Catalog.leftOut.map(\.name) { if let id = n.id { #expect(l.texts[id]?.label == n.fallback, "\(id)") } }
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

    /// Fails when Firefox's settings pages use a setting that we neither offer nor explain. Add it to `Catalog.items`, or
    /// to `leftOut` with a reason people will understand.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: firefox.path))) func everySettingOnFirefoxsPagesIsAccountedFor() throws {
        let code = try OmniArchive.text(firefox.appending(path: "Contents/Resources/browser/omni.ja"), ["chrome/browser/content/browser/preferences/*js"])
        let names = Set(code.matches(of: /id:\s*"([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)",\s*type:/).map { String($0.1) })
        #expect(names.count > 200, "Firefox's code looks different, so this test no longer sees its settings")
        let missing = names.filter { !Catalog.explains($0) }.sorted()
        #expect(missing.isEmpty, "\(missing)")
    }

    @Test func aboutConfigNamesAreRecorded() {
        #expect(RecordedDefaults.values.count > 5000)
        #expect(RecordedDefaults.values["browser.startup.page"] == .int(1) && RecordedDefaults.values["browser.anchor_color"] == .string("#0000EE"))
        for i in Catalog.items where i.kind == .value { #expect(Catalog.assumedDefaults[i.id] != nil, "\(i.id): without a default we can't tell a number from text") }
        let ids = Catalog.leftOut.map(\.id)
        #expect(Set(ids).count == ids.count)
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

    @Test func oneTrackingChoiceMakesTheLevelCustomAndALevelClearsIt() throws {
        let etp = Catalog.item(for: "browser.contentblocking.category", type: nil), cookies = Catalog.item(for: "network.cookie.cookieBehavior", type: nil)
        try engine.set(etp.options[1].toSet, for: nil)
        try engine.set(cookies.options[4].toSet, for: nil)
        #expect(try row(etp.id).everyone == .other(.string("custom")), "or Firefox undoes it at the next start")
        #expect(try engine.load().master.entries["privacy.trackingprotection.enabled"] == .value(.bool(true)), "the rest of Strict stays")
        try engine.set(etp.options[1].toSet, for: nil)
        #expect(try row(etp.id).everyone == .option(1) && !row(cookies.id).isManaged)
    }

    @Test func blockingAIBlocksEveryFeature() throws {
        let all = Catalog.item(for: "browser.ai.control.default", type: nil)
        try engine.set(all.options[1].toSet, for: nil)
        let features = Catalog.items.filter { $0.page == .ai && $0.kind == .choice }
        #expect(features.count > 5)
        for i in features { #expect(try row(i.id).everyone == .option(i.options.count - 1), "\(i.id)") }
        #expect(try row("browser.ml.linkPreview.optin").everyone == .option(0))
        try engine.set(all.options[0].toSet, for: nil)
        for i in features { #expect(try !row(i.id).isManaged, "\(i.id)") }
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
        #expect(rows[0].matches(Search("save pass"), none) && rows[0].matches(Search("signon.rem"), none) && rows[0].matches(Search("autofill"), none) && !rows[0].matches(Search("cookie"), none))
    }
}

extension EngineTests {
    @Test func searchFindsEverythingInAboutConfig() throws {
        let s = try engine.load(), none = FirefoxLabels()
        func known(_ q: String) -> [String] { s.rows().filter { $0.matches(Search(q), none) }.map(\.id) }
        #expect(known("containers").contains("privacy.userContext.newTabContainerOnLeftClick.enabled") && known("containers").contains("privacy.userContext.enabled"))
        #expect(known("tab new container") == ["privacy.userContext.newTabContainerOnLeftClick.enabled"], "words in any order")

        let found = s.aboutConfigRows(Search("ui.key.menuAccessKey")).rows
        #expect(found.map(\.id).contains("ui.key.menuAccessKeyFocuses"))
        #expect(s.aboutConfigRows(Search("own")).rows.contains { $0.id == "own" && $0.everyone != .option(0) }, "what a profile has set counts too")
        let many = s.aboutConfigRows(Search("enabled"))
        #expect(many.rows.count == Snapshot.shownFromAboutConfig && many.total > 500)
        for n in ["toolkit.telemetry.unified", "toolkit.profiles.storeID", "browser.startup.page", "browser.download.dir"] { #expect(s.aboutConfigRows(Search(n)).rows.allSatisfy { $0.id != n }, "\(n)") }

        // Set one, and it becomes a setting like any other.
        let row = try #require(s.aboutConfigRows(Search("dom.event.contextmenu.enabled")).rows.first)
        #expect(row.everyone == .option(1), "on by default")
        try engine.set(row.item.options[0].values, for: nil)
        #expect(try engine.load().rows().first { $0.id == row.id }?.everyone == .option(0))
    }

    @Test func searchExplainsWhatIsLeftOut() {
        let none = FirefoxLabels()
        func why(_ q: String) -> [String] { Catalog.leftOut.filter { $0.matches(Search(q), none) }.map(\.name.fallback) }
        #expect(why("search engine").contains("Default search engine"))
        #expect(why("browser.download.dir") == ["Save files to"])
    }
}
