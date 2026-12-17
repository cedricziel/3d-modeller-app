import SwiftUI

/// One tool call of a turn: its label, status and duration, expanding to its arguments and result
public struct ToolExecutionView: View {
    let toolCall: ToolCall
    let theme: any AssistantTheme

    /// What the reader chose; until then a failed call is open and the others are closed
    @State private var chosenExpansion: Bool?

    private var isExpanded: Bool { chosenExpansion ?? (toolCall.status == .failed) }

    public init(toolCall: ToolCall, theme: any AssistantTheme = DefaultAssistantTheme()) {
        self.toolCall = toolCall
        self.theme = theme
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                chosenExpansion = !isExpanded
            } label: {
                header
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Hides the details" : "Shows the arguments and result")

            if isExpanded {
                details
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.assistantMessageBackground.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(color.opacity(0.3), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))

            statusIcon
                .foregroundStyle(color)
                .frame(width: 20, height: 20)

            Text(toolCall.title)
                .font(.caption.bold())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            if let duration = toolCall.duration {
                Text(Self.durationText(duration))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(Self.statusText(toolCall.status))
                .font(.caption2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(color.opacity(0.2))
                .foregroundStyle(color)
                .clipShape(Capsule())
        }
        .contentShape(Rectangle())
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Arguments", text: toolCall.prettyArguments, monospaced: true)
            if let result = toolCall.result {
                section(
                    result.success ? "Result" : "Error", text: result.message, monospaced: false,
                    tint: result.success ? .primary : theme.errorColor)
            }
        }
    }

    private func section(_ title: String, text: String, monospaced: Bool, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            Text(text)
                .font(monospaced ? .system(.caption, design: .monospaced) : .caption)
                .foregroundStyle(tint)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch toolCall.status {
        case .pending: Image(systemName: "clock")
        case .executing: ProgressView().controlSize(.small)
        case .completed: Image(systemName: "checkmark.circle.fill")
        case .failed: Image(systemName: "xmark.circle.fill")
        }
    }

    private var color: Color {
        switch toolCall.status {
        case .pending: .secondary
        case .executing: theme.toolExecutionColor
        case .completed: .green
        case .failed: theme.errorColor
        }
    }

    // MARK: - Text

    static func statusText(_ status: ToolCall.Status) -> String {
        switch status {
        case .pending: "Pending"
        case .executing: "Running"
        case .completed: "Done"
        case .failed: "Failed"
        }
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        if seconds < 0.001 { return "<1 ms" }
        if seconds < 1 { return "\(Int((seconds * 1000).rounded())) ms" }
        if seconds < 60 { return String(format: "%.1f s", seconds) }
        let whole = Int(seconds.rounded())
        return "\(whole / 60) min \(whole % 60) s"
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 12) {
        ToolExecutionView(
            toolCall: ToolCall(id: "1", name: "add_feature", arguments: [:], status: .pending),
            theme: DefaultAssistantTheme()
        )

        ToolExecutionView(
            toolCall: ToolCall(
                id: "2", name: "batch", arguments: ["operations": []], status: .executing, summary: "Batch · 5 edits"),
            theme: DefaultAssistantTheme()
        )

        ToolExecutionView(
            toolCall: ToolCall(
                id: "3",
                name: "add_feature",
                arguments: ["type": "hole", "name": "Mount"],
                status: .completed,
                result: .success("Added Mount to part Bracket"),
                summary: "Add feature Mount (hole)",
                duration: 0.34
            ),
            theme: DefaultAssistantTheme()
        )

        ToolExecutionView(
            toolCall: ToolCall(
                id: "4",
                name: "delete_feature",
                arguments: ["feature": "Mount"],
                status: .failed,
                result: .failure("No feature named 'Mount'"),
                summary: "Delete feature Mount",
                duration: 0.02
            ),
            theme: DefaultAssistantTheme()
        )
    }
    .padding()
    .frame(width: 350)
}
