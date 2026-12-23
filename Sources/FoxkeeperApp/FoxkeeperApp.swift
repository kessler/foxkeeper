import SwiftUI

@main
struct FoxkeeperApp: App {
    var body: some Scene {
        MenuBarExtra("Foxkeeper", systemImage: "slider.horizontal.3") {
            Button("Quit Foxkeeper") { NSApp.terminate(nil) }
        }
    }
}
