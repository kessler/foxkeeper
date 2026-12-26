import Foundation
import Testing
@testable import FoxkeeperCore

extension TempHome {
    /// profiles.ini for old-style profiles, enough for the engine.
    func register(_ profiles: [(FirefoxProfile, name: String)]) throws {
        try write(profiles.enumerated().map { "[Profile\($0)]\nName=\($1.name)\nIsRelative=1\nPath=\($1.0.id)\n" }.joined(separator: "\n"),
                  paths.firefox.appending(path: "profiles.ini"))
    }
    func override(_ name: String) -> URL { paths.overrides.appending(path: name + ".js") }
    /// What Firefox does at startup: opens the lock file and copies user.js into prefs.js.
    func start(_ p: FirefoxProfile, defaults: FirefoxDefaults = .init()) throws {
        Thread.sleep(forTimeInterval: 0.02)
        try write("", p.lockFile)
        var prefs = SettingsFile(text: try read(p.prefsJS), role: .master)
        for (n, v) in PrefParser.parse(try read(p.userJS)).values {
            if defaults.values[n] == v { prefs.remove(n) } else { prefs.set(n, to: .value(v)) }
        }
        try write(prefs.text, p.prefsJS)
    }
}

@Suite struct EngineTests {
    let h: TempHome
    let p: FirefoxProfile
    let engine: Engine
    static let defaults = FirefoxDefaults(values: ["known": .bool(true), "num": .int(0)])

    init() throws {
        h = try TempHome()
        p = try h.makeProfile("aa.work", prefs: "// Mozilla User Preferences\n\nuser_pref(\"own\", 1);\nuser_pref(\"had\", \"before\");\n")
        try h.register([(p, "Work")])
        engine = Engine(paths: h.paths, defaults: Self.defaults)
    }

