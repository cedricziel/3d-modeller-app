import SwiftUI

/// The main assistant chat view
///
/// This is a drop-in component that provides a complete chat interface
/// for interacting with the assistant.
///
/// ```swift
/// AssistantView(assistant: assistant)
/// ```
public struct AssistantView: View {
    let assistant: Assistant
    let theme: any AssistantTheme

    @State private var inputText = ""

    public init(
        assistant: Assistant,
        theme: any AssistantTheme = DefaultAssistantTheme()
    ) {
        self.assistant = assistant
        self.theme = theme
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Messages
            MessageListView(
                messages: assistant.messages,
                theme: theme,
                isProcessing: assistant.isProcessing,
                streamingReply: assistant.streamingReply
            )

            if let error = assistant.currentError {
                ErrorBanner(message: error.localizedDescription) { assistant.dismissError() }
            }

            Divider()

            // Input
            ChatInputView(
                text: $inputText,
                isProcessing: assistant.isProcessing,
                onSend: sendMessage,
                onStop: assistant.stop
            )
        }
        .background(theme.backgroundColor)
    }

    private func sendMessage() {
        let message = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }

        inputText = ""

        Task {
            // A failure is kept in `currentError`, which the banner shows.
            try? await assistant.send(message)
        }
    }
}

/// A failed or cut-short reply, shown above the input until dismissed or the next message is sent
struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.12))
    }
}

// MARK: - Preview

#Preview {
    // Note: Preview requires a mock assistant setup
    Text("AssistantView Preview")
        .frame(width: 400, height: 600)
}
