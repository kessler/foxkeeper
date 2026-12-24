import FoxkeeperCore
import SwiftUI

struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let delegate: AppDelegate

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
                if let s = model.snapshot { SettingsView(snapshot: s) }
            }
        }
        .frame(minWidth: 720, minHeight: 440)
        .alert("That didn't work", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {} message: { Text(model.alert ?? "") }
        // In the Dock and Cmd-Tab only while the window is open.
        .onAppear { AppDelegate.setWindowed(true); delegate.showWindow = show }
        .onDisappear { AppDelegate.setWindowed(false) }
    }

    private func show() {
        openWindow(id: "main")
        AppDelegate.setWindowed(true)
        // Opened from a second copy, macOS may not let us take the front.
        NSApp.windows.first { $0.title == "Foxkeeper" && $0.isVisible }?.orderFrontRegardless()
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
            macOS protects this folder because it also holds your cookies and logins. Foxkeeper only reads and writes settings \
            and shortcuts there. You need to allow it once.
            """)
            if canRead { Text("It can read the folder, but not write to it.") }
        } actions: {
            Button("Grant Access…") { model.grantAccess() }.buttonStyle(.borderedProminent)
            Button("Check Again") { model.checkAccess() }
        }
    }
}

struct SettingsView: View {
    enum Show: String, CaseIterable, Identifiable {
        case all = "All", differences = "Differences", attention = "Needs Attention"
        var id: Self { self }
    }
    enum Page: String, CaseIterable, Identifiable {
        case settings = "Settings", shortcuts = "Shortcuts"
        var id: Self { self }
    }

    @Environment(AppModel.self) private var model
    let snapshot: Snapshot
    @State private var page = Page.settings
    @State private var search = ""
    @State private var show = Show.all
    @State private var adding = false
    @State private var importing = false

    var body: some View {
        VStack(spacing: 0) {
            Notices(snapshot: snapshot)
            ScrollView(.horizontal) {
                HStack(spacing: 10) { ForEach(snapshot.profiles) { ProfileCard(p: $0) } }.padding(12)
            }
            .scrollIndicators(.never)
            Divider()
            switch page {
            case .settings: SettingsTable(snapshot: snapshot, search: search, show: show)
            case .shortcuts: ShortcutsPage(snapshot: snapshot)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("Page", selection: $page) { ForEach(Page.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            }
            ToolbarItemGroup {
                if page == .settings {
                    Picker("Show", selection: $show) { ForEach(Show.allCases) { Text($0.rawValue).tag($0) } }
                    Button("Add Setting", systemImage: "plus") { adding = true }
                }
                Button("Import…", systemImage: "square.and.arrow.down") { importing = true }.help("Copy settings from a profile you already tuned")
                Button("Edit Master File", systemImage: "doc.text") { model.openInEditor(model.paths.master) }
                Button("Apply to All") { model.applyAll() }.disabled(model.profilesToApply.isEmpty).buttonStyle(.borderedProminent)
            }
        }
        .searchable(text: $search, prompt: "Find a setting")
        .sheet(isPresented: $adding) { AddSettingSheet(snapshot: snapshot) }
        .sheet(isPresented: $importing) { ImportSheet(snapshot: snapshot) }
    }
}

struct ProfileCard: View {
    @Environment(AppModel.self) private var model
    let p: ProfileSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ProfileDot(profile: p)
                Text(p.profile.name).fontWeight(.semibold)
                if p.isRunning { Text("open").font(.caption).foregroundStyle(.secondary) }
            }
            Text(p.summary).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Apply") { model.apply([p]) }.disabled(!model.needsApply(p) || p.settings.hasErrors)
                Button("Edit File") { model.openInEditor(p.overrideURL) }.help(p.overrideURL.path)
            }
            .controlSize(.small)
            if let e = model.applyErrors[p.id] {
                Text(e).font(.caption).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(minWidth: 210, maxWidth: 320, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Profile \(p.profile.name)")
    }
}

/// Telemetry and file problems, always at the top.
struct Notices: View {
    @Environment(AppModel.self) private var model
    let snapshot: Snapshot

    var body: some View {
        let on = Set(snapshot.profiles.flatMap(\.telemetryStillOn)).sorted()
        let master = snapshot.master.problems
        VStack(alignment: .leading, spacing: 8) {
            if !on.isEmpty {
                Notice(color: .red, symbol: "exclamationmark.triangle.fill",
                       title: "Telemetry is on: " + on.map(KnownPrefs.title(ofSharedTelemetry:)).joined(separator: ", "),
                       detail: "Firefox shares these switches between profiles and ignores user.js for them. Turn them off in any one profile, in Settings › Privacy & Security, and Firefox turns them off in all of them.") {}
            }
            if !master.isEmpty {
                fileNotice("master.js", master, model.paths.master)
            }
            ForEach(snapshot.profiles) { p in
                let own = p.settings.problems.filter { $0.role == .override }.map(\.problem)
                if !own.isEmpty { fileNotice(p.overrideURL.lastPathComponent, own, p.overrideURL) }
            }
            // Found only when combined with a profile, such as a wrong type or a telemetry line in master.
            let found = Set(snapshot.profiles.flatMap { $0.settings.problems.filter { $0.role == .master }.map(\.problem) }).subtracting(master)
            if !found.isEmpty { fileNotice("master.js", found.sorted { $0.line < $1.line }, model.paths.master) }
            if !snapshot.strayFiles.isEmpty {
                Notice(color: .yellow, symbol: "questionmark.folder", title: "No profile is called " + snapshot.strayFiles.map { "“\($0.dropLast(3))”" }.joined(separator: ", "),
                       detail: "Files in ~/.config/foxkeeper/profiles are matched to profiles by name. These aren't used.") {}
            }
        }
        .padding(on.isEmpty && snapshot.profiles.allSatisfy { $0.settings.problems.isEmpty } && master.isEmpty && snapshot.strayFiles.isEmpty ? 0 : 12)
    }

    private func fileNotice(_ name: String, _ problems: [PrefProblem], _ url: URL) -> some View {
        let isError = problems.contains { $0.severity == .error }
        let lines = problems.prefix(5).map(\.description) + (problems.count > 5 ? ["and \(problems.count - 5) more"] : [])
        return Notice(color: isError ? .red : .yellow, symbol: isError ? "xmark.octagon.fill" : "exclamationmark.triangle",
                      title: isError ? "\(name) has errors, so it can't be applied" : "Check \(name)", detail: lines.joined(separator: "\n")) {
            Button("Open in Editor") { model.openInEditor(url) }
        }
    }
}

struct Notice<Actions: View>: View {
    let color: Color, symbol: String, title: String, detail: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Spacer()
            actions
        }
        .padding(10)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 8))
    }
}
