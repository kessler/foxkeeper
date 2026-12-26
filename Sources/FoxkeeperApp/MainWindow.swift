import FoxkeeperCore
import SwiftUI

struct MainWindow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            case .loading: ProgressView("Reading Firefox's profiles…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .needsAccess(let canRead): AccessView(canRead: canRead)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Something is in the way", systemImage: "exclamationmark.triangle")
                } description: { Text(message).textSelection(.enabled) } actions: { Button("Try Again") { model.checkAccess() } }
            case .ready:
                if let s = model.snapshot { HomeView(snapshot: s) }
            }
        }
        .frame(minWidth: 860, minHeight: 520).background(Theme.den).foregroundStyle(Theme.ink)
        .alert(restartTitle, isPresented: Binding(get: { model.askToRestart != nil }, set: { if !$0 { model.askToRestart = nil } }), presenting: model.askToRestart) { p in
            Button(p.reopensTabs ? "Restart" : "Restart and Lose Tabs", role: p.reopensTabs ? nil : .destructive) { model.restart(p) }
            Button("Cancel", role: .cancel) {}
        } message: { p in
            Text(p.reopensTabs
                ? "Firefox closes this profile and opens it again with the same tabs. Private windows and half-filled forms don't come back."
                : "This profile isn't set to reopen its tabs, so all its open windows and tabs will be gone. So will private windows and half-filled forms. Save what you need first.")
        }
        .alert("That didn't work", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {} message: { Text(model.alert ?? "") }
    }
}

extension MainWindow {
    private var restartTitle: String {
        guard let p = model.askToRestart else { return "" }
        return p.reopensTabs ? "Restart \(p.profile.name)?" : "\(p.profile.name)'s tabs won't come back"
    }
}

struct AccessView: View {
    @Environment(AppModel.self) private var model
    let canRead: Bool

    var body: some View {
        ContentUnavailableView {
            Label("Foxkeeper needs access to Firefox's folder", systemImage: "folder.badge.questionmark")
        } description: {
            Text("""
            macOS protects this folder because it also holds your cookies and logins. Foxkeeper only reads and writes settings, \
            shortcuts and custom styling there. You need to allow it once.
            """)
            if canRead { Text("It can read the folder, but not write to it.") }
        } actions: {
            Button("Grant Access…") { model.grantAccess() }.buttonStyle(.borderedProminent)
            Button("Check Again") { model.checkAccess() }
        }
    }
}

enum Place: Hashable { case all, different, changed, page(Catalog.Page), shortcuts, styling, telemetry, profile(String) }

struct HomeView: View {
    /// Trying the app on made-up data must not change how the real one looks.
    static let detailsKey = ProcessInfo.processInfo.environment["FOXKEEPER_HOME"] == nil ? "detailsOpen" : "demoDetailsOpen"

    @Environment(AppModel.self) private var model
    let snapshot: Snapshot
    @State var place = Place.all
    @State var selected: String?
    @State var search = ""
    @State private var adding = false
    @State private var importing = false
    @AppStorage(HomeView.detailsKey) private var detailsOpen = false

