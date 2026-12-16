import Foundation
import Testing

@testable import SwiftUIAssistant

@Suite("Assistant stop reasons and limits")
@MainActor
struct AssistantStopTests {
    private func assistant(
        _ provider: MockLLMProvider, tools: [any AssistantTool] = [],
        configuration: AssistantConfiguration = .default
    ) -> Assistant {
        Assistant(
            provider: provider, tools: tools, contextProvider: { MockContext() },
            configuration: configuration)
    }

    private func toolCall(_ id: String) -> ToolCall {
        ToolCall(id: id, name: "probe", arguments: [:], status: .pending)
    }

    @Test("A refused turn keeps no partial reply and says why")
    func refusal() async throws {
        let provider = MockLLMProvider()
        await provider.queueResponse(
            LLMResponse(
                content: "Partial", toolCalls: nil, stopReason: .refusal, refusalCategory: "cyber")
        )
        let assistant = assistant(provider)

        try await assistant.send("hello")

        #expect(assistant.messages.map(\.role) == [.user])
        guard case .refused(let category) = assistant.currentError else {
            Issue.record("Expected a refusal, got \(String(describing: assistant.currentError))")
            return
        }
        #expect(category == "cyber")
    }

    @Test("A reply cut off by the output limit is kept and reported")
    func outputLimit() async throws {
        let provider = MockLLMProvider()
        await provider.queueResponse(
            LLMResponse(content: "Half a", toolCalls: nil, stopReason: .maxTokens))
        let assistant = assistant(provider)

        try await assistant.send("hello")

        #expect(assistant.messages.last?.content == "Half a")
        guard case .outputLimitReached = assistant.currentError else {
            Issue.record("Expected the output limit, got \(String(describing: assistant.currentError))")
            return
        }
    }

    @Test("Complete tool calls in a reply cut off by the output limit still run")
    func outputLimitWithToolCalls() async throws {
        let provider = MockLLMProvider()
        await provider.queueResponse(
            LLMResponse(content: nil, toolCalls: [toolCall("t1")], stopReason: .maxTokens))
        await provider.queueTextResponse("Done")
        let assistant = assistant(
            provider, tools: [MockTool(id: "probe", name: "probe", description: "Probe")])

        try await assistant.send("hello")

        #expect(assistant.messages.map(\.role) == [.user, .assistant, .toolResult, .assistant])
        #expect(assistant.currentError.map { "\($0)" } == nil)
    }

    @Test("Stopping at the tool round limit says so, instead of ending silently")
    func roundLimit() async throws {
        let provider = MockLLMProvider()
        for round in 1...3 {
            await provider.queueToolCallResponse(content: nil, toolCalls: [toolCall("t\(round)")])
        }
        var configuration = AssistantConfiguration.default
        configuration.maxToolExecutionRounds = 2
        let assistant = assistant(
            provider, tools: [MockTool(id: "probe", name: "probe", description: "Probe")],
            configuration: configuration
        )

        try await assistant.send("hello")

        #expect(assistant.messages.last?.role == .toolResult)
        guard case .toolRoundLimitReached(let rounds) = assistant.currentError else {
            Issue.record("Expected the round limit, got \(String(describing: assistant.currentError))")
            return
        }
        #expect(rounds == 2)
    }

    @Test("A failed request is kept as the current error for the panel to show")
    func providerFailure() async {
        let provider = MockLLMProvider()
        await provider.setError(AssistantError.networkError("offline"))
        let assistant = assistant(provider)

        await #expect(throws: AssistantError.self) { try await assistant.send("hello") }

        guard case .networkError = assistant.currentError else {
            Issue.record("Expected the network error, got \(String(describing: assistant.currentError))")
            return
        }
        assistant.dismissError()
        #expect(assistant.currentError.map { "\($0)" } == nil)
    }
}
