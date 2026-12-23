import FoxkeeperCore
import SwiftUI

@main
struct FoxkeeperApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Foxkeeper", id: "main") {
            MainWindow().environment(model)
        }
        .defaultSize(width: 1000, height: 680)
        .defaultLaunchBehavior(UserDefaults.standard.bool(forKey: "openedBefore") ? .suppressed : .presented)

        MenuBarExtra("Foxkeeper", systemImage: model.profiles.contains { !$0.telemetryStillOn.isEmpty } ? "exclamationmark.triangle" : "slider.horizontal.3") {
            MenuContent().environment(model)
        }
    }
}

struct MenuContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        switch model.phase {
        case .loading: Text("Reading Firefox's profiles…")
        case .needsAccess: Button("Grant Access to Firefox's Folder…") { model.grantAccess() }
        case .failed: Button("Something needs attention…", action: open)
        case .ready:
            ForEach(model.profiles) { p in
                Button(action: open) {
                    dotImage(p)
                    Text(p.profile.name + (p.isRunning ? " (open)" : ""))
                    Text(p.settings.hasErrors ? "The settings files have errors" : p.summary)
                }
            }
            if model.profiles.contains(where: { !$0.telemetryStillOn.isEmpty }) {
                Button("⚠︎ Telemetry is on in Firefox…", action: open)
            }
            Divider()
            Button("Apply to All Profiles") { model.applyAll() }.disabled(model.profilesToApply.isEmpty)
            Toggle("Apply Automatically When Files Change", isOn: $model.autoApply)
        }
        Divider()
        Button("Open Foxkeeper…", action: open).keyboardShortcut("o")
        Button("Quit Foxkeeper") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate()
    }
}
