import FoxkeeperCore
import SwiftUI

/// Opening the app again while it runs (Finder, Spotlight, Dock) shows the window. The menu bar icon can't be
/// the only way in: macOS hides it when the menu bar is full, for example behind the notch.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the window, which always opens at launch.
    var showWindow: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow?()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        SingleInstance.whenAsked(.app) { [weak self] in self?.showWindow?() }
    }

    /// In the Dock and in front, or only in the menu bar.
    static func setWindowed(_ windowed: Bool) {
        NSApp.setActivationPolicy(windowed ? .regular : .accessory)
        #if DEBUG
        if DebugUITest.isOn { return }  // Visible, but never takes the keyboard from whoever is working.
        #endif
        if windowed { NSApp.activate() }
    }
}

extension Paths {
    /// FOXKEEPER_HOME tries the app on made-up data. See scripts/demo-home.sh.
    static let app = ProcessInfo.processInfo.environment["FOXKEEPER_HOME"].map { Paths(home: URL(filePath: $0)) } ?? Paths()
}

@main enum Main {
    static func main() {
        guard SingleInstance.acquire(.app) else {
            SingleInstance.askOtherToShowItsWindow(.app)
            return
        }
        FoxkeeperApp.main()
    }
}

struct FoxkeeperApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Foxkeeper", id: "main") {
            MainWindow(delegate: delegate).environment(model)
        }
        .defaultSize(width: 1120, height: 760)
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)

        MenuBarExtra {
            MenuContent().environment(model)
        } label: {
            Image(nsImage: TrayIcon.image(warning: model.profiles.contains { !$0.telemetryStillOn.isEmpty }))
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
                    dotImage(model.look(p.id))
                    Text(p.profile.name + (p.isRunning ? " (open)" : ""))
                    Text(model.summary(p))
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
        AppDelegate.setWindowed(true)
    }
}
