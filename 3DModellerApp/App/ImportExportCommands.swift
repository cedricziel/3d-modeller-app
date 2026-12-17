import SwiftUI

/// Opens the focused window's export sheet.
struct ExportAction {
    let perform: () -> Void
}

extension FocusedValues {
    @Entry var exportAction: ExportAction?
    /// Imports a STEP file into the focused window's document.
    @Entry var importSTEPAction: WindowAction?
}

struct ImportExportCommands: Commands {
    @FocusedValue(\.exportAction) private var exportAction
    @FocusedValue(\.importSTEPAction) private var importSTEPAction

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button("Import STEP…") { importSTEPAction?.perform() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(importSTEPAction == nil)
            Button("Export…") { exportAction?.perform() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(exportAction == nil)
        }
    }
}
