import SwiftUI

@main
struct ModellerApp: App {
    var body: some Scene {
        DocumentGroup { document in
            ContentView(document: document)
        } makeDocument: { _, _ in
            CADModelDocument()
        }
        .defaultSize(width: 1440, height: 860)
        .commands {
            ImportExportCommands()
            SidebarCommands()
            InspectorCommands()
            ViewCommands()
        }

        #if os(macOS)
            Settings {
                SettingsView()
            }
        #endif
    }
}
