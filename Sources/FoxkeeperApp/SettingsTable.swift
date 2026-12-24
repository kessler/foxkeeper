import FoxkeeperCore
import SwiftUI

/// The cell whose editor is open. Kept by the table, not the cell: refreshing the table can replace cells,
/// and a replaced cell would forget that its editor was just opened.
struct EditedCell: Equatable {
    var setting: String
    /// nil: master.
    var profile: String?
}

extension Binding where Value == EditedCell? {
    func isOpen(_ cell: EditedCell) -> Binding<Bool> {
        Binding<Bool>(get: { wrappedValue == cell }, set: { open in
            if open { wrappedValue = cell } else if wrappedValue == cell { wrappedValue = nil }
        })
    }
}

struct SettingsTable: View {
    let snapshot: Snapshot
    let search: String
    let show: SettingsView.Show
    @State private var edited: EditedCell?

    struct Row: Identifiable, Hashable { var id: String }

    private func rows(telemetry: Bool) -> [Row] {
        let all = Set(snapshot.master.entries.keys).union(snapshot.profiles.flatMap(\.names))
        return all.filter { name in
            guard (KnownPrefs.telemetryOff[name] != nil) == telemetry else { return false }
            guard search.isEmpty || name.localizedCaseInsensitiveContains(search) else { return false }
            switch show {
            case .all: return true
            case .attention: return snapshot.profiles.contains { $0.status(name).needsAttention && $0.names.contains(name) }
            case .differences: return Set(snapshot.profiles.map { $0.settings.values[name] }).count > 1
            }
        }.sorted().map(Row.init)
    }

    var body: some View {
        let own = rows(telemetry: false), telemetry = rows(telemetry: true)
        if own.isEmpty && telemetry.isEmpty {
            ContentUnavailableView(search.isEmpty ? "Nothing here" : "No setting matches “\(search)”", systemImage: "slider.horizontal.3")
                .frame(maxHeight: .infinity)
        } else {
            Table(of: Row.self) {
                TableColumn("Setting") { Text($0.id).font(.body.monospaced()).lineLimit(1).truncationMode(.middle).help($0.id).textSelection(.enabled) }
                    .width(min: 200, ideal: 340)
                TableColumn("Master") { MasterCell(name: $0.id, master: snapshot.master, edited: $edited) }.width(min: 90, ideal: 130)
                TableColumnForEach(snapshot.profiles) { p in
                    TableColumn(p.columnTitle) { ProfileCell(name: $0.id, p: p, master: snapshot.master, edited: $edited) }.width(min: 110, ideal: 190)
                }
            } rows: {
                Section(own.isEmpty ? "Your settings: none yet. Import them from a tuned profile, or add one." : "Your settings") { ForEach(own) { TableRow($0) } }
                if !telemetry.isEmpty { Section("Telemetry, always off") { ForEach(telemetry) { TableRow($0) } } }
            }
        }
    }
}

struct MasterCell: View {
    let name: String
    let master: SettingsFile
    @Binding var edited: EditedCell?