    var body: some View {
        let all = snapshot.rows()
        let managed = all.filter(\.isManaged)
        let query = Search(search)
        let more = isSearching ? snapshot.aboutConfigRows(query) : (rows: [], total: 0)
        let sections = self.sections(all, managed, query) + (more.rows.isEmpty ? [] : [Section(id: "about:config", title: "Only in about:config", rows: more.rows)])
        let leftOut = isSearching ? Catalog.leftOut.filter { $0.matches(query, model.labels) } : []
        let shown = sections.flatMap(\.rows)
        let showsSettings = isSearching || ![.shortcuts, .styling, .telemetry].contains(place)
        let current = (all + more.rows).first { $0.id == selected } ?? shown.first
        HStack(spacing: 0) {
            Sidebar(snapshot: snapshot, managed: managed, place: $place).onChange(of: place) { search = "" }
            VStack(alignment: .leading, spacing: 0) {
                header(showsSettings: showsSettings)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Notices(snapshot: snapshot).padding(.horizontal, 14)
                        if !isSearching, case .profile(let id) = place, let p = snapshot.profiles.first(where: { $0.id == id }) { ProfileHeader(p: p).padding(.horizontal, 14).padding(.bottom, 6) }
                        if !showsSettings {
                            if place == .shortcuts { ShortcutsPage(snapshot: snapshot).padding(14) } else if place == .styling { StylingPage(snapshot: snapshot).padding(14) } else { TelemetryPage(snapshot: snapshot).padding(14) }
                        } else if shown.isEmpty && leftOut.isEmpty { empty(hasSettings: !managed.isEmpty) } else {
                            ForEach(sections) { s in
                                if let t = s.title { Text(t).font(.system(size: 17, weight: .bold)).padding(.leading, 14).padding(.top, 18).padding(.bottom, 4).accessibilityAddTraits(.isHeader) }
                                ForEach(s.rows) { r in SettingRowView(row: r, isSelected: detailsOpen && current?.id == r.id, profile: scope) { selected = r.id; detailsOpen = true } }
                            }
                            if more.total > more.rows.count { Text("\(more.total - more.rows.count) more match. Type more of the name to narrow it down.").font(.system(size: 12.5)).foregroundStyle(Theme.dusk).padding(14) }
                            if !leftOut.isEmpty { LeftOutList(items: leftOut).padding(14) }
                        }
                    }
                    .padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollEdgeEffectHidden(true, for: .all)
            }
            .frame(maxWidth: 780).padding(.horizontal, 14).frame(maxWidth: .infinity)
            if detailsOpen, showsSettings, let current { DetailsPanel(row: current) { detailsOpen = false } }
        }
        .ignoresSafeArea()
        .sheet(isPresented: $adding) { AddSettingSheet(snapshot: snapshot) }
        .sheet(isPresented: $importing) { ImportSheet(snapshot: snapshot) }
    }

    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }
    private var scope: ProfileSnapshot? { if !isSearching, case .profile(let id) = place { return snapshot.profiles.first { $0.id == id } }; return nil }

    struct Section: Identifiable { var id: String; var title: String?; var rows: [SettingRow] }

    private func sections(_ all: [SettingRow], _ managed: [SettingRow], _ query: Search) -> [Section] {
        func byPage(_ rows: [SettingRow]) -> [Section] {
            Catalog.Page.allCases.compactMap { p in let r = rows.filter { $0.item.page == p }; return r.isEmpty ? nil : Section(id: p.rawValue, title: p.title(model.labels), rows: r) }
        }
        if isSearching {
            let unused = all.filter { !$0.isManaged && $0.matches(query, model.labels) }
            return byPage(managed.filter { $0.matches(query, model.labels) }) + (unused.isEmpty ? [] : [Section(id: "unused", title: "Left to Firefox so far", rows: unused)])
        }
        switch place {
        case .all: return byPage(managed)
        case .different: return byPage(managed.filter(\.isDifferentSomewhere))
        case .changed: return byPage(managed.filter(\.isChangedInFirefox))
        case .page(let p): return [Section(id: p.rawValue, title: nil, rows: managed.filter { $0.item.page == p })]
        case .profile(let id): return byPage(managed.filter { r in r.profiles.contains { $0.id == id && ($0.isOwn || $0.changedTo != nil) } })
        case .shortcuts, .styling, .telemetry: return []
        }
    }

    private var title: String {
        if isSearching { return "Results" }
        switch place {
        case .all: return "All settings"
        case .different: return "Different somewhere"
        case .changed: return "Changed inside Firefox"
        case .page(let p): return p.title(model.labels)
        case .shortcuts: return "Keyboard shortcuts"
        case .styling: return "Custom styling"
        case .telemetry: return "Telemetry"
        case .profile(let id): return model.name(id) ?? "Profile"
        }
    }

    private func header(showsSettings: Bool) -> some View {
        HStack(spacing: 14) {
            Text(title).font(.system(size: 24, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.dusk)
                TextField("Find a setting", text: $search).textFieldStyle(.plain).font(.system(size: 13)).frame(width: 130)
                if !search.isEmpty { Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.dusk) }
            }
            .padding(.horizontal, 9).padding(.vertical, 6).background(Theme.ledge.opacity(0.6), in: .rect(cornerRadius: 8))
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Add a Setting by Its about:config Name…") { adding = true }
                Button("Import from a Profile…") { importing = true }
                Divider()
                Button("Open the Settings File for Everyone") { model.openInEditor(model.paths.master) }
            }
            .menuStyle(.button).buttonStyle(.plain).labelStyle(.iconOnly).menuIndicator(.hidden).fixedSize()
            Button(detailsOpen ? "Hide details" : "Show details", systemImage: "sidebar.right") { detailsOpen.toggle() }.labelStyle(.iconOnly).buttonStyle(.plain)
                .foregroundStyle(detailsOpen ? Theme.ink : Theme.dusk).help(detailsOpen ? "Hide details" : "Show details").keyboardShortcut("i", modifiers: [.command, .option]).disabled(!showsSettings)
        }
        .font(.system(size: 15)).padding(.horizontal, 14).padding(.top, 30).padding(.bottom, 10)
    }

    private func empty(hasSettings: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if isSearching { Text("Neither Firefox's settings nor about:config has “\(search)”.").foregroundStyle(Theme.dusk) }
            else if !hasSettings {
                Text("Start with a profile you already like. Foxkeeper copies its settings, and you choose which ones every profile should share.").foregroundStyle(Theme.dusk).fixedSize(horizontal: false, vertical: true)
                Button("Import from a Profile…") { importing = true }.buttonStyle(PillStyle(prominent: true))
            } else if case .profile(let id) = place { Text("\(model.name(id) ?? "This profile") does everything the same as everyone.").foregroundStyle(Theme.dusk) }
            else if place == .different { Text("Your profiles agree on everything.").foregroundStyle(Theme.dusk) }
            else { Text("Nothing here right now.").foregroundStyle(Theme.dusk) }
        }
        .font(.system(size: 14)).padding(14)
    }
}

