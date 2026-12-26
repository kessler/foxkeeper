// Adapted from Pointsman (MIT, see THIRD_PARTY_NOTICES.md).
import AppKit

/// From macOS 27, apps may only open Firefox's data folder if the user picked that folder once.
@MainActor enum FolderAccess {
    private static let key = "firefoxFolderBookmark"
    private static var granted: URL?

    /// Uses the permission from an earlier launch, for as long as the app runs.
    static func restore() {
        guard granted == nil, let data = UserDefaults.standard.data(forKey: key) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else { return }
        if url.startAccessingSecurityScopedResource() { granted = url }
        if stale { save(url) }
    }

    /// Asks once. The panel opens inside the folder, so clicking the button picks exactly that folder.
    static func request(_ folder: URL) -> Bool {
        let panel = NSOpenPanel()
        panel.message = "To manage your Firefox settings, click Grant Access. Foxkeeper reads and writes only settings, shortcuts and custom styling."
        panel.prompt = "Grant Access"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.directoryURL = folder
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        guard url.standardizedFileURL.path == folder.standardizedFileURL.path else {
            let a = NSAlert()
            a.messageText = "That's a different folder"
            a.informativeText = "Foxkeeper needs this folder: \(folder.path)"
            a.runModal()
            return false
        }
        granted?.stopAccessingSecurityScopedResource()
        granted = url.startAccessingSecurityScopedResource() ? url : nil
        save(url)
        return true
    }

    private static func save(_ url: URL) {
        do {
            UserDefaults.standard.set(try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil), forKey: key)
        } catch { NSLog("Foxkeeper: can't remember the folder permission: \(error)") }
    }

    /// Reading alone isn't enough: applying has to write there too.
    nonisolated static func canWrite(_ folder: URL) -> Bool {
        let probe = folder.appending(path: ".foxkeeper-\(UUID().uuidString)")
        do {
            try Data().write(to: probe)
            try FileManager.default.removeItem(at: probe)
            return true
        } catch { return false }
    }
}
