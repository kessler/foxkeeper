#if DEBUG
import AppKit
import FoxkeeperCore

/// Debug builds only: clicks through the app from the inside, on demo data. `make uitest`.
@MainActor enum DebugUITest {
    nonisolated static var isOn: Bool { ProcessInfo.processInfo.environment["FOXKEEPER_UITEST"] != nil }
    /// What the app would have told macOS. The test itself never shows in the Dock or takes the focus.
    static var windowed = false

    /// Fully transparent windows work like any other, but nobody has to look at them.
    static func hideWindows() {
        for name in [NSWindow.didUpdateNotification, NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { n in
                nonisolated(unsafe) let object = n.object
                MainActor.assumeIsolated {
                    guard let w = object as? NSWindow, w.alphaValue != 0, !String(describing: type(of: w)).contains("StatusBar") else { return }
                    w.alphaValue = 0
                    w.ignoresMouseEvents = true
                }
            }
        }
    }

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

    private static func choose(_ item: String, inPopUpShowing current: String) async {
        guard let cell = find(current, role: "AXPopUpButton")?.object as? NSPopUpButtonCell, let menu = cell.menu,
              let i = menu.items.firstIndex(where: { $0.title == item }) else { check(false, "choose “\(item)”"); return }
        menu.performActionForItem(at: i)
        try? await Task.sleep(for: .milliseconds(600))
    }

    private static func tables() -> [NSTableView] {
        func walk(_ v: NSView) -> [NSTableView] { (v as? NSTableView).map { [$0] } ?? v.subviews.flatMap(walk) }
        return NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(walk)
    }

    private static func text(_ view: NSView?) -> String {
        guard let view, let w = view.window else { return "" }
        func walk(_ e: Element, _ d: Int) -> [String] { d > 12 ? [] : e.texts + e.children.flatMap { walk($0, d + 1) } }
        return walk(Element(object: view, window: w), 0).joined(separator: " ")
    }

    /// Row and column of a setting in the front-most table.
    private static func cell(_ setting: String, _ column: String) -> (NSTableView, Int, Int)? {
        guard let t = tables().last, let c = t.tableColumns.firstIndex(where: { $0.title == column }) else { return nil }
        for r in 0..<t.numberOfRows where text(t.view(atColumn: 0, row: r, makeIfNecessary: true)).contains(setting) { return (t, r, c) }
        return nil
    }

    private static func cellText(_ setting: String, _ column: String) -> String? {
        cell(setting, column).map { t, r, c in text(t.view(atColumn: c, row: r, makeIfNecessary: true)) }
    }

