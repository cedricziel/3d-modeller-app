import SwiftUI

/// A command the focused document window carries out.
struct WindowAction {
    let perform: () -> Void
}

extension FocusedValues {
    @Entry var toggleAssistantAction: WindowAction?
    @Entry var frameAllAction: WindowAction?
}

/// View menu commands that act on the focused document window.
struct ViewCommands: Commands {
    @FocusedValue(\.toggleAssistantAction) private var toggleAssistant
    @FocusedValue(\.frameAllAction) private var frameAll

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Toggle Assistant") { toggleAssistant?.perform() }
                .keyboardShortcut("\\", modifiers: .command)
                .disabled(toggleAssistant == nil)

            Divider()

            Button("Frame All") { frameAll?.perform() }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(frameAll == nil)
        }
    }
}
