import FoxkeeperCore
import SwiftUI

/// The switch, menu or text of one setting, for everyone or for one profile.
struct SettingControl: View {
    @Environment(AppModel.self) private var model
    let row: SettingRow
    /// nil: everyone.
    var profile: ProfileSnapshot?
    /// In the list, typed values are only shown; the details panel edits them.
    var editsText = false
    /// "Custom…" was picked, but nothing is typed yet.
    @State private var typing = false

    private var value: SettingRow.Value { profile.flatMap { p in row.profiles.first { $0.id == p.id }?.value } ?? row.everyone }
    private var label: String { "\(row.item.name.text(model.labels)), \(profile?.profile.name ?? "everyone")" }

    var body: some View {
        switch (row.item.kind, value) {
        case (.toggle, .option(let i)):
            Toggle(label, isOn: Binding(get: { i == 1 }, set: { choose($0 ? 1 : 0) })).toggleStyle(SwitchStyle()).labelsHidden()
        case (.value, _):
            if editsText { TypedValue(row: row, value: current, label: label) { v in model.change { try $0.set([row.item.id: v], for: profile) } } } else {
                Text(row.text(value, model.labels).isEmpty ? "Not set" : row.text(value, model.labels)).font(.system(size: 13)).foregroundStyle(Theme.dusk).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170, alignment: .trailing)
            }
        default:
            let takesText = editsText && row.item.typed != nil
            VStack(alignment: .leading, spacing: 7) {
                Picker(label, selection: Binding(get: { if !typing, case .option(let i) = value { return i }; return -1 }, set: { typing = $0 < 0; if $0 >= 0 { choose($0) } })) {
                    ForEach(row.item.options.indices, id: \.self) { Text(row.item.options[$0].name.text(model.labels)).tag($0) }
                    if takesText { Text(row.item.typed!.text(model.labels)).tag(-1) } else if case .other = value { Text(isCustom ? "Custom" : row.text(value, model.labels)).tag(-1) }
                }
                .labelsHidden().pickerStyle(.menu).modifier(MenuWidth(isLong: row.item.options.contains { $0.name.text(model.labels).count > 28 }))
                if takesText, typing || current != nil { TypedValue(row: row, value: current, label: label) { v in typing = false; model.change { try $0.set([row.item.id: v], for: profile) } } }
            }
        }
    }
    /// Firefox's own word for tracking protection that matches no level.
    private var isCustom: Bool { row.item.id == "browser.contentblocking.category" }

    private var current: PrefValue? { if case .other(let v) = value { return v }; return nil }
    private func choose(_ i: Int) { model.change { try $0.set(row.item.options[i].toSet, for: profile) } }
}

/// As wide as its longest option, but never so wide that it squeezes the setting's name or leaves the details panel.
private struct MenuWidth: ViewModifier {
    let isLong: Bool
    func body(content: Content) -> some View { if isLong { content.frame(width: 245) } else { content.fixedSize() } }
}

struct TypedValue: View {
    let row: SettingRow
    let value: PrefValue?
    let label: String
    let save: (PrefValue) -> Void
    @State private var text = ""

    private var typed: PrefValue? { if case .int? = value { return Int32(text).map(PrefValue.int) }; return .string(text) }
    private var original: String { switch value { case .string(let s)?: return s; case .int(let i)?: return String(i); default: return "" } }

    var body: some View {
        HStack(spacing: 6) {
            TextField(label, text: $text, axis: .vertical).labelsHidden().lineLimit(1...4).textFieldStyle(.plain).font(.system(size: 13)).padding(7).background(Theme.ledge.opacity(0.7), in: .rect(cornerRadius: 7)).onSubmit(commit)
            if text != original { Button("Save", action: commit).buttonStyle(PillStyle()).disabled(typed == nil) }
        }
        .onChange(of: original, initial: true) { text = original }
    }
    private func commit() { if let typed, text != original { save(typed) } }
}
