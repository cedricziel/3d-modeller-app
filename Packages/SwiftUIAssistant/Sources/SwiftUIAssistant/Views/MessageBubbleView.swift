import SwiftUI

/// A single message bubble in the chat
public struct MessageBubbleView: View {
    let message: Message
    let theme: any AssistantTheme

    public init(message: Message, theme: any AssistantTheme = DefaultAssistantTheme()) {
        self.message = message
        self.theme = theme
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .user {
                Spacer(minLength: 60)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                if showsTextBubble {
                    content
                        .foregroundStyle(textColor)
                        .padding(theme.bubblePadding)
                        .background(backgroundColor)
                        .clipShape(RoundedRectangle(cornerRadius: theme.bubbleCornerRadius))
                }

                if let toolCalls = message.toolCalls, !toolCalls.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(toolCalls) { ToolExecutionView(toolCall: $0, theme: theme) }
                    }
                }

                // Timestamp
                Text(message.timestamp, style: .time)
                    .font(theme.timestampFont)
                    .foregroundStyle(.secondary)
            }

            if message.role == .assistant || message.role == .system {
                Spacer(minLength: 60)
            }
        }
    }

    /// Assistant replies render block markdown; what the user typed keeps its line breaks and only its inline
    /// styling.
    @ViewBuilder
    private var content: some View {
        if message.role == .user {
            Text(formattedContent)
                .textSelection(.enabled)
        } else {
            MarkdownView(message.content, font: theme.messageFont)
        }
    }

    var showsTextBubble: Bool {
        !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var backgroundColor: Color {
        switch message.role {
        case .user:
            return theme.userMessageBackground
        case .assistant, .system:
            return theme.assistantMessageBackground
        case .toolResult:
            return theme.toolExecutionColor.opacity(0.2)
        }
    }

    private var textColor: Color {
        switch message.role {
        case .user:
            return theme.userMessageTextColor
        case .assistant, .system, .toolResult:
            return theme.assistantMessageTextColor
        }
    }

    private var formattedContent: AttributedString {
        do {
            // Use inlineOnlyPreservingWhitespace to keep line breaks while parsing inline markdown
            var attributed = try AttributedString(
                markdown: message.content,
                options: AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .inlineOnlyPreservingWhitespace
                )
            )
            // Apply theme font as base
            attributed.font = theme.messageFont
            return attributed
        } catch {
            // Fallback to plain text if markdown parsing fails
            var plain = AttributedString(message.content)
            plain.font = theme.messageFont
            return plain
        }
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 16) {
        MessageBubbleView(
            message: Message(role: .user, content: "Create a **red** cube"),
            theme: DefaultAssistantTheme()
        )

        MessageBubbleView(
            message: Message(
                role: .assistant,
                content: "I'll create a **red cube** for you using `create_primitive`.",
                toolCalls: [
                    ToolCall(id: "1", name: "create_primitive", arguments: [:], status: .completed)
                ]
            ),
            theme: DefaultAssistantTheme()
        )

        MessageBubbleView(
            message: Message(
                role: .assistant,
                content: "Here's what I can do:\n- *Create* primitives\n- **Transform** objects\n- Set `materials`"
            ),
            theme: DefaultAssistantTheme()
        )
    }
    .padding()
    .frame(width: 400)
}