    var body: some View {
        if let off = KnownPrefs.telemetryOff[name] {
            Label(off.display, systemImage: "lock.fill").foregroundStyle(.secondary).help("Telemetry is always off")
        } else {
            let value: PrefValue? = if case .value(let v)? = master.entries[name] { v } else { nil }
            let editing = $edited.isOpen(EditedCell(setting: name))
            Button { editing.wrappedValue = true } label: {
                Text(value?.display ?? "—").foregroundStyle(value == nil ? .tertiary : .primary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Master value of \(name): \(value?.display ?? "not set")")
            .popover(isPresented: editing) { MasterEditor(name: name, value: value) { editing.wrappedValue = false } }
        }
    }
}

struct ProfileCell: View {
    let name: String
    let p: ProfileSnapshot
    let master: SettingsFile
    @Binding var edited: EditedCell?

    var body: some View {
        let status = p.status(name)
        let own = p.override.entries[name] != nil && KnownPrefs.telemetryOff[name] == nil
        let editing = $edited.isOpen(EditedCell(setting: name, profile: p.id))
        Button { editing.wrappedValue = true } label: {
            HStack(spacing: 5) {
                if p.names.contains(name), status.needsAttention { Image(systemName: status.symbol).foregroundStyle(status.color) }
                Text(text(status)).lineLimit(1).fontWeight(own ? .semibold : .regular).foregroundStyle(own ? .primary : .secondary)
                    .opacity(status == .waitingForRestart ? 0.65 : 1)
                if own {
                    Text("own").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.vertical, 1)
                        .overlay(Capsule().stroke(.secondary.opacity(0.5), lineWidth: 0.5))
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
            .help(p.names.contains(name) ? status.title + (own ? " · this profile's own value" : "") : "")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name) in \(p.profile.name): \(text(status)), \(status.title)")
        .popover(isPresented: editing) { ProfileCellEditor(name: name, p: p, master: master) { editing.wrappedValue = false } }
    }

    private func text(_ status: PrefStatus) -> String {
        if case .telemetryOn = status { return p.shared[name]?.display ?? "on" }
        let wanted = p.isReset(name) ? "default" : p.settings.values[name]?.display ?? "—"
        if case .changedInFirefox(let now) = status { return "\(now?.display ?? "default") (want \(wanted))" }
        return wanted
    }
}

/// Edits a value of a known type, or picks the type for a new one.
struct ValueEditor: View {
    enum Kind: String, CaseIterable, Identifiable {
        case bool = "true/false", int = "number", string = "text"
        var id: Self { self }
        init(_ v: PrefValue) {
            switch v { case .bool: self = .bool; case .int: self = .int; case .string: self = .string }
        }
    }
    struct Draft: Equatable {
        var kind = Kind.bool
        var bool = true
        var text = ""
        init() {}
        init(_ v: PrefValue?) {
            guard let v else { return }
            kind = Kind(v)
            switch v { case .bool(let b): bool = b; case .int(let i): text = String(i); case .string(let s): text = s }
        }
        /// nil while a number isn't valid yet.
        var value: PrefValue? {
            switch kind {
            case .bool: return .bool(bool)
            case .int: return Int32(text.trimmingCharacters(in: .whitespaces)).map(PrefValue.int)
            case .string: return .string(text)
            }
        }
    }

    @Binding var draft: Draft
    var fixedKind = false

    var body: some View {
        if !fixedKind { Picker("Type", selection: $draft.kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } } }
        switch draft.kind {
        case .bool: Picker("Value", selection: $draft.bool) { Text("true").tag(true); Text("false").tag(false) }.pickerStyle(.segmented)
        case .int, .string: TextField("Value", text: $draft.text)
        }
        if draft.value == nil { Text("Enter a whole number.").font(.caption).foregroundStyle(.red) }
    }
}

struct MasterEditor: View {
    @Environment(AppModel.self) private var model
    let name: String
    let value: PrefValue?
    let close: () -> Void
    @State private var draft = ValueEditor.Draft()

    var body: some View {
        let type = value ?? model.defaults.values[name]
        Form {
            Text(name).font(.headline).textSelection(.enabled)
            Text("Used in every profile that doesn't have its own value.").font(.callout).foregroundStyle(.secondary)
            ValueEditor(draft: $draft, fixedKind: model.defaults.values[name] != nil)
            HStack {
                if value != nil { Button("Delete", role: .destructive) { model.removeFromMaster(name); close() } }
                Spacer()
                Button("Cancel", role: .cancel, action: close)
                Button("Save") { if let v = draft.value { model.setMaster(name, v); close() } }
                    .keyboardShortcut(.defaultAction).disabled(draft.value == nil || draft.value == value)
            }
        }
        .padding().frame(width: 360)
        .onAppear { draft = .init(type) }
    }
}

struct ProfileCellEditor: View {
    enum Mode: Hashable { case master, own, firefoxDefault }

    @Environment(AppModel.self) private var model
    let name: String
    let p: ProfileSnapshot
    let master: SettingsFile
    let close: () -> Void
    @State private var mode = Mode.master
    @State private var draft = ValueEditor.Draft()

    private var masterValue: PrefValue? { if case .value(let v)? = master.entries[name] { return v }; return nil }
    private var ownEntry: SettingsFile.Entry? { p.override.entries[name] }

    var body: some View {
        let status = p.status(name)
        let locked = KnownPrefs.telemetryOff[name] != nil
        Form {
            Text(name).font(.headline).textSelection(.enabled)
            if p.names.contains(name) {
                Label { Text(status.explanation(isReset: p.isReset(name))).fixedSize(horizontal: false, vertical: true) } icon: {
                    Image(systemName: status.symbol).foregroundStyle(status.color)
                }
                .font(.callout)
            }
            if locked {
                if status != .telemetryOn { Text("Telemetry is always off. It can't be changed here.").font(.callout).foregroundStyle(.secondary) }
            } else {
                if case .changedInFirefox(let now?) = status {
                    HStack {
                        Button("Keep in \(p.profile.name)") { model.setOverride(name, .value(now), p); close() }
                        Button("Move to Master") { model.moveToMaster(name, now, p); close() }
                    }
                    Divider()
                }
                Picker("In \(p.profile.name)", selection: $mode) {
                    Text(masterValue.map { "Same as master (\($0.display))" } ?? "Same as master (not set)").tag(Mode.master)
                    Text("Its own value").tag(Mode.own)
                    Text("Firefox's default").tag(Mode.firefoxDefault)
                }
                .pickerStyle(.radioGroup)
                if mode == .own { ValueEditor(draft: $draft, fixedKind: model.defaults.values[name] != nil || masterValue != nil) }
                HStack {
                    if case .value(let v)? = ownEntry {
                        Button("Move to Master") { model.moveToMaster(name, v, p); close() }.help("Use this value in every profile")
                    }
                    Spacer()
                    Button("Cancel", role: .cancel, action: close)
                    Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(mode == .own && draft.value == nil)
                }
            }
        }
        .padding().frame(width: 400)
        .onAppear {
            switch ownEntry {
            case nil: mode = .master; draft = .init(masterValue ?? model.defaults.values[name])
            case .value(let v)?: mode = .own; draft = .init(v)
            case .firefoxDefault?: mode = .firefoxDefault; draft = .init(masterValue ?? model.defaults.values[name])
            }
        }
    }

    private func save() {
        switch mode {
        case .master: model.removeOverride(name, p)
        case .own: if let v = draft.value { model.setOverride(name, .value(v), p) }
        case .firefoxDefault: model.setOverride(name, .firefoxDefault, p)
        }
        close()
    }
}
