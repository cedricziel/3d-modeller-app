import Foundation
import Observation
import SwiftUI

/// The main assistant class that orchestrates LLM interactions and tool execution
@MainActor
@Observable
public final class Assistant {
    // MARK: - Published State

    /// All messages in the conversation
    public private(set) var messages: [Message] = []

    /// Whether the assistant is currently processing a request
    public private(set) var isProcessing: Bool = false

    /// The current error, if any
    public private(set) var currentError: AssistantError?

    /// The reply the model is still generating, until its turn is complete
    public private(set) var streamingReply: StreamingReply?

    /// The running turn, so `stop()` can cancel it
    @ObservationIgnored private var turn: Task<Void, any Error>?

    // MARK: - Dependencies

    private let provider: any LLMProvider
    private let toolRegistry: ToolRegistry
    private let contextProvider: @Sendable () -> any AssistantContext
    private let configuration: AssistantConfiguration

    /// Built on the first request and reused until the history is cleared, because
    /// models that replay thinking reject a system prompt that changes mid-conversation
    private var conversationSystemPrompt: String?

    // MARK: - Initialization

    /// Create a new assistant
    /// - Parameters:
    ///   - provider: The LLM provider to use
    ///   - tools: Available tools the assistant can use
    ///   - contextProvider: Closure that returns the current context
    ///   - configuration: Configuration options
    public init(
        provider: any LLMProvider,
        tools: [any AssistantTool],
        contextProvider: @escaping @Sendable () -> any AssistantContext,
        configuration: AssistantConfiguration = .default
    ) {
        self.provider = provider
        self.toolRegistry = ToolRegistry(tools: tools)
        self.contextProvider = contextProvider
        self.configuration = configuration
    }

    // MARK: - Public API

    /// Send a message and process the response
    /// - Parameter message: The user's message
    public func send(_ message: String) async throws {
        guard !isProcessing else { return }

        isProcessing = true
        currentError = nil

        defer { isProcessing = false }

        // Add user message
        let context = configuration.attachesContextToMessages ? contextProvider().contextDescription : nil
        messages.append(Message.user(message, context: context))

        // Process response (may involve multiple tool execution rounds)
        let turn = Task { try await processResponse() }
        self.turn = turn
        defer { self.turn = nil }
        do {
            try await withTaskCancellationHandler {
                try await turn.value
            } onCancel: {
                turn.cancel()
            }
        } catch where Self.isCancellation(error) {
            answerOpenToolCalls()
        } catch {
            currentError = error as? AssistantError ?? .unknown(error)
            throw error
        }
    }

