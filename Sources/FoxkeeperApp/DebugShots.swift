#if DEBUG
import FoxkeeperCore
import SwiftUI

/// Debug builds only: renders the app's own views to PNG files, to check them without a screen.
/// FOXKEEPER_HOME=/tmp/demo FOXKEEPER_SHOTS=/tmp/shots build/Foxkeeper.app/Contents/MacOS/Foxkeeper
@MainActor enum DebugShots {
    static var folder: URL? { ProcessInfo.processInfo.environment["FOXKEEPER_SHOTS"].map { URL(filePath: $0) } }

    static func run(_ model: AppModel, to folder: URL) async {
        for _ in 0..<50 where model.snapshot == nil { try? await Task.sleep(for: .milliseconds(100)) }
        guard let s = model.snapshot, let first = s.profiles.first else { print("shots: nothing loaded, \(model.phase)"); NSApp.terminate(nil); return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await shot("main", SettingsView(snapshot: s), 1100, 720, model, folder)
        await shot("shortcuts", ShortcutsPage(snapshot: s), 760, 420, model, folder)
        await shot("import", ImportSheet(snapshot: s, source: first.id), 800, 560, model, folder)
        await shot("add", AddSettingSheet(snapshot: s), 480, 380, model, folder)
        await shot("access", AccessView(canRead: true), 720, 440, model, folder)
        for p in s.profiles {
            for name in ["browser.uidensity", "app.shield.optoutstudies.enabled"] {
                await shot("cell-\(p.profile.name)-\(name)", ProfileCellEditor(name: name, p: p, master: s.master) {}, 400, 300, model, folder)
            }
        }
        print("shots: done")
        NSApp.terminate(nil)
    }

    private static func shot(_ name: String, _ view: some View, _ width: CGFloat, _ height: CGFloat, _ model: AppModel, _ folder: URL) async {
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(model).frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor)))
        window.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(600))
        guard let v = window.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
        window.close()
    }
}
#endif
