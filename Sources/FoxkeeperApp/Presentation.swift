import AppKit
import FoxkeeperCore
import SwiftUI

extension ProfileSnapshot {
    /// Some settings only start counting when Firefox next starts this profile.
    var isWaiting: Bool { count { $0 == .waitingForRestart } > 0 }
}

/// Menus only show images, not drawn shapes.
@MainActor func dotImage(_ look: ProfileLook) -> Image {
    let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
        let path = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
        NSColor(look.fill).setFill()
        path.fill()
        return true
    }
    return Image(nsImage: image)
}

extension FirefoxLabels {
    var telemetryPage: String { texts["pane-permissions-data-title2"]?.label ?? "Permissions and data" }

    /// Firefox's own wording for the telemetry switches it shares between profiles.
    func telemetryTitle(_ name: String) -> String {
        let id: String
        switch name {
        case "datareporting.healthreport.uploadEnabled": id = "data-collection-health-report"
        case "datareporting.usage.uploadEnabled": id = "data-collection-usage-ping"
        case "app.shield.optoutstudies.enabled": id = "data-collection-run-studies"
        default: id = "data-collection-backlogged-crash-reports"
        }
        return texts[id]?.label ?? KnownPrefs.title(ofSharedTelemetry: name)
    }
}

/// One custom shortcut in readable form, e.g. "⇧⌘N".
func shortcutText(_ key: [String: String]) -> String {
    let base = key["key"].flatMap { $0.isEmpty ? nil : $0 } ?? key["keycode"].map { $0.replacingOccurrences(of: "VK_", with: "").capitalized }
    guard let base else { return "Off" }
    let modifiers = Set((key["modifiers"] ?? "").split(whereSeparator: { ", ".contains($0) }).map(String.init))
    let symbols = [(["control"], "⌃"), (["alt"], "⌥"), (["shift"], "⇧"), (["accel", "meta"], "⌘")]
    return symbols.filter { !modifiers.isDisjoint(with: $0.0) }.map(\.1).joined() + base.uppercased()
}

private let shortcutNames = [
    "addBookmarkAsKb": "Bookmark this tab", "bookmarkAllTabsKb": "Bookmark all tabs", "manBookmarkKb": "Manage bookmarks", "viewBookmarksSidebarKb": "Bookmarks sidebar",
    "openFileKb": "Open a file", "key_undoCloseWindow": "Reopen closed window", "key_privatebrowsing": "New private window", "key_copyTabURL": "Copy the tab's address",
    "toggleSidebarKb": "Show or hide the sidebar", "key_addTabSplitView": "Add tab to split view", "key_gotoHistory": "History sidebar", "key_openDownloads": "Downloads",
    "key_openAddons": "Extensions and themes", "key_savePage": "Save page", "key_newNavigator": "New window", "key_newNavigatorTab": "New tab", "key_restoreLastClosedTabOrWindowOrSession": "Reopen closed tab",
]

/// Firefox's ids aren't meant to be read, so the common ones have names. "key_someOther" -> "Some other".
func shortcutName(_ id: String) -> String {
    if let known = shortcutNames[id] { return known }
    var s = id
    if s.hasPrefix("key_") { s.removeFirst(4) }
    if s.hasSuffix("Kb") || s.hasSuffix("Cmd") { s.removeLast(s.hasSuffix("Kb") ? 2 : 3) }
    var out = ""
    for (i, c) in s.enumerated() {
        let previous = i > 0 ? Array(s)[i - 1] : " "
        if c == "_" || c == "-" { out += " " } else if c.isUppercase && previous.isLowercase { out += " " + c.lowercased() } else { out.append(c) }
    }
    return out.prefix(1).uppercased() + out.dropFirst()
}
