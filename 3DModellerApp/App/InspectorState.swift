/// The tabs of a window's inspector
enum InspectorTab: String, CaseIterable, Identifiable {
    case properties
    case assistant

    var id: String { rawValue }

    var label: String {
        switch self {
        case .properties: "Properties"
        case .assistant: "Assistant"
        }
    }
}

/// Whether a window shows its inspector, and on which tab
struct InspectorState: Equatable {
    var isPresented = true
    var tab = InspectorTab.assistant

    /// Hides the assistant when it is showing, otherwise shows the inspector on the assistant tab
    mutating func toggleAssistant() {
        if isPresented && tab == .assistant {
            isPresented = false
        } else {
            tab = .assistant
            isPresented = true
        }
    }
}
