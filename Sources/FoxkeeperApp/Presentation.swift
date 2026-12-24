import AppKit
import FoxkeeperCore
import SwiftUI

extension PrefStatus {
    var title: String {
        switch self {
        case .inSync: return "In sync"
        case .notApplied: return "Not applied yet"
        case .waitingForRestart: return "Waiting for restart"
        case .changedInFirefox: return "Changed in Firefox"
        case .unknown: return "Can't tell"
        case .telemetryOn: return "Telemetry is on"
        }
    }

    func explanation(isReset: Bool) -> String {
        switch self {
        case .inSync: return "Firefox has this value."
        case .notApplied: return "Your settings files changed since the last apply."
        case .waitingForRestart: return isReset ? "Takes effect when this profile closes." : "Written to the profile. Takes effect the next time it starts."
        case .changedInFirefox(let v):
            let now = v.map { "now \($0.display)" } ?? "back to Firefox's default"
            return isReset ? "Changed in Firefox: \(now)." : "Changed in Firefox: \(now). It resets at the next start unless you keep it."
        case .unknown: return "Firefox hasn't stored a value, and its default isn't published. It's most likely the default."
        case .telemetryOn: return "Firefox shares this switch between profiles and has it on. Turn it off in one profile: Settings › Privacy & Security."
        }
    }

    var color: Color {
        switch self {
        case .inSync: return .green
        case .notApplied: return .blue
        case .waitingForRestart: return .yellow
        case .changedInFirefox: return .orange
        case .unknown: return .gray
        case .telemetryOn: return .red
        }
    }

    /// Shape as well as colour, so the difference doesn't depend on colour alone.
    var symbol: String {
        switch self {
        case .inSync: return "checkmark.circle.fill"
        case .notApplied: return "arrow.up.circle.fill"
        case .waitingForRestart: return "clock.fill"
        case .changedInFirefox: return "exclamationmark.circle.fill"
        case .unknown: return "questionmark.circle"
        case .telemetryOn: return "exclamationmark.triangle.fill"
        }
    }

    /// Only these get a symbol in the table. When all is well, or a value just waits for its profile to start, it stays quiet.
    var needsAttention: Bool {
        switch self {
        case .notApplied, .changedInFirefox, .telemetryOn: return true
        case .inSync, .waitingForRestart, .unknown: return false
        }
    }
}

extension ProfileSnapshot {
    var color: Color {
        guard let c = profile.colorARGB else { return .gray }
        return Color(red: Double(c >> 16 & 0xff) / 255, green: Double(c >> 8 & 0xff) / 255, blue: Double(c & 0xff) / 255)
    }

    private var waitingCount: Int { count { $0 == .waitingForRestart } }

    /// "restart to use 60 settings". A closed profile only has to be opened.
    private var waitingText: String? {
        guard waitingCount > 0 else { return nil }
        return "\(isRunning ? "restart" : "open") to use \(waitingCount) setting\(waitingCount == 1 ? "" : "s")"
    }

    /// Said once above the column instead of on every row.
    var columnTitle: String { profile.name + (waitingCount == 0 ? "" : isRunning ? "  ↻ restart to use" : "  ↻ open to use") }

    /// "3 to apply, 1 changed in Firefox"
    var summary: String {
        var parts: [String] = []
        func add(_ n: Int, _ text: String) { if n > 0 { parts.append("\(n) \(text)") } }
        add(count { $0 == .notApplied }, "to apply")
        if let waitingText { parts.append(waitingText) }
        add(count { if case .changedInFirefox = $0 { return true }; return false }, "changed in Firefox")
        switch shortcuts {
        case .notApplied: parts.append("shortcuts to apply")
        case .waiting: parts.append("shortcuts waiting for close")
        case .different: parts.append("has its own shortcuts")
        case .inSync, .notManaged: break
        }
        if cleanupCount > 0 { parts.append("\(cleanupCount) to put back when it closes") }
        guard let first = parts.first else { return "Up to date" }
        parts[0] = first.prefix(1).uppercased() + first.dropFirst()
        return parts.joined(separator: ", ")
    }

    func isReset(_ name: String) -> Bool { settings.resets.contains(name) }
}

struct ProfileDot: View {
    let profile: ProfileSnapshot
    var body: some View {
        Circle().fill(profile.color).stroke(.secondary.opacity(0.6), lineWidth: 1).frame(width: 10, height: 10).accessibilityHidden(true)
    }
}

/// Menus only show images, not drawn shapes.
@MainActor func dotImage(_ p: ProfileSnapshot) -> Image {
    let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
        let path = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
        NSColor(p.color).setFill()
        path.fill()
        NSColor.secondaryLabelColor.setStroke()
        path.stroke()
        return true
    }
    return Image(nsImage: image)
}

/// One custom shortcut in readable form, e.g. "⇧⌘N".
func shortcutText(_ key: [String: String]) -> String {
    let base = key["key"].flatMap { $0.isEmpty ? nil : $0 } ?? key["keycode"].map { $0.replacingOccurrences(of: "VK_", with: "").capitalized }
    guard let base else { return "Off" }
    let modifiers = Set((key["modifiers"] ?? "").split(whereSeparator: { ", ".contains($0) }).map(String.init))
    let symbols = [(["control"], "⌃"), (["alt"], "⌥"), (["shift"], "⇧"), (["accel", "meta"], "⌘")]
    return symbols.filter { !modifiers.isDisjoint(with: $0.0) }.map(\.1).joined() + base.uppercased()
}

/// "key_addTabSplitView" -> "Add tab split view". Firefox has no published names for these.
func shortcutName(_ id: String) -> String {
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