/// Things on Firefox's settings pages that can't be shared, so that a search for them doesn't come up empty.
struct LeftOutList: View {
    @Environment(AppModel.self) private var model
    let items: [Catalog.LeftOut]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Not in Foxkeeper").font(.system(size: 17, weight: .bold)).padding(.top, 4).accessibilityAddTraits(.isHeader)
            ForEach(items) { i in
                VStack(alignment: .leading, spacing: 3) {
                    Text(i.name.text(model.labels)).font(.system(size: 14.5, weight: .medium))
                    Text(i.reason).font(.system(size: 12.5)).foregroundStyle(Theme.dusk).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var model
    let snapshot: Snapshot
    let managed: [SettingRow]
    @Binding var place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(snapshot.profiles) { p in
                entry(.profile(p.id)) {
                    HStack(spacing: 10) {
                        Avatar(look: model.look(p.id), size: 27, isWaiting: p.isWaiting)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.profile.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(model.summary(p)).font(.system(size: 11.5)).foregroundStyle(Theme.dusk).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            Spacer().frame(height: 16)
            row(.all, "All settings", "tray.full", managed.count)
            row(.different, "Different somewhere", "arrow.triangle.branch", managed.count(where: \.isDifferentSomewhere))
            let changed = managed.count(where: \.isChangedInFirefox)
            if changed > 0 { row(.changed, "Changed inside Firefox", "exclamationmark.circle", changed) }
            Spacer().frame(height: 14)
            ForEach(Catalog.Page.allCases, id: \.self) { p in
                let n = managed.count { $0.item.page == p }
                if n > 0 { row(.page(p), p.title(model.labels), p.symbol, n) }
            }
            Spacer().frame(height: 14)
            row(.shortcuts, "Keyboard shortcuts", "keyboard", snapshot.masterShortcuts?.keys.count ?? 0)
            row(.styling, "Custom styling", "paintbrush", snapshot.sharedStyling.files.count)
            row(.telemetry, "Telemetry", "lock", nil)
            Spacer(minLength: 12)
            let on = Set(snapshot.profiles.flatMap(\.telemetryStillOn)).sorted()
            if !on.isEmpty {
                Button { place = .telemetry } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Firefox still has telemetry on").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.rose)
                        Text("\(on.map(KnownPrefs.title(ofSharedTelemetry:)).joined(separator: ", ")). See how to turn it off.").font(.system(size: 11.5)).foregroundStyle(Theme.dusk).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }.padding(10).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
        .padding(.top, 46).padding(12).frame(width: 250).frame(maxHeight: .infinity, alignment: .top).background(Theme.burrow)
    }

    private func entry(_ p: Place, @ViewBuilder _ label: () -> some View) -> some View {
        Button { place = p } label: { label().padding(.horizontal, 10).padding(.vertical, 6).background(place == p ? Theme.ledge : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityAddTraits(place == p ? .isSelected : [])
    }
    private func row(_ p: Place, _ title: String, _ symbol: String, _ count: Int?) -> some View {
        entry(p) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 13)).frame(width: 18).foregroundStyle(place == p ? Theme.ink : Theme.dusk)
                Text(title).font(.system(size: 13, weight: place == p ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                if let count { Text("\(count)").font(.system(size: 12)).foregroundStyle(Theme.dusk) }
            }
        }
    }
}

extension Catalog.Page {
    var symbol: String {
        switch self {
        case .home: return "house"
        case .tabs: return "rectangle.on.rectangle"
        case .search: return "magnifyingglass"
        case .privacy: return "lock.shield"
        case .passwords: return "key"
        case .appearance: return "paintpalette"
        case .languages: return "globe"
        case .downloads: return "arrow.down.circle"
        case .accessibility: return "accessibility"
        case .ai: return "sparkles"
        case .permissions: return "hand.raised"
        case .about: return "info.circle"
        case .config: return "wrench.adjustable"
        }
    }
}

struct ProfileHeader: View {
    @Environment(AppModel.self) private var model
    let p: ProfileSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.summary(p) + (p.isRunning ? ". It's open in Firefox now." : ".")).font(.system(size: 13.5)).foregroundStyle(Theme.dusk)
            HStack {
                if model.needRestart.contains(where: { $0.id == p.id }) { Button("Restart \(p.profile.name)…") { model.askToRestart = p }.buttonStyle(PillStyle(prominent: true)).disabled(model.restarting.contains(p.id)) }
                if model.needsApply(p) { Button("Apply to \(p.profile.name)") { model.apply([p]) }.buttonStyle(PillStyle(prominent: true)).disabled(p.settings.hasErrors) }
                Button("Open Its Settings File") { model.openInEditor(p.overrideURL) }.buttonStyle(PillStyle()).help(p.overrideURL.path)
            }
        }
    }
}

struct TelemetryPage: View {
    @Environment(AppModel.self) private var model
    let snapshot: Snapshot

