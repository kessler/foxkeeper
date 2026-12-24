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

    /// Opens the menu bar menu with a real click, reads it, and optionally picks an item.
    private static func statusMenu(pick: String? = nil) async -> [String] {
        func button(_ v: NSView) -> NSStatusBarButton? { (v as? NSStatusBarButton) ?? v.subviews.lazy.compactMap(button).first }
        guard let b = NSApp.windows.lazy.compactMap({ $0.contentView.flatMap(button) }).first else { check(false, "find the menu bar item"); return [] }
        final class Box: @unchecked Sendable { var titles: [String] = [] }
        let box = Box()
        let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in
            nonisolated(unsafe) let menu = n.object as? NSMenu
            MainActor.assumeIsolated {
                guard let menu else { return }
                RunLoop.main.perform(inModes: [.eventTracking, .common]) {
                    MainActor.assumeIsolated {
                        box.titles = menu.items.map { $0.isSeparatorItem ? "--" : $0.title + ($0.subtitle.map { " / " + $0 } ?? "") + ($0.isEnabled ? "" : " (disabled)") + ($0.state == .on ? " (on)" : "") }
                        menu.cancelTrackingWithoutAnimation()
                        if let pick, let i = menu.items.firstIndex(where: { $0.title == pick }) { menu.performActionForItem(at: i) }
                    }
                }
            }
        }
        b.performClick(nil)
        try? await Task.sleep(for: .seconds(1))
        NotificationCenter.default.removeObserver(token)
        return box.titles
    }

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

        check(find("Firefox still has telemetry on") != nil, "the window says that telemetry is on")

        // Import.
        await press("Import from a Profile…")
        await choose("Home", inPopUpShowing: "Choose…")
        await press("Import")
        check(read(paths.master).contains("user_pref(\"network.trr.mode\", 3);") && !read(paths.master).contains("browser.region"), "import fills the file for everyone, without Firefox's leftovers")
        check(read(home).contains("safebrowsing.malware") && !read(paths.master).contains("safebrowsing"), "Safe Browsing stays with one profile")
        check(read(paths.masterShortcuts).contains("toggleSidebarKb"), "import takes the shortcuts")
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
        check(find("Turn off “Allow Firefox to run feature studies”") != nil && all().contains { $0.texts.contains { $0.contains("Permissions and data") } }, "the telemetry page gives the right directions")
        await press("Keyboard shortcuts")
        check(find("Show or hide the sidebar") != nil && find("⌃S") != nil, "the shortcuts page lists them")
        await press("Lab")
        check(find("Lab does everything the same as everyone.") != nil, "a profile's page says when nothing differs")

        // A change typed in another editor waits for Apply.
        try? (read(paths.master) + "user_pref(\"typed.in.editor\", 1);\n").write(to: paths.master, atomically: true, encoding: .utf8)
        await later("an edit in another editor waits") { find("Not applied yet") != nil }
        var menu = await statusMenu()
        print("      menu:", menu)
        check(menu.contains { $0.hasPrefix("Lab") && $0.contains("Not applied yet") } && menu.contains { $0.contains("Telemetry is on") }, "the menu shows each profile's state and the telemetry warning")
        _ = await statusMenu(pick: "Apply to All Profiles")
        await later("“Apply to All Profiles” works from the menu") { read(profile("Lab").userJS).contains("typed.in.editor") }
        check(read(profile("Lab").customKeys).contains("toggleSidebarKb"), "with the shortcuts")
        try? await Task.sleep(for: .seconds(1))
        menu = await statusMenu()
        check(menu.contains("Apply to All Profiles (disabled)"), "then there is nothing left to apply")

        NSApp.windows.first { $0.title == "Foxkeeper" }?.performClose(nil)
        try? await Task.sleep(for: .seconds(1))
        check(NSApp.activationPolicy() == .accessory, "closing the window leaves only the menu bar item")
        _ = await statusMenu(pick: "Open Foxkeeper…")
        try? await Task.sleep(for: .seconds(1))
        check(NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible }, "the menu opens the window again")

        NSApp.windows.first { $0.title == "Foxkeeper" }?.performClose(nil)
        try? await Task.sleep(for: .seconds(1))
        check(!NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible }, "the window is closed")
        // The event Finder, Spotlight and the Dock send when a running app is opened again.
        let reopen = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication), targetDescriptor: .currentProcess(),
                                            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        do { try reopen.sendEvent(options: .noReply, timeout: 5) } catch { check(false, "send the reopen event: \(error)") }
        try? await Task.sleep(for: .seconds(1))
        check(NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } && NSApp.activationPolicy() == .regular, "opening the app again shows the window and Dock icon")

        NSApp.windows.first { $0.title == "Foxkeeper" }?.performClose(nil)
        await wait { !NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } }
        let second = Process()
        second.executableURL = Bundle.main.executableURL
        do { try second.run() } catch { check(false, "start a second copy: \(error)") }
        await wait { !second.isRunning }
        check(!second.isRunning && second.terminationStatus == 0, "a second copy quits by itself")
        if second.isRunning { second.terminate() }
        await wait { NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } }
        check(NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } && NSApp.activationPolicy() == .regular, "and the first one shows its window instead")

        print("UI TEST PASSED")
        NSApp.terminate(nil)
    }
}
#endif