    func one() throws -> ProfileSnapshot { try #require(try engine.load().profiles.first) }
    func prefs() throws -> [String: PrefValue] { PrefParser.parse(try h.read(p.prefsJS)).values }
    func userJS() throws -> [String: PrefValue] { PrefParser.parse(try h.read(p.userJS)).values }

    @Test func overrideBeatsMasterAndTelemetryBeatsBoth() throws {
        try h.write("user_pref(\"a\", 1);\nuser_pref(\"b\", 1);\nuser_pref(\"c\", 1);\nuser_pref(\"toolkit.telemetry.unified\", true);\n", h.paths.master)
        try h.write("user_pref(\"b\", 2);\nfirefox_default(\"c\");\nuser_pref(\"datareporting.usage.uploadEnabled\", true);\n", h.override("Work"))
        let s = try one()
        #expect(s.settings.values["a"] == .int(1))
        #expect(s.settings.values["b"] == .int(2))
        #expect(s.settings.values["c"] == nil)
        #expect(!s.settings.hasErrors)
        #expect(s.settings.problems.count == 2, "both telemetry lines are reported")
        try engine.apply(s)
        let written = try userJS()
        for (name, off) in KnownPrefs.telemetryOff { #expect(written[name] == off) }
        #expect(written["b"] == .int(2))
    }

    @Test func statusFollowsASettingThroughItsLife() throws {
        try h.write("user_pref(\"x\", 1);\nuser_pref(\"known\", true);\nuser_pref(\"mystery\", true);\n", h.paths.master)
        #expect(try one().status("x") == .notApplied)
        try engine.apply(one())
        #expect(try one().status("x") == .waitingForRestart)
        try h.start(p, defaults: FirefoxDefaults(values: ["known": .bool(true), "mystery": .bool(true)]))
        #expect(try one().status("x") == .inSync)
        #expect(try one().status("known") == .inSync, "missing from prefs.js because it is the default")
        #expect(try one().status("mystery") == .unknown, "missing, and the default isn't published")
        try h.write(h.read(p.prefsJS).replacingOccurrences(of: "\"x\", 1", with: "\"x\", 5"), p.prefsJS)
        #expect(try one().status("x") == .changedInFirefox(.int(5)))
        try h.write("user_pref(\"known\", false);\n", h.paths.master)
        #expect(try one().status("x") == .notApplied, "dropped, but still in user.js")
    }

    @Test func droppedSettingsGoBackToWhatTheyWere() throws {
        try h.write("user_pref(\"had\", \"ours\");\nuser_pref(\"new\", 1);\nuser_pref(\"touched\", 1);\n", h.paths.master)
        try engine.apply(one())
        try h.start(p)
        try h.write(h.read(p.prefsJS).replacingOccurrences(of: "\"touched\", 1", with: "\"touched\", 9"), p.prefsJS)
        try h.write("", h.paths.master)
        try engine.apply(one())
        let now = try prefs()
        #expect(now["had"] == .string("before"))
        #expect(now["new"] == nil)
        #expect(now["touched"] == .int(9), "changed in Firefox since, so it's the user's")
        #expect(now["own"] == .int(1))
        #expect(try one().cleanupCount == 0)
        let backups = try FileManager.default.contentsOfDirectory(atPath: h.paths.backups.appending(path: "aa.work").path)
        #expect(backups.count == 1)
    }

    @Test func droppingThenAddingAgainKeepsTheFirstEarlierValue() throws {
        try h.write("user_pref(\"had\", \"ours\");\n", h.paths.master)
        try engine.apply(one())
        try h.start(p)
        try h.write("", h.paths.master)
        try whileOpen { try engine.apply(one()) }
        #expect(try one().cleanupCount == 1)
        #expect(try prefs()["had"] == .string("ours"), "never edited while the profile is open")
        try h.write("user_pref(\"had\", \"again\");\n", h.paths.master)
        try engine.apply(one())
        #expect(try one().cleanupCount == 0)
        try h.start(p)
        try h.write("", h.paths.master)
        try engine.apply(one())
        #expect(try prefs()["had"] == .string("before"))
    }

    @Test func firefoxDefaultResetsOnceAndThenLeavesTheProfileAlone() throws {
        try h.write("user_pref(\"had\", \"ours\");\n", h.paths.master)
        try engine.apply(one())
        try h.start(p)
        try h.write("firefox_default(\"had\");\n", h.override("Work"))
        #expect(try one().status("had") == .notApplied)
        try engine.apply(one())
        #expect(try prefs()["had"] == nil, "Firefox's default, not the earlier value")
        #expect(try one().status("had") == .inSync)
        try h.write(h.read(p.prefsJS) + "user_pref(\"had\", \"mine\");\n", p.prefsJS)
        try engine.apply(one())
        #expect(try prefs()["had"] == .string("mine"))
        #expect(try one().status("had") == .changedInFirefox(.string("mine")))
    }

    @Test func neverOverwritesAUserJSItDidNotWrite() throws {
        try h.write("user_pref(\"theirs\", 1);\n", p.userJS)
        #expect(throws: Engine.ApplyError.foreignUserJS(p.userJS.path)) { try engine.apply(one()) }
        #expect(try userJS() == ["theirs": .int(1)])
        try FileManager.default.removeItem(at: p.userJS)
        try engine.apply(one())
        try h.write(h.read(p.userJS) + "user_pref(\"added.by.hand\", 1);\n", p.userJS)
        #expect(throws: Engine.ApplyError.editedUserJS(p.userJS.path)) { try engine.apply(one()) }
        #expect(try userJS()["added.by.hand"] == .int(1))
    }

    @Test(arguments: ["user_pref(\"a\", );", "user_pref(\"toolkit.profiles.storeID\", \"x\");", "user_pref(\"num\", \"text\");", "set_once(\"a\", 1);"])
    func errorsBlockApplying(line: String) throws {
        try h.write(line, h.paths.master)
        #expect(throws: Engine.ApplyError.settingsHaveErrors) { try engine.apply(one()) }
        #expect(!FileManager.default.fileExists(atPath: p.userJS.path))
    }

    @Test func firefoxsSharedCopyOfTelemetryIsReported() throws {
        try h.makeStore("s", FirefoxReadingTests.schema.replacingOccurrences(of: "a.one", with: "aa.work"))
        try h.write("[Profile0]\nName=x\nPath=Profiles/aa.work\nStoreID=s\n", h.paths.firefox.appending(path: "profiles.ini"))
        #expect(try one().telemetryStillOn == ["datareporting.usage.uploadEnabled"])
    }

    @Test func overrideFileFollowsTheProfileName() throws {
        let q = try h.makeProfile("bb.other")
        try h.register([(p, "Work"), (q, "work")])
        #expect(try engine.load().profiles.map(\.overrideURL.lastPathComponent) == ["Work.js", "work (bb.other).js"])
        try h.write("user_pref(\"a\", 1);\n", h.override("Work"))
        try h.register([(p, "Client/Acme"), (q, "Q")])
        let s = try engine.load()
        #expect(s.profiles.map(\.overrideURL.lastPathComponent) == ["Client-Acme.js", "Q.js"])
        #expect(s.profiles[0].override.entries["a"] == .value(.int(1)))
        #expect(!FileManager.default.fileExists(atPath: h.override("Work").path))
        try h.write("", h.override("Typo"))
        #expect(try engine.load().strayFiles == ["Typo.js"])
    }

    @Test func editingRereadsTheFile() throws {
        try h.write("user_pref(\"a\", 1);\n", h.paths.master)
        _ = try one()
        try h.write("user_pref(\"a\", 1);\nuser_pref(\"typed.elsewhere\", 1);\n", h.paths.master)
        try engine.edit(h.paths.master, .master) { $0.set("a", to: .value(.int(2))) }
        #expect(try h.read(h.paths.master) == "user_pref(\"a\", 2);\nuser_pref(\"typed.elsewhere\", 1);\n")
    }

    @Test func shortcutsAreSharedButOwnOnesAreKept() throws {
        let q = try h.makeProfile("bb.other"), keys = "{\"k\":{\"key\":\"N\",\"modifiers\":\"accel,shift\"},\"off\":{}}"
        try h.register([(p, "Work"), (q, "Other")])
        #expect(try one().shortcuts == .notManaged)
        try h.write(keys, p.customKeys)
        try engine.importShortcuts(from: p)
        var s = try engine.load()
        #expect(s.profiles.map(\.shortcuts) == [.inSync, .notApplied])
        try whileOpen(q) {
            let done = try engine.applyShortcuts(s.profiles[1])
            #expect(!done)
        }
        #expect(!FileManager.default.fileExists(atPath: q.customKeys.path))
        #expect(try engine.load().profiles[1].shortcuts == .waiting)
        #expect(try engine.finishWaitingChanges(q))
        #expect(try engine.load().profiles[1].shortcuts == .inSync)

        try h.write("{\"mine\":{\"key\":\"Z\"}}", q.customKeys)
        s = try engine.load()
        #expect(s.profiles[1].shortcuts == .different)
        try engine.applyShortcuts(s.profiles[1])
        #expect(try h.read(q.customKeys).contains("mine"))
        try engine.applyShortcuts(s.profiles[1], replacingOwn: true)
        #expect(try engine.load().profiles[1].shortcuts == .inSync)
    }

    @Test func aDamagedStateFileIsNeverReplaced() throws {
        try h.write("{oops", h.paths.state)
        #expect(throws: AppState.Unreadable.self) { try engine.load() }
        #expect(try h.read(h.paths.state) == "{oops")
    }

    /// Runs `body` while another process holds the profile's lock, like a running Firefox.
    func whileOpen(_ profile: FirefoxProfile? = nil, _ body: () throws -> Void) throws {
        let holder = Process(), out = Pipe(), hold = Pipe()
        holder.executableURL = URL(filePath: "/usr/bin/perl")
        holder.arguments = ["-e", "use Fcntl; open(F,'>',$ARGV[0]); my $l=pack('q q l s s',0,0,0,F_WRLCK,0); fcntl(F,F_SETLK,$l) or die; $|=1; print 'x'; <STDIN>;", (profile ?? p).lockFile.path]
        holder.standardOutput = out
        holder.standardInput = hold
        try holder.run()
        #expect(try out.fileHandleForReading.read(upToCount: 1) == Data("x".utf8))
        defer { try? hold.fileHandleForWriting.close(); holder.waitUntilExit() }
        try body()
    }
}

extension EngineTests {
    @Test func importSortsATunedProfile() throws {
        try h.write("""
        user_pref("tuned", true);
        user_pref("known", true);
        user_pref("browser.safebrowsing.malware.enabled", false);
        user_pref("toolkit.telemetry.cachedClientID", "secret");
        user_pref("toolkit.telemetry.unified", true);
        user_pref("services.sync.lastPing", 1);
        user_pref("in.master", 1);
        """, p.prefsJS)
        try h.write("user_pref(\"in.master\", 2);\n", h.paths.master)
        let s = try engine.load()
        let c = Importer.candidates(s.profiles[0], master: s.master)
        #expect(c.map(\.name) == ["browser.safebrowsing.malware.enabled", "services.sync.lastPing", "tuned"])
        #expect(c.map(\.target) == [.thisProfile, .skip, .master])
        try engine.importSettings(c, from: s.profiles[0])
        let after = try engine.load()
        #expect(after.master.entries == ["in.master": .value(.int(2)), "tuned": .value(.bool(true))])
        #expect(after.profiles[0].override.entries == ["browser.safebrowsing.malware.enabled": .value(.bool(false))])
    }

    @Test func movingToMasterRemovesTheOverride() throws {
        try h.write("user_pref(\"a\", 7);\n", h.override("Work"))
        try engine.moveToMaster("a", .int(7), from: one())
        let s = try engine.load()
        #expect(s.master.entries["a"] == .value(.int(7)))
        #expect(s.profiles[0].override.entries.isEmpty)
        #expect(s.profiles[0].settings.values["a"] == .int(7))
    }
}

extension EngineTests {
    @Test func knowsWhetherTabsComeBack() throws {
        func tabs(prefs: String, master: String = "") throws -> Bool {
            try? FileManager.default.removeItem(at: p.userJS)
            try h.write(prefs, p.prefsJS)
            try h.write(master, h.paths.master)
            try engine.apply(one())
            return try one().reopensTabs
        }
        let on = "user_pref(\"browser.startup.page\", 3);\n"
        #expect(try !tabs(prefs: ""), "off by default")
        #expect(try tabs(prefs: on))
        #expect(try tabs(prefs: "", master: on), "applied, so it counts at the next start")
        #expect(try !tabs(prefs: on, master: on.replacingOccurrences(of: "3", with: "1")), "about to be turned off")
        #expect(try !tabs(prefs: on + "user_pref(\"browser.privatebrowsing.autostart\", true);\n"))
        let clears = on + "user_pref(\"privacy.sanitize.sanitizeOnShutdown\", true);\n"
        #expect(try !tabs(prefs: clears), "clearing history on quit takes the tabs along")
        #expect(try tabs(prefs: clears + "user_pref(\"privacy.clearOnShutdown_v2.browsingHistoryAndDownloads\", false);\n"))
    }

    @Test func countsWaitingChangesTheWayTheWindowDoes() throws {
        try engine.apply(one())
        try h.start(p)
        #expect(try one().waitingChanges == 0)
        try engine.set(Catalog.item(for: "browser.contentblocking.category", type: nil).options[1].values, for: nil)
        try engine.set(["sidebar.verticalTabs": .bool(true)], for: nil)
        try engine.apply(one())
        #expect(try one().waitingChanges == 2, "strict tracking protection is one change, not eleven")
    }

    @Test func studiesAreOffOnceTechnicalDataIs() {
        func status(_ name: String, _ shared: [String: PrefValue]) -> PrefStatus {
            .of(name, desired: .bool(false), applied: .bool(false), current: shared[name], startedSinceApply: true, defaults: .init(), shared: shared)
        }
        let studies = "app.shield.optoutstudies.enabled", data = "datareporting.healthreport.uploadEnabled"
        #expect(status(studies, [studies: .bool(true), data: .bool(false)]) == .inSync, "Firefox ignores it, and its box can't be clicked")
        #expect(status(data, [studies: .bool(true), data: .bool(true)]) == .telemetryOn, "the switch that stops studies too")
    }

    @Test func whatEqualsTheDefaultIsNotWaiting() throws {
        try h.write("user_pref(\"known\", true);\nuser_pref(\"num\", 0);\n", h.paths.master)
        try engine.apply(one())
        try h.start(p, defaults: Self.defaults)
        try engine.set(["num": .int(4)], for: nil)
        try engine.apply(one())
        #expect(try one().status("known") == .inSync, "Firefox leaves it out of prefs.js, but it has the value")
        #expect(try one().status("num") == .waitingForRestart)
    }

    @Test func workOnTwoProfilesAtOnceKeepsBothRecords() async throws {
        let q = try h.makeProfile("bb.home", prefs: "user_pref(\"num\", 9);\n")
        try h.register([(p, "Work"), (q, "Home")])
        try h.write("user_pref(\"num\", 1);\n", h.paths.master)
        let profiles = try engine.load().profiles
        for _ in 0..<40 {
            try? FileManager.default.removeItem(at: h.paths.state)
            for p in profiles { try? FileManager.default.removeItem(at: p.profile.userJS) }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for p in profiles { group.addTask { [engine] in try engine.apply(p) } }
                try await group.waitForAll()
            }
            let kept = try AppState.load(h.paths.state).profiles
            #expect(kept[p.id]?.earlier["num"] != nil && kept[q.id]?.earlier["num"] != nil)
        }
    }

    @Test func neverRestartsSomethingThatIsNotFirefox() async throws {
        let holder = Process(), out = Pipe(), hold = Pipe()
        holder.executableURL = URL(filePath: "/usr/bin/perl")
        holder.arguments = ["-e", "use Fcntl; open(F,'>',$ARGV[0]); my $l=pack('q q l s s',0,0,0,F_WRLCK,0); fcntl(F,F_SETLK,$l) or die; $|=1; print 'x'; <STDIN>;", p.lockFile.path]
        holder.standardOutput = out
        holder.standardInput = hold
        try holder.run()
        #expect(try out.fileHandleForReading.read(upToCount: 1) == Data("x".utf8))
        await #expect(throws: RestartError.notFirefox) { try await engine.restart(p) }
        #expect(holder.isRunning)
        try hold.fileHandleForWriting.close()
        holder.waitUntilExit()
    }
}

extension EngineTests {
    private func css(_ p: FirefoxProfile, _ name: String = "userChrome.css") throws -> String? { try Files.readIfPresent(p.chrome.appending(path: name)) }

