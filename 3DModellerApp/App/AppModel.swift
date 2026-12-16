import Observation

/// Global application state
@MainActor
@Observable
final class AppModel {
    // MARK: - UI State

    var showInspector: Bool = true

    var inspectorTab: InspectorTab = .assistant

    /// Currently selected tool
    var selectedTool: EditingTool = .select

    enum InspectorTab: String, CaseIterable, Identifiable {
        case properties
        case assistant

        var id: String { rawValue }

        var label: String {
            switch self {
            case .properties: return "Properties"
            case .assistant: return "Assistant"
            }
        }
    }

    // MARK: - Editing Tools

    enum EditingTool: String, CaseIterable, Identifiable {
        case select
        case move
        case rotate
        case scale

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .select: return "arrow.up.left.and.arrow.down.right"
            case .move: return "arrow.up.and.down.and.arrow.left.and.right"
            case .rotate: return "arrow.triangle.2.circlepath"
            case .scale: return "arrow.up.left.and.arrow.down.right.circle"
            }
        }

        var label: String {
            switch self {
            case .select: return "Select"
            case .move: return "Move"
            case .rotate: return "Rotate"
            case .scale: return "Scale"
            }
        }

        var shortcut: String {
            switch self {
            case .select: return "Q"
            case .move: return "W"
            case .rotate: return "E"
            case .scale: return "R"
            }
        }
    }

    // MARK: - View Actions

    func toggleAssistant() {
        if showInspector && inspectorTab == .assistant {
            showInspector = false
        } else {
            inspectorTab = .assistant
            showInspector = true
        }
    }

    func frameSelection() {
        // Will be implemented with scene manager
        print("Frame selection")
    }

    func frameAll() {
        // Will be implemented with scene manager
        print("Frame all")
    }
}