    private static func clickCell(_ setting: String, _ column: String) async {
        // A click while the previous editor is still closing only closes it.
        await wait { !NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") } }
        guard let (t, r, c) = cell(setting, column), let w = t.window else { check(false, "find the cell for \(setting) in \(column)"); return }
        t.scrollRowToVisible(r)
        try? await Task.sleep(for: .milliseconds(400))
        func button(_ e: Element, _ d: Int) -> Element? { e.role == "AXButton" ? e : d > 12 ? nil : e.children.lazy.compactMap { button($0, d + 1) }.first }
        if let v = t.view(atColumn: c, row: r, makeIfNecessary: true), let b = button(Element(object: v, window: w), 0) {
            await b.press()
            try? await Task.sleep(for: .milliseconds(300))
            return
        }
        let f = t.convert(t.frameOfCell(atColumn: c, row: r), to: nil), p = NSPoint(x: f.minX + 30, y: f.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
            try? await Task.sleep(for: .milliseconds(40))
        }
        try? await Task.sleep(for: .milliseconds(700))
    }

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

        check(find("Telemetry is on: Studies") != nil, "the window warns that Studies is on")

        await press("Import…")
        await choose("Home", inPopUpShowing: "Choose…")
        check(cell("browser.region.update.updated", "Setting") == nil, "import hides Firefox's own leftovers")
        await press("Import")
        check(read(paths.master).contains("user_pref(\"network.trr.mode\", 3);"), "import fills master")
        check(read(home).contains("safebrowsing.malware") && !read(paths.master).contains("safebrowsing"), "Safe Browsing stays with one profile")
        check(read(paths.masterShortcuts).contains("toggleSidebarKb"), "import takes the shortcuts")
        check(!FileManager.default.fileExists(atPath: profile("Home").userJS.path), "importing changes nothing in Firefox")

        check(cellText("sidebar.verticalTabs", "Master")?.contains("true") == true, "the table shows master's value")
        await clickCell("sidebar.verticalTabs", "Work")
        await press("Its own value", role: "AXRadioButton")
        await press("false", role: "AXRadioButton")
        await press("Save")
        check(read(work).contains("user_pref(\"sidebar.verticalTabs\", false);"), "a profile's own value is saved to its file")
        check(cellText("sidebar.verticalTabs", "Work")?.contains("false") == true, "and shown in the table")

        await clickCell("browser.uidensity", "Work")
        await press("Firefox's default", role: "AXRadioButton")
        await press("Save")
        check(read(work).contains("firefox_default(\"browser.uidensity\");"), "“Firefox's default” is saved")

        await clickCell("browser.urlbar.trimURLs", "Master")
        // Files change all the time while Firefox runs. That must not close an open editor.
        try? (read(profile("Lab").prefsJS) + "user_pref(\"signon.rememberSignons\", false);\n").write(to: profile("Lab").prefsJS, atomically: true, encoding: .utf8)
        try? await Task.sleep(for: .seconds(3))
        check(find("Delete", role: "AXButton") != nil, "an open editor survives a change made by Firefox")
        try? (read(work) + "user_pref(\"aaa.typed.elsewhere\", 1);\n").write(to: work, atomically: true, encoding: .utf8)
        try? await Task.sleep(for: .seconds(2))
        check(cell("aaa.typed.elsewhere", "Work") != nil && find("Delete", role: "AXButton") != nil, "and a new row above it")
        await press("Delete")
        check(!read(paths.master).contains("trimURLs"), "a master setting can be deleted")

        await clickCell("toolkit.telemetry.unified", "Lab")
        print("      visible:", all().filter { $0.window.title != "Foxkeeper" }.flatMap(\.texts))
        check(find("Telemetry is always off. It can't be changed here.") != nil && find("Save", role: "AXButton") == nil, "telemetry can't be edited")
        NSApp.windows.first { $0.title == "Foxkeeper" }?.makeKey()

        // The Apply button inside Lab's card.
        if let card = find("Profile Lab"), let apply = card.children.first(where: { $0.texts.contains("Apply") }) { await apply.press() } else { check(false, "find Lab's Apply button") }
        try? await Task.sleep(for: .seconds(2))
        check(read(profile("Lab").userJS).contains("verticalTabs\", true"), "Apply on one card writes that profile")
        check(read(profile("Lab").customKeys).contains("toggleSidebarKb"), "with the shortcuts")
        check(!FileManager.default.fileExists(atPath: profile("Work").userJS.path), "and leaves the others alone")

        var menu = await statusMenu()
        print("      menu:", menu)
        check(menu.contains { $0.hasPrefix("Lab") && $0.contains("waiting for restart") } && menu.contains { $0.hasPrefix("Work") && $0.contains("to apply") }, "the menu shows each profile's state")
        check(menu.contains { $0.contains("Telemetry is on") }, "the menu warns about telemetry")
        _ = await statusMenu(pick: "Apply to All Profiles")
        try? await Task.sleep(for: .seconds(2))
        check(read(profile("Work").userJS).contains("verticalTabs\", false") && !read(profile("Work").userJS).contains("uidensity"), "“Apply to All Profiles” works from the menu")
        check(!read(profile("Work").prefsJS).contains("uidensity"), "and “Firefox's default” cleared the old value")
        menu = await statusMenu()
        check(menu.contains("Apply to All Profiles (disabled)"), "then there is nothing left to apply")

        await press("Shortcuts", role: "AXRadioButton")
        check(find("Toggle sidebar") != nil && find("⌃S") != nil, "the shortcuts page lists them")

        NSApp.windows.first { $0.title == "Foxkeeper" }?.performClose(nil)
        try? await Task.sleep(for: .seconds(1))
        check(!windowed, "closing the window leaves only the menu bar item")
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
        check(NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } && windowed, "opening the app again shows the window and Dock icon")

        NSApp.windows.first { $0.title == "Foxkeeper" }?.performClose(nil)
        await wait { !NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } }
        let second = Process()
        second.executableURL = Bundle.main.executableURL
        do { try second.run() } catch { check(false, "start a second copy: \(error)") }
        await wait { !second.isRunning }
        check(!second.isRunning && second.terminationStatus == 0, "a second copy quits by itself")
        if second.isRunning { second.terminate() }
        await wait { NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } }
        check(NSApp.windows.contains { $0.title == "Foxkeeper" && $0.isVisible } && windowed, "and the first one shows its window instead")

        print("UI TEST PASSED")
        NSApp.terminate(nil)
    }
}
#endif
