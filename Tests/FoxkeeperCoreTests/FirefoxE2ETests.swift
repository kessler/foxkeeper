import AppKit
import Testing
@testable import FoxkeeperCore

/// Runs a real, headless Firefox on a throwaway profile in a temporary home folder. `make e2e`.
final class HeadlessFirefox {
    let process = Process()
    private var fd: Int32 = -1
    private var buffer: [UInt8] = []
    private var nextID = 0

    struct Failure: Error, CustomStringConvertible { var description: String }

    init(_ profile: FirefoxProfile, home: URL, port: UInt16) throws {
        // Marionette, Firefox's own test interface, takes its port from a pref.
        process.executableURL = URL(filePath: "/Applications/Firefox.app/Contents/MacOS/firefox")
        process.arguments = ["--headless", "--new-instance", "--marionette", "--profile", profile.directory.path]
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["CFFIXED_USER_HOME": home.path, "HOME": home.path, "MOZ_REMOTE_ALLOW_SYSTEM_ACCESS": "1"]) { $1 }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        try connect(port: port)
    }

    /// Talks to a Firefox that something else started with `MOZ_MARIONETTE`.
    init(attachingTo port: UInt16) throws { try connect(port: port) }

    private func connect(port: UInt16) throws {
        var address = sockaddr_in(sin_len: UInt8(MemoryLayout<sockaddr_in>.size), sin_family: sa_family_t(AF_INET), sin_port: port.bigEndian,
                                  sin_addr: in_addr(s_addr: inet_addr("127.0.0.1")), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
        for _ in 0..<150 {
            fd = socket(AF_INET, SOCK_STREAM, 0)
            let rc = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
            if rc == 0 { break }
            close(fd)
            fd = -1
            usleep(200_000)
        }
        guard fd >= 0 else { if process.isRunning { process.terminate() }; throw Failure(description: "Firefox didn't start") }
        var timeout = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        _ = try receive()
        _ = try command("WebDriver:NewSession", [:])
        _ = try command("Marionette:SetContext", ["value": "chrome"])
    }

    func js(_ script: String) throws -> Any? {
        (try command("WebDriver:ExecuteScript", ["script": script, "args": [String](), "sandbox": "system"]) as? [String: Any])?["value"]
    }

    func quit() throws {
        _ = try command("Marionette:Quit", ["flags": ["eAttemptQuit"]])
        close(fd)
        if process.processIdentifier > 0 { process.waitUntilExit() }
    }

    private func command(_ name: String, _ params: [String: Any]) throws -> Any? {
        nextID += 1
        let body = try JSONSerialization.data(withJSONObject: [0, nextID, name, params])
        let message = Array("\(body.count):".utf8) + body
        guard send(fd, message, message.count, 0) == message.count else { throw Failure(description: "can't send") }
        guard let reply = try receive() as? [Any], reply.count == 4 else { throw Failure(description: "bad reply") }
        if let e = reply[2] as? [String: Any] { throw Failure(description: "\(name): \(e["message"] ?? e)") }
        return reply[3]
    }

    private func receive() throws -> Any {
        func more() throws {
            var chunk = [UInt8](repeating: 0, count: 65536)
            let n = recv(fd, &chunk, chunk.count, 0)
            guard n > 0 else { throw Failure(description: "Firefox stopped answering") }
            buffer += chunk[..<n]
        }
        while !buffer.contains(UInt8(ascii: ":")) { try more() }
        let colon = buffer.firstIndex(of: UInt8(ascii: ":"))!
        let length = Int(String(decoding: buffer[..<colon], as: UTF8.self))!
        buffer.removeSubrange(...colon)
        while buffer.count < length { try more() }
        defer { buffer.removeSubrange(..<length) }
        return try JSONSerialization.jsonObject(with: Data(buffer[..<length]))
    }

    deinit { if process.isRunning { process.terminate() } }
}

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["FOXKEEPER_E2E"] == "1"))
struct FirefoxE2ETests {
    @Test func settingsAndShortcutsReachFirefoxAndComeBackOut() throws {
        let h = try TempHome()
        let p = try h.makeProfile("e2e.work", prefs: "user_pref(\"marionette.port\", 2951);\nuser_pref(\"layout.spellcheckDefault\", 2);\n")
        try h.register([(p, "Work")])
        let engine = Engine(paths: h.paths, defaults: try FirefoxDefaults.read(app: URL(filePath: "/Applications/Firefox.app")))
        func one() throws -> ProfileSnapshot { try #require(try engine.load().profiles.first) }
        let read = "const n = arguments0; const b = Services.prefs; switch (b.getPrefType(n)) { case 128: return b.getBoolPref(n); case 64: return b.getIntPref(n); case 32: return b.getStringPref(n); } return null;"
        func pref(_ f: HeadlessFirefox, _ name: String) throws -> PrefValue? {
            switch try f.js(read.replacingOccurrences(of: "arguments0", with: PrefValue.quote(name))) {
            case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): return .bool(n.boolValue)
            case let n as NSNumber: return .int(n.int32Value)
            case let s as String: return .string(s)
            default: return nil
            }
        }

        try h.write("user_pref(\"browser.uidensity\", 1);\nuser_pref(\"browser.urlbar.trimURLs\", false);\nuser_pref(\"layout.spellcheckDefault\", 0);\n", h.paths.master)
        try h.write("user_pref(\"browser.uidensity\", 2);\n", h.override("Work"))
        try h.write("{\"toggleSidebarKb\":{\"modifiers\":\"control\",\"key\":\"S\"}}", h.paths.masterShortcuts)
        var s = try one()
        try engine.apply(s)
        #expect(try engine.applyShortcuts(s))

        // 1. Firefox takes the settings and shortcuts, and telemetry is off.
        var f = try HeadlessFirefox(p, home: h.paths.home, port: 2951)
        #expect(try pref(f, "browser.uidensity") == .int(2), "the override wins")
        #expect(try pref(f, "browser.urlbar.trimURLs") == .bool(false))
        #expect(try pref(f, "layout.spellcheckDefault") == .int(0))
        for (name, off) in KnownPrefs.telemetryOff { #expect(try pref(f, name) == off, "\(name)") }
        usleep(1_500_000)
        let sidebarKey = "const k = window.document.getElementById('toggleSidebarKb'); return k.getAttribute('modifiers') + '+' + k.getAttribute('key');"
        #expect(try f.js(sidebarKey) as? String == "control+S")
        s = try one()
        #expect(s.runningPID == f.process.processIdentifier)
        #expect(s.startedSinceApply)
        #expect(s.status("browser.uidensity") == .inSync)
        #expect(s.status("browser.urlbar.trimURLs") == .inSync)
        #expect(s.shortcuts == .inSync)
        // Marionette itself changes these defaults to "off", so Firefox doesn't store them here.
        let changedByMarionette: Set = ["datareporting.healthreport.uploadEnabled", "datareporting.usage.uploadEnabled"]
        let odd = s.names.subtracting(changedByMarionette).filter { ![.inSync, .unknown].contains(s.status($0)) }
        #expect(odd.isEmpty, "\(odd.map { ($0, s.status($0)) })")

        // 2. A change made in Firefox shows up while it runs.
        _ = try f.js("Services.prefs.setIntPref('browser.uidensity', 1);")
        usleep(1_200_000)
        #expect(try one().status("browser.uidensity") == .changedInFirefox(.int(1)))

        // 3. Dropping settings while it runs leaves prefs.js alone until it quits.
        try h.write("", h.paths.master)
        try h.write("user_pref(\"browser.uidensity\", 2);\n", h.override("Work"))
        let before = try h.read(p.prefsJS)
        try engine.apply(one())
        #expect(try h.read(p.prefsJS) == before)
        #expect(try one().cleanupCount == 2)
        try f.quit()
        #expect(try engine.finishWaitingChanges(p))
        #expect(try one().cleanupCount == 0)

        // 4. Next start: dropped settings are back to what they were, the override is enforced again.
        f = try HeadlessFirefox(p, home: h.paths.home, port: 2951)
        #expect(try pref(f, "browser.uidensity") == .int(2))
        #expect(try pref(f, "browser.urlbar.trimURLs") == .bool(true))
        #expect(try pref(f, "layout.spellcheckDefault") == .int(2))
        try f.quit()
    }

    @Test(.timeLimit(.minutes(2)), arguments: [true, false])
    func restartsOneProfileAndLeavesTheOtherOpen(reopensTabs: Bool) async throws {
        let h = try TempHome()
        let marionette = "user_pref(\"remote.prefs.recommended\", false);\nuser_pref(\"marionette.port\", "
        let work = try h.makeProfile("e2e.work", prefs: marionette + "2952);\nuser_pref(\"layout.spellcheckDefault\", 2);\n")
        let other = try h.makeProfile("e2e.other", prefs: marionette + "2953);\n")
        try h.register([(work, "Work"), (other, "Other")])
        let engine = Engine(paths: h.paths, defaults: try FirefoxDefaults.read(app: URL(filePath: "/Applications/Firefox.app")))
        func snapshot() throws -> ProfileSnapshot { try #require(try engine.load().profiles.first { $0.profile.name == "Work" }) }
        let page = "user_pref(\"browser.startup.page\", \(reopensTabs ? 3 : 1));\n"
        try h.write(page + "user_pref(\"layout.spellcheckDefault\", 0);\n", h.paths.master)
        try engine.apply(snapshot())

        let o = try HeadlessFirefox(other, home: h.paths.home, port: 2953)
        let first = try HeadlessFirefox(work, home: h.paths.home, port: 2952)
        _ = try first.js("window.gBrowser.addTrustedTab('about:license');")
        try await Task.sleep(for: .seconds(2))
        try h.write(page, h.paths.master)
        try engine.apply(snapshot())
        let waiting = try snapshot()
        #expect(waiting.waitingChanges == 1, "\(waiting.names.filter { waiting.status($0) == .waitingForRestart }) \(waiting.cleanupNames)")
        #expect(waiting.reopensTabs == reopensTabs)

        try await engine.restart(work, environment: ["CFFIXED_USER_HOME": h.paths.home.path, "HOME": h.paths.home.path,
                                                     "MOZ_HEADLESS": "1", "MOZ_MARIONETTE": "1", "MOZ_REMOTE_ALLOW_SYSTEM_ACCESS": "1"])
        let pid = try #require(try ProfileLock.owner(of: work))
        #expect(pid != first.process.processIdentifier)
        #expect(!first.process.isRunning)
        #expect(o.process.isRunning, "the other profile stays open")
        let second = try HeadlessFirefox(attachingTo: 2952)
        try await Task.sleep(for: .seconds(2))
        #expect(try snapshot().waitingChanges == 0)
        #expect(try second.js("return Services.prefs.getIntPref('layout.spellcheckDefault');") as? Int == 2, "the dropped setting is back to what it was")
        #expect(try second.js("return window.gBrowser.tabs.some(t => t.linkedBrowser.currentURI.spec == 'about:license');") as? Bool == reopensTabs)
        try second.quit()
        try o.quit()
    }

    @Test func stylingShowsUpAtTheNextStartAndGoesAway() throws {
        let h = try TempHome()
        let from = try h.makeProfile("e2e.from"), p = try h.makeProfile("e2e.styled", prefs: "user_pref(\"marionette.port\", 2954);\n")
        try h.register([(from, "From"), (p, "Styled")])
        // The colour comes from a second file, as many themes do it.
        try h.write("@import url(\"parts/bar.css\");\n", from.chrome.appending(path: "userChrome.css"))
        try h.write("#nav-bar { opacity: 0.5 !important; }\n", from.chrome.appending(path: "parts/bar.css"))
        let engine = Engine(paths: h.paths, defaults: try FirefoxDefaults.read(app: URL(filePath: "/Applications/Firefox.app")))
        func snapshot() throws -> ProfileSnapshot { try #require(try engine.load().profiles.first { $0.profile.name == "Styled" }) }
        func bar(_ f: HeadlessFirefox) throws -> String? { try f.js("return window.getComputedStyle(window.document.getElementById('nav-bar')).opacity;") as? String }

        var f = try HeadlessFirefox(p, home: h.paths.home, port: 2954)
        try engine.importStyling(from: from)
        try engine.apply(snapshot())
        try engine.applyStyling(snapshot())
        #expect(try snapshot().styling == .waiting)
        #expect(try bar(f) == "1", "an open profile doesn't change")
        try f.quit()

        f = try HeadlessFirefox(p, home: h.paths.home, port: 2954)
        #expect(try snapshot().styling == .inSync)
        #expect(try bar(f) == "0.5")
        try engine.useStyling(.none, in: p)
        #expect(try snapshot().styling == .waiting)
        try f.quit()
        f = try HeadlessFirefox(p, home: h.paths.home, port: 2954)
        #expect(try bar(f) == "1")
        try f.quit()
    }

    /// Opens every page of Firefox's settings. A control that we neither offer nor explain fails the test.
    @Test func everyControlOnFirefoxsPagesIsAccountedFor() throws {
        let h = try TempHome()
        let p = try h.makeProfile("e2e.pages", prefs: "user_pref(\"remote.prefs.recommended\", false);\nuser_pref(\"marionette.port\", 2956);\n")
        let f = try HeadlessFirefox(p, home: h.paths.home, port: 2956)
        _ = try f.js("window.gBrowser.selectedTab = window.gBrowser.addTrustedTab('about:preferences');")
        usleep(3_000_000)
        let page = "const page = window.gBrowser.browsers.find(b => b.currentURI.spec.startsWith('about:preferences')).contentWindow; "
        let panes = try #require(try f.js(page + "return [...page.document.querySelectorAll('setting-pane')].map(e => e.getAttribute('data-category'));") as? [String])
        for pane in panes { _ = try f.js(page + "page.gotoPref(\(PrefValue.quote(pane))); return null;"); usleep(150_000) }
        usleep(1_000_000)
        let controls = try #require(try f.js(page + """
        const all = root => [...root.querySelectorAll("*")].flatMap(e => [...(e.matches("setting-control") ? [e] : []), ...(e.shadowRoot ? all(e.shadowRoot) : [])]);
        const input = ["moz-checkbox", "moz-toggle", "moz-select", "moz-radio-group", "moz-visual-picker", "moz-input-text", "moz-input-folder", "moz-input-search", "moz-input-number"];
        return all(page.document).map(e => e.config).filter(c => c && input.includes(c.control || "moz-checkbox"))
          .map(c => [String(c.id), String(c.l10nId || ""), (c.options || []).map(o => String(o.l10nId || "")).join(" ")]);
        """) as? [[String]])
        try f.quit()
        #expect(panes.count > 20 && controls.count > 120, "\(panes.count) pages and \(controls.count) controls: this test no longer sees Firefox's settings")
        let missing = controls.filter { c in ![c[0], c[1]].contains(where: Catalog.explains) && !c[2].split(separator: " ").contains { Catalog.explains(String($0)) } }.map { "\($0[0]) (\($0[1]))" }
        #expect(missing.isEmpty, "\(missing)")
    }

    /// Changes every setting we offer at once, and asks Firefox whether it took them.
    @Test func firefoxTakesEverySetting() throws {
        let h = try TempHome()
        let p = try h.makeProfile("e2e.all", prefs: "user_pref(\"remote.prefs.recommended\", false);\nuser_pref(\"marionette.port\", 2957);\n")
        try h.register([(p, "All")])
        let engine = Engine(paths: h.paths, defaults: try FirefoxDefaults.read(app: URL(filePath: "/Applications/Firefox.app")))
        var wanted: [String: PrefValue] = [:]
        for i in Catalog.items {
            if i.kind == .value {
                switch Catalog.assumedDefaults[i.id] { case .int?: wanted[i.id] = .int(11); default: wanted[i.id] = .string(i.id.contains("color") ? "#112233" : "en") }
            } else if let now = i.option({ _ in nil }) {
                guard i.id != "browser.contentblocking.category" else { continue }  // The settings under it need the level to be "custom".
                for (n, v) in i.options[now == 0 ? 1 : 0].toSet where v != nil || i.prefs.contains(n) { wanted[n] = v ?? Catalog.assumedDefaults[n] }
            }
        }
        wanted["sidebar.main.tools"] = nil  // Firefox adds its own tools to it.
        // A proxy and permanent private browsing would keep this test's own Firefox from working normally.
        for n in ["network.proxy.type", "browser.privatebrowsing.autostart"] { wanted[n] = nil }
        try engine.set(wanted.mapValues { $0 }, for: nil)
        try engine.apply(try #require(try engine.load().profiles.first))
        let f = try HeadlessFirefox(p, home: h.paths.home, port: 2957)
        usleep(2_000_000)
        let now = try #require(try f.js("""
        const b = Services.prefs, out = {};
        for (const n of \(String(decoding: try JSONSerialization.data(withJSONObject: Array(wanted.keys)), as: UTF8.self))) {
          const t = b.getPrefType(n); out[n] = t == 128 ? "b" + Number(b.getBoolPref(n)) : t == 64 ? "i" + b.getIntPref(n) : t == 32 ? "s" + b.getStringPref(n) : "";
        }
        return out;
        """) as? [String: String])
        try f.quit()
        let refused = wanted.filter { n, v in
            switch v { case .bool(let b): return now[n] != "b\(b ? 1 : 0)"; case .int(let i): return now[n] != "i\(i)"; case .string(let s): return now[n] != "s" + s }
        }
        #expect(refused.isEmpty, "\(refused.map { "\($0.key): wanted \($0.value.display), Firefox has \(now[$0.key] ?? "nothing")" }.sorted())")
    }
}

/// Writes RecordedDefaults.swift from a running Firefox. `make record-defaults`, after a Firefox update.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["FOXKEEPER_RECORD"] != nil))
struct RecordDefaults {
    @Test func record() throws {
        let h = try TempHome()
        let p = try h.makeProfile("record", prefs: "user_pref(\"remote.prefs.recommended\", false);\nuser_pref(\"marionette.port\", 2955);\n")
        let f = try HeadlessFirefox(p, home: h.paths.home, port: 2955)
        let text = try #require(try f.js("""
        const d = Services.prefs.getDefaultBranch(""), out = [];
        for (const n of d.getChildList("").sort()) {
          let v;
          try {
            switch (d.getPrefType(n)) {
              case 128: v = "b" + Number(d.getBoolPref(n)); break;
              case 64: v = "i" + d.getIntPref(n); break;
              case 32: v = "s" + d.getStringPref(n); break;
            }
          } catch (e) {}
          // Long ones are Mozilla's own data, and paths and versions belong to this Mac.
          if (!v || /[\\n\\r]/.test(v)) continue;
          out.push(n + "=" + (v.length > 200 || /\\/(Users|private|var)\\//.test(v) ? "s…" : v));
        }
        return Services.appinfo.version + "\\n" + out.join("\\n");
        """) as? String)
        try f.quit()
        let lines = text.split(separator: "\n", maxSplits: 1)
        let out = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/FoxkeeperCore/RecordedDefaults.swift").standardized
        let old = try String(contentsOf: out, encoding: .utf8)
        let mark = "    // Recorded: "
        let head = try #require(old.range(of: mark))
        try (old[..<head.lowerBound] + mark + "Firefox \(lines[0]). Don't edit, run `make record-defaults`.\n    private static let text = ###\"\"\"\n" + lines[1] + "\n\"\"\"###\n}\n").write(to: out, atomically: true, encoding: .utf8)
    }
}