    @Test func stylingIsSharedAndCanBeUndone() throws {
        let q = try h.makeProfile("bb.other"), r = try h.makeProfile("cc.styled")
        try h.register([(p, "Work"), (q, "Other"), (r, "Styled")])
        try h.write("bar", p.chrome.appending(path: "userChrome.css"))
        try h.write("pic", p.chrome.appending(path: "img/a.svg"))
        try h.write("mine", r.chrome.appending(path: "userContent.css"))
        func all() throws -> [ProfileSnapshot] { try engine.load().profiles }
        #expect(try all().allSatisfy { $0.styling == .notManaged })

        try engine.importStyling(from: p)
        #expect(try all().map(\.styling) == [.inSync, .notApplied, .different])
        #expect(try engine.load().master.entries[Engine.loadsStyling] == .value(.bool(true)), "or Firefox ignores the files")
        for s in try all() { try engine.applyStyling(s) }
        #expect(try css(q) == "bar" && css(q, "img/a.svg") == "pic")
        #expect(try css(r) == nil && css(r, "userContent.css") == "mine", "its own is left alone")

        // An edit to the shared files reaches the profiles that use them, removals included.
        try h.write("bar2", h.paths.sharedStyling.appending(path: "userChrome.css"))
        try FileManager.default.removeItem(at: h.paths.sharedStyling.appending(path: "img"))
        #expect(try all().map(\.styling) == [.notApplied, .notApplied, .different])
        for s in try all() { try engine.applyStyling(s) }
        #expect(try css(p) == "bar2" && css(q) == "bar2" && css(q, "img/a.svg") == nil)

        // Everyone's, none, and back to what it had.
        try engine.useStyling(.shared, in: r)
        #expect(try css(r) == "bar2" && css(r, "userContent.css") == nil)
        try engine.useStyling(.none, in: r)
        #expect(!FileManager.default.fileExists(atPath: r.chrome.path))
        #expect(try all()[2].styling == .inSync && all()[2].hasSavedStyling)
        try engine.useStyling(.own, in: r)
        #expect(try css(r, "userContent.css") == "mine" && all()[2].styling == .own)
        try engine.useStyling(.own, in: p)
        #expect(try css(p) == "bar", "even the profile it came from")
        #expect(try FileManager.default.contentsOfDirectory(atPath: r.directory.path).allSatisfy { !$0.contains("foxkeeper") })
    }