    var body: some View {
        let on = Set(snapshot.profiles.flatMap(\.telemetryStillOn)).sorted()
        VStack(alignment: .leading, spacing: 14) {
            ForEach(on, id: \.self) { n in
                VStack(alignment: .leading, spacing: 6) {
                    Text("Turn off “\(model.labels.telemetryTitle(n))”").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.rose)
                    Text("In any one profile, open Firefox's Settings, then \(model.labels.telemetryPage), and turn it off there. Firefox shares this switch between profiles, so once is enough. Foxkeeper can't change it for you.").font(.system(size: 13.5)).lineSpacing(2.5).fixedSize(horizontal: false, vertical: true)
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.rose.opacity(0.1), in: .rect(cornerRadius: 12))
            }
            Text(on.isEmpty ? "All telemetry is off in every profile, and Foxkeeper keeps it that way." : "Everything else is off in every profile, and Foxkeeper keeps it that way.").font(.system(size: 14))
            DisclosureGroup("The \(KnownPrefs.telemetryOff.count) settings it keeps off") {
                VStack(alignment: .leading, spacing: 5) { ForEach(KnownPrefs.telemetryOff.keys.sorted(), id: \.self) { Text($0).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(on.contains($0) ? Theme.rose : Theme.dusk).textSelection(.enabled) } }.padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
            }.font(.system(size: 13.5))
        }
    }
}

