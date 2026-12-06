import MarfaConnection
import SwiftUI
import Updates

@main
struct AppMain: App {
    @State private var root = AppRoot()

    var body: some Scene {
        WindowGroup {
            ContentView(root: root)
        }
        .commands {
            // A build with no feed and no key has no updater, so the menu item does not exist.
            if let updater = root.updater {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
        }
    }
}
