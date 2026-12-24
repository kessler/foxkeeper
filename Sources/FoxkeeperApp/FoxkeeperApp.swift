import FoxkeeperCore
import SwiftUI

/// Foxkeeper is only open while you use it. Firefox reads the generated files by itself, and anything that has to wait
/// for a profile to close is finished then, or the next time Foxkeeper opens.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidFinishLaunching(_ notification: Notification) {
        SingleInstance.whenAsked(.app) {
            guard let w = NSApp.windows.first(where: { $0.title == "Foxkeeper" }) else { return }
            if w.isMiniaturized { w.deminiaturize(nil) }
            // Asked by a second copy, macOS may not let us take the front any other way.
            w.orderFrontRegardless()
            NSApp.activate()
        }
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
            MainWindow().environment(model)
        }
        .defaultSize(width: 1120, height: 760)
        .windowStyle(.hiddenTitleBar)
        .restorationBehavior(.disabled)
    }
}