/// File problems and changes that haven't been applied, only while there are any.
struct Notices: View {
    @Environment(AppModel.self) private var model
    let snapshot: Snapshot

    var body: some View {
        let master = snapshot.master.problems
        VStack(alignment: .leading, spacing: 8) {
            let pending = model.profilesToApply.filter { !$0.settings.hasErrors }
            if !pending.isEmpty {
                Notice(color: Theme.ink, title: "Not applied yet", detail: "\(pending.map(\.profile.name).formatted()) \(pending.count == 1 ? "hasn't" : "haven't") got your latest settings.") {
                    Button("Apply") { model.apply(pending) }.buttonStyle(PillStyle(prominent: true))
                }
            }
            ForEach(model.needRestart) { p in
                let n = p.waitingChanges
                if model.restarting.contains(p.id) {
                    Notice(color: Theme.ink, title: "Restarting \(p.profile.name)…", detail: "If Firefox is asking you something, answer it there.") { ProgressView().controlSize(.small) }
                } else if !model.isPostponed(p) {
                    Notice(color: Theme.ink, title: "\(p.profile.name) needs a restart to finish \(n) change\(n == 1 ? "" : "s")", detail: "Other profiles stay open. Later is fine too: it happens by itself once you close this profile and open it again.") {
                        Button("Later") { model.postpone(p) }.buttonStyle(PillStyle())
                        Button("Restart Now…") { model.askToRestart = p }.buttonStyle(PillStyle(prominent: true))
                    }
                }
            }
            if !master.isEmpty { fileNotice("The settings file for everyone", master, model.paths.master) }
            ForEach(snapshot.profiles) { p in
                let own = p.settings.problems.filter { $0.role == .override }.map(\.problem)
                if !own.isEmpty { fileNotice("\(p.profile.name)'s settings file", own, p.overrideURL) }
                if let e = model.applyErrors[p.id] { Notice(color: Theme.rose, title: "Couldn't apply to \(p.profile.name)", detail: e) {} }
            }
            // Found only when combined with a profile, such as a wrong type or a telemetry line.
            let found = Set(snapshot.profiles.flatMap { $0.settings.problems.filter { $0.role == .master }.map(\.problem) }).subtracting(master)
            if !found.isEmpty { fileNotice("The settings file for everyone", found.sorted { $0.line < $1.line }, model.paths.master) }
            if !snapshot.strayFiles.isEmpty {
                Notice(color: Theme.ink, title: "No profile is called " + snapshot.strayFiles.map { "“\($0.dropLast(3))”" }.formatted(), detail: "Files in ~/.config/foxkeeper/profiles are matched to profiles by name, so \(snapshot.strayFiles.count == 1 ? "this one isn't" : "these aren't") used.") {}
            }
        }
    }

    private func fileNotice(_ name: String, _ problems: [PrefProblem], _ url: URL) -> some View {
        let isError = problems.contains { $0.severity == .error }
        let lines = problems.prefix(5).map(\.description) + (problems.count > 5 ? ["and \(problems.count - 5) more"] : [])
        return Notice(color: isError ? Theme.rose : Theme.ink, title: isError ? "\(name) has mistakes, so it can't be applied" : "\(name) has lines that do nothing", detail: lines.joined(separator: "\n")) {
            Button("Open File") { model.openInEditor(url) }.buttonStyle(PillStyle())
        }
    }
}

struct Notice<Actions: View>: View {
    let color: Color, title: String, detail: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(color)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.dusk).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            actions
        }
        .padding(12).background(Theme.burrow, in: .rect(cornerRadius: 10))
    }
}
