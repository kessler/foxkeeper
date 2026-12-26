import FoxkeeperCore
import SwiftUI

struct SettingRowView: View {
    @Environment(AppModel.self) private var model
    let row: SettingRow
    let isSelected: Bool
    /// On a profile's page, the row is about that profile.
    var profile: ProfileSnapshot?
    let select: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(row.item.isKnown ? row.item.name.text(model.labels) : breakable(row.item.id)).font(row.item.isKnown ? .system(size: 14.5, weight: .medium) : .system(size: 13, design: .monospaced)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if let profile, row.profiles.first(where: { $0.id == profile.id })?.isOwn == true {
                        Text("Everyone else: \(row.text(row.everyone, model.labels))").font(.system(size: 12.5)).foregroundStyle(Theme.dusk)
                    }
                    ForEach(row.profiles) { p in
                        if let name = model.name(p.id), profile == nil || p.changedTo != nil && p.id == profile?.id {
                            let look = model.look(p.id)
                            if let now = p.changedTo {
                                note(look, "Changed to \(row.text(now, model.labels)) inside \(name)", symbol: "exclamationmark.circle.fill")
                            } else if p.isOwn { note(look, "\(row.text(p.value, model.labels)) in \(name)", symbol: nil) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint("Shows the details")
            SettingControl(row: row, profile: profile)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(isSelected ? Theme.ledge : .clear, in: .rect(cornerRadius: 10))
        .help(row.item.prefs.joined(separator: "\n"))
    }

    private func note(_ look: ProfileLook, _ text: String, symbol: String?) -> some View {
        HStack(spacing: 7) {
            Avatar(look: look, size: 18)
            Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(look.text)
            if let symbol { Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(look.text) }
        }
    }
}

struct DetailsPanel: View {
    @Environment(AppModel.self) private var model
    let row: SettingRow
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Text(row.item.name.text(model.labels)).font(row.item.isKnown ? .system(size: 18, weight: .bold) : .system(size: 14, weight: .semibold, design: .monospaced)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    Spacer()
                    Button("Close details", systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dusk).padding(.top, 5)
                }
                if let t = row.item.explanation(model.labels) { Text(t).font(.system(size: 13)).lineSpacing(2.5).foregroundStyle(Theme.ink.opacity(0.8)).padding(.top, 8).fixedSize(horizontal: false, vertical: true) }

                who("Everyone", row.isSetForEveryone ? nil : "Firefox's default", nil, nil).padding(.top, 24)
                ForEach(row.profiles) { p in
                    if let snapshot = model.profiles.first(where: { $0.id == p.id }) { profileRow(p, snapshot).padding(.top, 14) }
                }
                if row.isSetForEveryone {
                    Button("Leave it to Firefox") { model.change { try $0.set(Dictionary(uniqueKeysWithValues: row.item.prefs.map { ($0, PrefValue?.none) }), for: nil) } }
                        .buttonStyle(PillStyle()).padding(.top, 20).help("Foxkeeper stops managing it. Each profile goes back to what it had before.")
                }

                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 22)
                Text("Find it in Firefox").font(.system(size: 14, weight: .semibold))
                if row.item.page != .config { caption("Settings page"); Text(row.item.page.title(model.labels)).font(.system(size: 13)).padding(.top, 1) }
                ForEach(row.item.options.filter { $0.inFirefox != nil }, id: \.name) { o in
                    caption("“\(o.name.text(model.labels))” is called")
                    Text(o.inFirefox!.text(model.labels)).font(.system(size: 13)).padding(.top, 1).fixedSize(horizontal: false, vertical: true)
                }
                caption(row.item.prefs.count == 1 ? "Name in about:config" : "Names in about:config")
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) { ForEach(row.item.prefs, id: \.self) { Text(breakable($0)).fixedSize(horizontal: false, vertical: true) } }.font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    Spacer(minLength: 4)
                    Button("Copy", systemImage: "doc.on.doc") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(row.item.prefs.joined(separator: "\n"), forType: .string) }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.dusk).help("Copy")
                }.padding(.top, 3)
            }
            .padding(.horizontal, 22).padding(.bottom, 22)
        }
        .scrollEdgeEffectHidden(true, for: .all).padding(.top, 34).frame(width: 330).background(Theme.panel).overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
        .accessibilityElement(children: .contain).accessibilityLabel("Details")
    }

    @ViewBuilder private func profileRow(_ p: SettingRow.InProfile, _ s: ProfileSnapshot) -> some View {
        let look = model.look(p.id)
        VStack(alignment: .leading, spacing: 9) {
            who(s.profile.name, state(p, s), look, s, emphasized: p.isOwn || p.changedTo != nil, waiting: p.status == .waitingForRestart)
            if let now = p.changedTo {
                HStack { Button("Keep \(row.text(now, model.labels)) here") { model.change { try $0.keepChange(row.item, in: s, forEveryone: false) } }
                    Button("Use everywhere") { model.change { try $0.keepChange(row.item, in: s, forEveryone: true) } } }.buttonStyle(PillStyle()).padding(.leading, 35)
            } else if p.isOwn { Button("Same as everyone") { model.change { try $0.makeSameAsEveryone(row.item, s) } }.buttonStyle(PillStyle()).padding(.leading, 35) }
        }
    }

    private func who(_ name: String, _ detail: String?, _ look: ProfileLook?, _ s: ProfileSnapshot?, emphasized: Bool = false, waiting: Bool = false) -> some View {
        // Menus and text fields need the full width.
        let wide = row.item.kind != .toggle
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                if let look { Avatar(look: look, size: 25, isWaiting: waiting) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: look == nil ? 14 : 13, weight: look == nil ? .semibold : .regular))
                    if let detail { Text(detail).font(.system(size: 11.5)).foregroundStyle(emphasized ? look?.text ?? Theme.dusk : Theme.dusk).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 8)
                if !wide { SettingControl(row: row, profile: s).opacity(look == nil || emphasized ? 1 : 0.55) }
            }
            if wide { SettingControl(row: row, profile: s, editsText: true).opacity(look == nil || emphasized ? 1 : 0.6).padding(.leading, look == nil ? 0 : 35) }
        }
    }

    private func state(_ p: SettingRow.InProfile, _ s: ProfileSnapshot) -> String {
        if let now = p.changedTo { return "Changed to \(row.text(now, model.labels)) in Firefox. It goes back to \(row.text(p.value, model.labels)) the next time you start this profile." }
        let base = p.isOwn ? "Its own setting" : "Same as everyone"
        switch p.status {
        case .waitingForRestart: return base + (s.isRunning ? ", after a restart" : ", once you open it")
        case .notApplied: return base + ", not applied yet"
        default: return base
        }
    }

    private func caption(_ t: String) -> some View { Text(t).font(.system(size: 11.5)).foregroundStyle(Theme.dusk).padding(.top, 12) }
}

/// Lets long about:config names wrap after a dot instead of in the middle of a word.
private func breakable(_ s: String) -> String { s.replacingOccurrences(of: ".", with: ".\u{200B}") }
