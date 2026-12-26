#if DEBUG
import AppKit
import FoxkeeperCore

/// Debug builds only: clicks through the app from the inside, on demo data. `make uitest`.
@MainActor enum DebugUITest {
    nonisolated static var isOn: Bool { ProcessInfo.processInfo.environment["FOXKEEPER_UITEST"] != nil }

    @MainActor struct Element {
        let object: NSObject, window: NSWindow
        private func call<T>(_ name: String, _ get: (NSAccessibilityProtocol) -> T?) -> T? {
            // SwiftUI's nodes answer these without declaring the protocol.
            object.responds(to: NSSelectorFromString(name)) ? get(unsafeBitCast(object, to: NSAccessibilityProtocol.self)) : nil
        }
        var role: String { call("accessibilityRole") { $0.accessibilityRole()?.rawValue } ?? "" }
        var texts: [String] {
            [call("accessibilityLabel") { $0.accessibilityLabel() }, call("accessibilityTitle") { $0.accessibilityTitle() },
             call("accessibilityValue") { $0.accessibilityValue() as? String }].compactMap { $0 }.filter { !$0.isEmpty }
        }
        var children: [Element] {
            (call("accessibilityChildren") { $0.accessibilityChildren() } ?? []).compactMap { $0 as? NSObject }.map { Element(object: $0, window: $0 as? NSWindow ?? window) }
        }
        var frame: NSRect { call("accessibilityFrame") { $0.accessibilityFrame() } ?? .zero }
        var isEnabled: Bool { call("isAccessibilityEnabled") { $0.isAccessibilityEnabled() } ?? true }

        /// Presses the control the way assistive apps do, which also works while another app is in front.
        /// macOS ignores the first mouse click on a background window.
        func press() async {
            if call("accessibilityPerformPress", { $0.accessibilityPerformPress() }) == true {
                try? await Task.sleep(for: .milliseconds(500))
            } else { await click() }
        }