    @Test func stylingEditedInAProfileIsKept() throws {
        try h.write("shared", h.paths.sharedStyling.appending(path: "userChrome.css"))
        try engine.applyStyling(one())
        try h.write("edited", p.chrome.appending(path: "userChrome.css"))
        #expect(try one().styling == .different)
        try engine.applyStyling(one())
        #expect(try css(p) == "edited")
        try engine.useStyling(.shared, in: p)
        try engine.useStyling(.own, in: p)
        #expect(try css(p) == "edited")
    }

    @Test func stylingBehindALinkIsNotTouched() throws {
        let dotfiles = h.paths.home.appending(path: "dotfiles")
        try h.write("linked", dotfiles.appending(path: "userChrome.css"))
        try FileManager.default.createSymbolicLink(at: p.chrome, withDestinationURL: dotfiles)
        try h.write("shared", h.paths.sharedStyling.appending(path: "userChrome.css"))
        #expect(try one().styling == .different)
        try engine.useStyling(.shared, in: p)
        #expect(try css(p) == "shared" && h.read(dotfiles.appending(path: "userChrome.css")) == "linked")
        try engine.useStyling(.own, in: p)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: p.chrome.path) == dotfiles.path, "the link is back")
    }

    @Test func stylingWaitsForARestartAndCopiedFilesAreRecognized() throws {
        let shared = h.paths.sharedStyling.appending(path: "userChrome.css")
        try h.write("one", shared)
        try h.write("one", p.chrome.appending(path: "userChrome.css"))
        #expect(try one().styling == .inSync)
        try h.write("two", shared)
        #expect(try one().styling == .notApplied, "copied by hand, but it follows the shared one")
        try whileOpen {
            Thread.sleep(forTimeInterval: 0.02)
            let before = try one().waitingChanges
            try engine.applyStyling(one())
            #expect(try css(p) == "two")
            #expect(try one().styling == .waiting && one().waitingChanges == before + 1)
        }
        #expect(try one().styling == .inSync)
    }

    @Test func readsAStateFileFromBeforeStyling() throws {
        try h.write(#"{"version":1,"profiles":{"Profiles/aa.work":{"earlier":{},"cleanup":{},"resets":[],"shortcutsPending":false,"overrideFile":"Work.js"}}}"#, h.paths.state)
        #expect(try one().styling == .notManaged)
    }
}
