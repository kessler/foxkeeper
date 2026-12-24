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
            Picker(label, selection: Binding(get: { if case .option(let i) = value { return i }; return -1 }, set: { if $0 >= 0 { choose($0) } })) {
                ForEach(row.item.options.indices, id: \.self) { Text(row.item.options[$0].name.text(model.labels)).tag($0) }
                if case .other = value { Text(row.item.options.count == 2 && row.item.prefs.count > 1 ? "Custom" : row.text(value, model.labels)).tag(-1) }
            }
            .labelsHidden().pickerStyle(.menu).fixedSize()
        }
    }

    private var current: PrefValue? { if case .other(let v) = value { return v }; return nil }
    private func choose(_ i: Int) { model.change { try $0.set(row.item.options[i].values, for: profile) } }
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