        /// A real mouse click in the middle of the element.
        func click() async {
            let p = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                NSApp.postEvent(e, atStart: false)
                try? await Task.sleep(for: .milliseconds(40))
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// SwiftUI builds its accessibility tree only once an assistive client asks for it.
    static func enableTree() {
        let sel = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for o in [NSApp as NSObject] + NSApp.windows.map({ $0 as NSObject }) where o.responds(to: sel) {
            o.perform(sel, with: true as NSNumber, with: "AXEnhancedUserInterface" as NSString)
        }
    }

    static func all() -> [Element] {
        var out: [Element] = [], seen = Set<ObjectIdentifier>()
        func walk(_ e: Element, _ depth: Int) {
            guard depth < 60, seen.insert(ObjectIdentifier(e.object)).inserted else { return }
            out.append(e)
            for c in e.children { walk(c, depth + 1) }
        }
        for w in NSApp.windows where w.isVisible { walk(Element(object: w, window: w), 0) }
        return out
    }

    // MARK: Finding and using controls

    private static func check(_ ok: Bool, _ what: String) {
        print(ok ? "ok   " : "FAIL ", what)
        guard !ok else { return }
        print("      visible:", Set(all().flatMap(\.texts)).sorted().prefix(60).map { String($0.prefix(60)) }, NSApp.windows.map { "\($0.title) \($0.isVisible) \($0.occlusionState.rawValue)" })
        print("UI TEST FAILED")
        fflush(stdout)
        exit(1)
    }

    /// Exact matches first, and sheets and popovers before the main window.
    static func find(_ text: String, role: String? = nil) -> Element? {
        let c = all().filter { e in (role == nil || e.role == role) && !(e.object is NSWindow) && e.frame.width > 0 }
        for matches: (String) -> Bool in [{ $0 == text }, { $0.hasPrefix(text) }] {
            let hits = c.filter { $0.texts.contains(where: matches) }
            if let e = hits.last(where: { $0.window.title != "Foxkeeper" && !($0.window is NSPanel && $0.window.title == "Item-0") }) ?? hits.last { return e }
        }
        return nil
    }

    /// Waits up to three seconds: windows and popovers open and close with an animation.
    private static func wait(until done: () -> Bool) async {
        for _ in 0..<30 where !done() { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private static func press(_ text: String, role: String? = "AXButton") async {
        await wait { find(text, role: role) != nil }
        guard let e = find(text, role: role) else {
            print("      visible:", Set(all().flatMap(\.texts)).sorted().prefix(80).map { String($0.prefix(60)) })
            check(false, "find “\(text)”")
            return
        }
        await e.press()
    }

    private static func choosePopUp(_ label: String, _ item: String) async {
        let cells = all().compactMap { $0.object as? NSPopUpButtonCell }
        guard let cell = cells.first(where: { $0.accessibilityLabel() == label || $0.controlView?.accessibilityLabel() == label }), let i = cell.menu?.items.firstIndex(where: { $0.title == item }) else {
            print("      menus:", cells.map { "\($0.accessibilityLabel() ?? "-")/\($0.controlView?.accessibilityLabel() ?? "-")/\($0.title ?? "-")" })
            return check(false, "choose “\(item)” for \(label)")
        }
        cell.menu?.performActionForItem(at: i)
        try? await Task.sleep(for: .milliseconds(600))
    }

    private static func choose(_ item: String, inPopUpShowing current: String) async {
        guard let cell = find(current, role: "AXPopUpButton")?.object as? NSPopUpButtonCell, let menu = cell.menu,
              let i = menu.items.firstIndex(where: { $0.title == item }) else { check(false, "choose “\(item)”"); return }
        menu.performActionForItem(at: i)
        try? await Task.sleep(for: .milliseconds(600))
    }

    /// Types into the window's text field the way the keyboard does.
    private static func type(_ text: String) async {
        func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? v.subviews.flatMap(fields) }
        guard let w = main, let f = w.contentView.map(fields)?.first else { check(false, "find the search field"); return }
        w.makeFirstResponder(f)
        f.currentEditor()?.selectAll(nil)
        (f.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        try? await Task.sleep(for: .milliseconds(600))
    }

    private static var main: NSWindow? { NSApp.windows.first { $0.title == "Foxkeeper" } }

    // MARK: The test

    static func run(_ model: AppModel) async {
        try? await Task.sleep(for: .seconds(2))
        enableTree()
        try? await Task.sleep(for: .seconds(1))
        let paths = model.paths
        func read(_ u: URL) -> String { (try? String(contentsOf: u, encoding: .utf8)) ?? "" }
        func profile(_ name: String) -> FirefoxProfile { model.profiles.first { $0.profile.name == name }!.profile }
        let work = paths.overrides.appending(path: "Work.js"), home = paths.overrides.appending(path: "Home.js")
        func later(_ what: String, _ done: () -> Bool) async { await wait(until: done); check(done(), what) }

        await later("the window says that telemetry is on") { find("Firefox still has telemetry on") != nil }

        // Import.
        await press("Import from a Profile…")
        await choose("Home", inPopUpShowing: "Choose…")
        await press("Import")
        check(read(paths.master).contains("user_pref(\"network.trr.mode\", 3);") && !read(paths.master).contains("browser.region"), "import fills the file for everyone, without Firefox's leftovers")
        check(read(home).contains("safebrowsing.malware") && !read(paths.master).contains("safebrowsing"), "Safe Browsing stays with one profile")
        check(read(paths.masterShortcuts).contains("toggleSidebarKb"), "import takes the shortcuts")
        check(read(paths.sharedStyling.appending(path: "userChrome.css")).contains("nav-bar"), "import takes the styling")
        await later("the window says the import isn't applied yet") { find("Not applied yet") != nil }
        check(!FileManager.default.fileExists(atPath: profile("Home").userJS.path), "and nothing changed in Firefox")

        // A switch counts right away, for one profile or everyone.
        await press("Vertical tabs")
        check(find("Find it in Firefox") != nil && find("sidebar.\u{200B}verticalTabs") != nil, "a setting's details show its about:config name")
        await press("Vertical tabs, Work", role: nil)
        await later("a profile's own value is saved") { read(work).contains("user_pref(\"sidebar.verticalTabs\", false);") }
        await later("and applied to it") { read(profile("Work").userJS).contains("verticalTabs\", false") }
        check(read(profile("Lab").userJS).contains("verticalTabs\", true"), "the others keep everyone's value")
        await later("the list says who differs") { all().contains { $0.texts.contains { $0.hasPrefix("Vertical tabs") && $0.contains("Off in Work") } } }
        check(!read(profile("Work").prefsJS).contains("verticalTabs"), "a profile's prefs.js isn't touched for that")

        // Files change all the time while Firefox runs. That must not disturb the window.
        try? (read(work) + "user_pref(\"typed.elsewhere\", 1);\n").write(to: work, atomically: true, encoding: .utf8)
        try? await Task.sleep(for: .seconds(2))
        check(find("Vertical tabs, Work") != nil, "the details stay open when a file changes")
        await press("Same as everyone")
        await later("“Same as everyone” removes its own value, and only that") { !read(work).contains("verticalTabs") && read(work).contains("typed.elsewhere") }

        await press("DNS over HTTPS")
        await later("a renamed option says what Firefox calls it") { find("“Always encrypted” is called") != nil && find("Custom, with “Always warn me if secure DNS isn’t available” ticked") != nil }
        await press("Window density")
        await choosePopUp("Window density, Work", "Automatic (default)")
        await later("a menu can leave a setting to Firefox in one profile") { read(work).contains("firefox_default(\"browser.uidensity\");") }
        await press("Open previous windows and tabs, everyone", role: nil)
        await later("a switch in the list changes it for everyone") { read(paths.master).contains("user_pref(\"browser.startup.page\", 1);") }
        await press("Shorten addresses in the address bar")
        await press("Leave it to Firefox")
        await later("“Leave it to Firefox” stops managing it") { !read(paths.master).contains("trimURLs") }

        // Search finds unused settings too, by any name.
        await type("cfr.features")
        check(find("Left to Firefox so far") != nil && find("Recommend features as you browse") != nil, "search finds a setting by its about:config name")
        await press("Recommend features as you browse, everyone", role: nil)
        await later("switching it starts managing it") { read(paths.master).contains("cfr.features\", false") }
        await type("containers")
        check(find("Select a container for each new tab, everyone") != nil && find("Use Container Tabs, everyone") != nil, "search finds settings from all of Firefox's pages")
        check(find("Your list of containers") != nil, "and says what can't be shared")
        await type("dom.event.contextmenu")
        check(find("Only in about:config") != nil, "search covers about:config")
        await press("dom.event.contextmenu.enabled, everyone", role: nil)
        await later("and those can be set too") { read(paths.master).contains("user_pref(\"dom.event.contextmenu.enabled\", false);") }
        await type("no such setting")
        check(find("Neither Firefox's settings nor about:config has") != nil, "only a name Firefox doesn't have finds nothing")
        await press("Clear search")

        // Home starts, and something is changed inside Firefox.
        try? Data().write(to: profile("Home").lockFile)
        try? read(profile("Home").userJS).replacingOccurrences(of: "sortByRecentlyUsed\", true", with: "sortByRecentlyUsed\", false").write(to: profile("Home").prefsJS, atomically: true, encoding: .utf8)
        await later("a change made inside Firefox shows up") { find("Changed inside Firefox", role: "AXButton") != nil }
        await press("Changed inside Firefox")
        await press("Ctrl+Tab cycles")
        await press("Use everywhere")
        await later("and can be shared with everyone") { read(paths.master).contains("sortByRecentlyUsed\", false") }

        await press("Telemetry")
        check(find("Turn off “Allow Firefox to run feature studies”") == nil, "the telemetry page doesn't send you to a box that can't be clicked")
        check(find("Turn off “Send daily usage ping to Mozilla”") != nil && all().contains { $0.texts.contains { $0.contains("Permissions and data") } }, "the telemetry page gives the right directions")
        await press("Keyboard shortcuts")
        check(find("Show or hide the sidebar") != nil && find("⌃S") != nil, "the shortcuts page lists them")
        await press("Custom styling")
        check(read(profile("Lab").chrome.appending(path: "userChrome.css")).contains("nav-bar"), "a profile without styling gets the shared one")
        let its = profile("Work").chrome.appending(path: "userContent.css"), shared = profile("Work").chrome.appending(path: "userChrome.css")
        check(!read(its).isEmpty && read(shared).isEmpty, "a profile with its own keeps it")
        await choosePopUp("Styling for Work", "Same as everyone")
        await later("until you choose the shared one") { read(its).isEmpty && !read(shared).isEmpty }
        await choosePopUp("Styling for Work", "None")
        await later("or none") { read(shared).isEmpty }
        await choosePopUp("Styling for Work", "Its own")
        await later("and its own comes back") { !read(its).isEmpty && read(shared).isEmpty }
        await press("Lab")
        check(find("Lab does everything the same as everyone.") != nil, "a profile's page says when nothing differs")

        // A change typed in another editor waits for Apply.
        try? (read(paths.master) + "user_pref(\"typed.in.editor\", 1);\n").write(to: paths.master, atomically: true, encoding: .utf8)
        await later("an edit in another editor waits") { find("Not applied yet") != nil }
        await press("Apply")
        await later("until you click Apply") { read(profile("Lab").userJS).contains("typed.in.editor") }
        check(read(profile("Lab").customKeys).contains("toggleSidebarKb"), "which brings the shortcuts too")
        await later("then there is nothing left to apply") { find("Not applied yet") == nil }

        // Lab is open, held by a stand-in for Firefox. It isn't Firefox, so the app must never quit it.
        try? read(profile("Lab").userJS).write(to: profile("Lab").prefsJS, atomically: true, encoding: .utf8)
        let open = Process(), hold = Pipe()
        open.executableURL = URL(filePath: "/usr/bin/perl")
        open.arguments = ["-e", "use Fcntl; open(F,'>',$ARGV[0]); my $l=pack('q q l s s',0,0,0,F_WRLCK,0); fcntl(F,F_SETLK,$l) or die; <STDIN>;", profile("Lab").lockFile.path]
        open.standardInput = hold
        do { try open.run() } catch { check(false, "open a profile: \(error)") }
        await later("an open profile shows as open") { model.profiles.contains { $0.profile.name == "Lab" && $0.isRunning } }
        check(find("Lab needs a restart") == nil, "nothing to restart for yet")
        await press("All settings")
        await press("Vertical tabs, everyone", role: nil)
        await later("a change offers to restart the open profile") { find("Lab needs a restart to finish 1 change", role: nil) != nil }
        check(find("Home needs a restart") == nil && find("Work needs a restart") == nil, "but not the closed ones")
        await press("Restart Now…")
        await later("it warns when the tabs won't come back") { find("Lab's tabs won't come back") != nil && find("Restart and Lose Tabs", role: "AXButton") != nil }
        await press("Cancel")
        await later("Cancel closes the question") { find("Lab's tabs won't come back") == nil }
        await press("Later")
        await later("Later puts it away") { find("Lab needs a restart") == nil }
        await press("Open previous windows and tabs, everyone", role: nil)
        await later("another change asks again") { find("Lab needs a restart to finish 2 changes") != nil }
        await press("Restart Now…")
        await later("the question is milder when tabs reopen") { find("Restart Lab?") != nil && find("Restart and Lose Tabs") == nil }
        await press("Restart", role: "AXButton")
        await later("a program that isn't Firefox is left alone") { find("Another program is using this profile") != nil }
        check(open.isRunning, "and keeps running")
        await press("OK")
        try? hold.fileHandleForWriting.close()
        await later("closing the profile finishes the change without a restart") { find("Lab needs a restart") == nil }

        main?.miniaturize(nil)
        await wait { main?.isMiniaturized == true }
        let second = Process()
        second.executableURL = Bundle.main.executableURL
        do { try second.run() } catch { check(false, "start a second copy: \(error)") }
        await wait { !second.isRunning }
        check(!second.isRunning && second.terminationStatus == 0, "a second copy quits by itself")
        await later("and the first one shows its window instead") { main?.isMiniaturized == false && main?.isVisible == true }

        print("UI TEST PASSED")
        fflush(stdout)
        main?.performClose(nil)
        try? await Task.sleep(for: .seconds(5))
        check(false, "closing the window quits the app")
    }
}
#endif