    /// Stops the running reply; a tool that is already running finishes first
    public func stop() {
        turn?.cancel()
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static let notRun = "Not run: the user stopped the reply before this tool ran."

    /// The API refuses a tool call without a result, so every call of a stopped turn gets one.
    private func answerOpenToolCalls() {
        guard let index = messages.lastIndex(where: { $0.role == .assistant }),
            let calls = messages[index].toolCalls
        else { return }
        let answered = Set(messages[index...].compactMap(\.toolCallId))
        for call in calls where !answered.contains(call.id) {
            skip(call.id)
        }
    }

    /// Whether there is a conversation to clear and no reply is still being added to it
    public var canClearHistory: Bool {
        !messages.isEmpty && !isProcessing
    }

    /// Clear the conversation history; does nothing while a reply is in progress
    public func clearHistory() {
        // A running turn would keep appending to the cleared history, sending tool results without their tool use
        guard !isProcessing else { return }
        messages.removeAll()
        conversationSystemPrompt = nil
        currentError = nil
    }

    /// Hides the current error once the user has seen it
    public func dismissError() {
        currentError = nil
    }

    /// Register additional tools
    public func registerTool(_ tool: any AssistantTool) {
        toolRegistry.register(tool)
    }

    // MARK: - Private Implementation

    private func processResponse() async throws {
        var rounds = 0

        while rounds < configuration.maxToolExecutionRounds {
            rounds += 1

            let systemPrompt =
                conversationSystemPrompt
                ?? configuration.buildSystemPrompt(context: contextProvider())
            conversationSystemPrompt = systemPrompt

            streamingReply = StreamingReply()
            defer { streamingReply = nil }
            let response = try await provider.streamMessage(
                messages.last?.content ?? "",
                systemPrompt: systemPrompt,
                conversationHistory: messages,
                tools: toolRegistry.allTools
            ) { [weak self] event in
                await self?.apply(event)
            }
            streamingReply = nil

            // The partial reply of a declined turn is not part of the conversation.
            if response.stopReason == .refusal {
                currentError = .refused(category: response.refusalCategory)
                return
            }

            // Add assistant message if there's content
            let toolCalls = response.toolCalls?.map(withSummary)
            if let content = response.content {
                messages.append(Message.assistant(content, toolCalls: toolCalls, rawContent: response.rawContent))
            } else if let toolCalls, !toolCalls.isEmpty {
                // Tool calls without text content
                messages.append(Message.assistant("", toolCalls: toolCalls, rawContent: response.rawContent))
            }

            // Execute tool calls if present
            if response.hasToolCalls, let toolCalls = response.toolCalls {
                for toolCall in toolCalls {
                    guard !Task.isCancelled else {
                        skip(toolCall.id)
                        continue
                    }
                    updateToolCall(toolCall.id) { $0.status = .executing }
                    let started = ContinuousClock.now
                    let result = await executeToolCall(toolCall)
                    let elapsed = started.duration(to: .now)
                    updateToolCall(toolCall.id) {
                        $0.status = result.success ? .completed : .failed
                        $0.result = result
                        $0.duration = elapsed.seconds
                    }
                    messages.append(
                        Message.toolResult(
                            toolCallId: toolCall.id, content: result.toPromptString(), images: result.images))
                }
                try Task.checkCancellation()

                // Continue to get LLM's response after tool execution
                continue
            }

            if response.stopReason == .maxTokens {
                currentError = .outputLimitReached
            }
            return
        }
        currentError = .toolRoundLimitReached(configuration.maxToolExecutionRounds)
    }

    private func apply(_ event: LLMStreamEvent) {
        guard var reply = streamingReply else { return }
        switch event {
        case .thinking(let summary):
            // A block starts with empty text, then its summary arrives in pieces.
            reply.thinking = summary.isEmpty ? "" : reply.thinking + summary
            reply.isThinking = true
            reply.writingTool = nil
        case .text(let text):
            reply.text += text
            reply.isThinking = false
            reply.writingTool = nil
        case .toolUseStarted(let name):
            reply.writingTool = name
            reply.isThinking = false
        }
        streamingReply = reply
    }

    private func withSummary(_ call: ToolCall) -> ToolCall {
        var call = call
        call.summary = toolRegistry.tool(named: call.name)?.summary(arguments: call.arguments)
        return call
    }

    /// Changes a tool call of the conversation, which is shown as its status, result and duration
    private func updateToolCall(_ id: String, _ change: (inout ToolCall) -> Void) {
        for index in messages.indices.reversed() {
            guard let position = messages[index].toolCalls?.firstIndex(where: { $0.id == id }) else { continue }
            change(&messages[index].toolCalls![position])
            return
        }
    }

    /// Answers a call that will not run, in the conversation and on its row
    private func skip(_ id: String) {
        updateToolCall(id) {
            $0.status = .failed
            $0.result = .failure(Self.notRun)
        }
        messages.append(Message.toolResult(toolCallId: id, content: Self.notRun))
    }

    private func executeToolCall(_ toolCall: ToolCall) async -> ToolExecutionResult {
        guard let tool = toolRegistry.tool(named: toolCall.name) else {
            return .failure("Tool '\(toolCall.name)' not found")
        }

        do {
            return try await tool.execute(arguments: toolCall.arguments)
        } catch let error as AssistantError {
            currentError = error
            return .failure(error.localizedDescription)
        } catch {
            let assistantError = AssistantError.toolExecutionFailed(
                toolName: toolCall.name,
                reason: error.localizedDescription
            )
            currentError = assistantError
            return .failure(error.localizedDescription)
        }
    }
}

/// The part of a reply that has arrived so far
public struct StreamingReply: Equatable, Sendable {
    public var text: String
    /// Whether the model is thinking rather than writing
    public var isThinking: Bool
    /// The summary of the current thinking block, as far as it has arrived
    public var thinking: String
    /// The tool the model is writing a call to, until the call runs
    public var writingTool: String?

    public init(text: String = "", isThinking: Bool = false, thinking: String = "", writingTool: String? = nil) {
        self.text = text
        self.isThinking = isThinking
        self.thinking = thinking
        self.writingTool = writingTool
    }
}
