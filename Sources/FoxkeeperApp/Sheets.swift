import FoxkeeperCore
import SwiftUI

struct AddSettingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let snapshot: Snapshot
    @State private var name = ""
    @State private var draft = ValueEditor.Draft()
    /// nil: master.
    @State private var target: String?

    private func known(_ name: String) -> PrefValue? { model.defaults.values[name] ?? RecordedDefaults.values[name] }
    private var cleanName: String { name.trimmingCharacters(in: .whitespaces) }
    private var problem: String? {
        if KnownPrefs.telemetryOff[cleanName] != nil { return "This is telemetry, which is always off." }
        if KnownPrefs.isInternal(cleanName) { return "This is Firefox's own bookkeeping and can't be managed." }
        if snapshot.profiles.contains(where: { $0.shared[cleanName] != nil }) { return "Firefox keeps this one the same in all profiles itself." }
        return nil
    }
    private var suggestions: [String] {
        guard cleanName.count >= 3, known(cleanName) == nil else { return [] }
        return Set(model.defaults.values.keys).union(RecordedDefaults.values.keys).filter { $0.localizedCaseInsensitiveContains(cleanName) }.sorted().prefix(6).map(\.self)
    }

    var body: some View {
        Form {
            Section("Add a setting") {
                TextField("Name", text: $name, prompt: Text("browser.tabs.warnOnClose")).font(.body.monospaced())
                ForEach(suggestions, id: \.self) { s in Button(s) { name = s }.buttonStyle(.link).font(.callout.monospaced()) }
                if let d = known(cleanName) { LabeledContent("Firefox's default", value: d.display) }
                if let problem { Text(problem).foregroundStyle(.red) }
                ValueEditor(draft: $draft, fixedKind: known(cleanName) != nil)
                Picker("For", selection: $target) {
                    Text("Every profile (master)").tag(String?.none)
                    ForEach(snapshot.profiles) { Text("Only \($0.profile.name)").tag(Optional($0.id)) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: cleanName) { if let d = known(cleanName) { draft = .init(d) } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    guard let v = draft.value else { return }
                    if let p = snapshot.profiles.first(where: { $0.id == target }) { model.setOverride(cleanName, .value(v), p) } else { model.setMaster(cleanName, v) }
                    dismiss()
                }
                .disabled(cleanName.isEmpty || cleanName.contains(" ") || problem != nil || draft.value == nil)
            }
        }
    }
}

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let snapshot: Snapshot
    @State var source: String?
    @State private var candidates: [Importer.Candidate] = []
    @State private var showState = false
    @State private var withShortcuts = true
    @State private var withStyling = true

    private var profile: ProfileSnapshot? { snapshot.profiles.first { $0.id == source } }

    private func target(of name: String) -> Binding<Importer.Target> {
        Binding(get: { candidates.first { $0.name == name }?.target ?? .skip },
                set: { new in if let i = candidates.firstIndex(where: { $0.name == name }) { candidates[i].target = new } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import from a tuned profile").font(.title3.bold())
            Picker("Profile", selection: $source) {
                Text("Choose…").tag(String?.none)
                ForEach(snapshot.profiles) { Text($0.profile.name).tag(Optional($0.id)) }
            }
            .frame(width: 320)
            if let profile {
                let shown = candidates.filter { showState || !$0.looksLikeState }
                Text("This only fills in your settings files. Nothing changes in Firefox until you apply.").foregroundStyle(.secondary)
                Table(shown) {
                    TableColumn("Setting") { c in
                        let item = Catalog.item(for: c.name, type: c.value)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name.text(model.labels)).lineLimit(1)
                            if item.isKnown { Text(c.name).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                        }.help(c.name)
                    }.width(min: 220, ideal: 360)
                    TableColumn("Value") { Text($0.value.display).lineLimit(1).help($0.value.display) }.width(min: 80, ideal: 140)
                    TableColumn("Goes to") { c in
                        Picker("Goes to", selection: target(of: c.name)) {
                            Text("Every profile").tag(Importer.Target.master)
                            Text("Only \(profile.profile.name)").tag(Importer.Target.thisProfile)
                            Text("Skip").tag(Importer.Target.skip)
                        }
                        .labelsHidden()
                    }
                    .width(min: 150, ideal: 190)
                }
                Toggle("Also show settings that Firefox seems to write for itself", isOn: $showState)
                if let keys = profile.ownShortcuts, !keys.keys.isEmpty {
                    Toggle("Use its \(keys.keys.count) custom keyboard shortcuts in every profile", isOn: $withShortcuts)
                }
                if !profile.stylingFiles.isEmpty { Toggle("Use its custom styling (its chrome folder) in every profile", isOn: $withStyling) }
            } else { Spacer() }
            HStack {
                if profile != nil {
                    Text("\(candidates.count { $0.target == .master }) for every profile, \(candidates.count { $0.target == .thisProfile }) for this one").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Import") {
                    guard let profile else { return }
                    model.perform {
                        try $0.importSettings(candidates, from: profile)
                        if withShortcuts { try $0.importShortcuts(from: profile.profile) }
                        if withStyling { try $0.importStyling(from: profile.profile) }
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(profile == nil)
            }
        }
        .padding(20)
        .frame(width: 800, height: 560)
        .onChange(of: source, initial: true) { candidates = profile.map { Importer.candidates($0, master: snapshot.master) } ?? [] }
    }
}

struct ShortcutsPage: View {
    @Environment(AppModel.self) private var model
    let snapshot: Snapshot
    @State private var replacing: ProfileSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
                if let master = snapshot.masterShortcuts {
                    Text("These shortcuts are the same in every profile. To change one, change it in Firefox, then come back here and share that profile's shortcuts.").foregroundStyle(Theme.dusk)
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                        ForEach(master.keys.keys.sorted { shortcutName($0) < shortcutName($1) }, id: \.self) { id in
                            GridRow {
                                Text(shortcutName(id)).help(id)
                                Text(shortcutText(master.keys[id] ?? [:])).font(.system(size: 13.5))
                            }
                        }
                    }
                } else {
                    Text("Every profile has its own shortcuts. Pick one whose shortcuts everyone should use.").foregroundStyle(Theme.dusk)
                }
                Divider()
                ForEach(snapshot.profiles) { p in
                    HStack {
                        Avatar(look: model.look(p.id), size: 22)
                        Text(p.profile.name).frame(width: 160, alignment: .leading)
                        Text(text(p.shortcuts)).foregroundStyle(Theme.dusk)
                        Spacer()
                        if p.shortcuts == .notApplied { Button("Apply") { model.perform { try $0.applyShortcuts(p) } } }
                        if p.shortcuts == .different || p.shortcuts == .notManaged {
                            if let own = p.ownShortcuts, !own.keys.isEmpty { Button("Share with Everyone") { model.perform { try $0.importShortcuts(from: p.profile) } } }
                        }
                        if p.shortcuts == .different { Button("Use Everyone's Instead…") { replacing = p } }
                    }
                }
        }
        .font(.system(size: 13.5)).buttonStyle(PillStyle())
        .confirmationDialog("Replace the shortcuts in \(replacing?.profile.name ?? "")?", isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }), presenting: replacing) { p in
            Button("Replace") { model.perform { try $0.applyShortcuts(p, replacingOwn: true) } }
        } message: { _ in Text("Its own shortcuts are backed up first.") }
    }

    private func text(_ s: Shortcuts.Status) -> String {
        switch s {
        case .notManaged: return "Not shared"
        case .inSync: return "Same as everyone"
        case .notApplied: return "Not applied yet"
        case .waiting: return "Applied when this profile closes"
        case .different: return "Has its own shortcuts"
        }
    }
}
