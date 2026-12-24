#if DEBUG
import FoxkeeperCore
import SwiftUI

/// Debug builds only: renders the window to PNG files, on demo data.
/// FOXKEEPER_HOME=/tmp/demo FOXKEEPER_SHOTS=/tmp/shots build/Foxkeeper.app/Contents/MacOS/Foxkeeper
@MainActor enum DebugShots {
    static var folder: URL? {
        let e = ProcessInfo.processInfo.environment
        return e["FOXKEEPER_HOME"] == nil ? nil : e["FOXKEEPER_SHOTS"].map { URL(filePath: $0) }
    }

    static func run(_ model: AppModel, to folder: URL) async {
        for _ in 0..<50 where model.snapshot == nil { await pause(0.1) }
        guard let first = model.profiles.first else { print("shots: nothing loaded, \(model.phase)"); exit(1) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await shot("empty", .all, model, folder)
        await render("import", ImportSheet(snapshot: model.snapshot!, source: first.id), NSSize(width: 800, height: 560), model, folder, light: false)
        model.perform { e in
            try e.importSettings(Importer.candidates(first, master: model.snapshot!.master), from: first)
            try e.importShortcuts(from: first.profile)
        }
        await pause(1.5)
        await shot("not-applied", .all, model, folder)
        // Home "starts" and changes something; Work and Lab stay closed.
        model.change { try $0.set(Catalog.item(for: "sidebar.verticalTabs", type: nil).options[0].values, for: model.profiles[1]) }
        await pause(2.5)
        try? Data().write(to: first.profile.lockFile)
        if let user = try? String(contentsOf: first.profile.userJS, encoding: .utf8) {
            try? user.replacingOccurrences(of: "sortByRecentlyUsed\", true", with: "sortByRecentlyUsed\", false").write(to: first.profile.prefsJS, atomically: true, encoding: .utf8)
        }
        await pause(2.5)
        await shot("list", .all, model, folder)
        await shot("details", .all, model, folder, selected: "browser.safebrowsing.malware.enabled")
        await shot("details-changed", .page(.tabs), model, folder, selected: "browser.ctrlTab.sortByRecentlyUsed")
        await shot("details-text", .page(.languages), model, folder, selected: "browser.translations.neverTranslateLanguages")
        await shot("profile", .profile(model.profiles[1].id), model, folder)
        await shot("telemetry", .telemetry, model, folder)
        await shot("shortcuts", .shortcuts, model, folder)
        await shot("search", .all, model, folder, search: "tab")
        await shot("light", .all, model, folder, selected: "browser.contentblocking.category", light: true)
        print("shots: done")
        exit(0)
    }

    private static func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    private static func shot(_ name: String, _ place: Place, _ model: AppModel, _ folder: URL, selected: String? = nil, search: String = "", light: Bool = false) async {
        guard let s = model.snapshot else { return }
        UserDefaults.standard.set(selected != nil, forKey: HomeView.detailsKey)
        await render(name, HomeView(snapshot: s, place: place, selected: selected, search: search), NSSize(width: 1120, height: 760), model, folder, light: light)
    }

    private static func render(_ name: String, _ view: some View, _ size: NSSize, _ model: AppModel, _ folder: URL, light: Bool) async {
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        w.contentView = NSHostingView(rootView: view.environment(model).frame(width: size.width, height: size.height).background(Theme.den).foregroundStyle(Theme.ink))
        w.orderBack(nil)
        await pause(0.6)
        guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
        w.close()
    }
}
#endif
