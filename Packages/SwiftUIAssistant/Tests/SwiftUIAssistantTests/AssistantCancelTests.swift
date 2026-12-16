import Foundation
import Synchronization
import Testing

@testable import SwiftUIAssistant

@Suite("Stopping a reply")
@MainActor
struct AssistantCancelTests {
    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test("Stopping while the reply streams drops the partial reply and reports no error")
    func stopWhileStreaming() async throws {
        let provider = GatedStreamingProvider(
            [.event(.text("Hal")), .gate],
            response: LLMResponse(content: "Half", toolCalls: nil, stopReason: .endTurn))
        let assistant = Assistant(provider: provider, tools: [], contextProvider: { MockContext() })

        let task = Task { try await assistant.send("hi") }
        let streaming = await waitUntil { assistant.streamingReply?.text == "Hal" }
        assistant.stop()
        await provider.release()
        try await task.value

        #expect(streaming)
        #expect(!assistant.isProcessing)
        #expect(assistant.streamingReply == nil)
        #expect(assistant.currentError.map { "\($0)" } == nil)
        #expect(assistant.messages.map(\.role) == [.user])
    }

    @Test("Stopping during tool calls runs no further tool and answers every call so the conversation stays valid")
    func stopDuringTools() async throws {
        let provider = MockLLMProvider()
        await provider.queueResponse(
            LLMResponse(
                content: nil,
                toolCalls: [
                    ToolCall(id: "a", name: "probe", arguments: [:], status: .pending),
                    ToolCall(id: "b", name: "probe", arguments: [:], status: .pending),
                ],
                stopReason: .toolUse))
        await provider.queueTextResponse("never requested")
        let runs = Mutex(0)
        let stopper = Mutex<Assistant?>(nil)
        let tool = MockTool(id: "probe", name: "probe", description: "d") { _ in
            runs.withLock { $0 += 1 }
            await MainActor.run { stopper.withLock { $0 }?.stop() }
            return ToolExecutionResult(success: true, message: "ran", data: nil)
        }
        let assistant = Assistant(provider: provider, tools: [tool], contextProvider: { MockContext() })
        stopper.withLock { $0 = assistant }

        try await assistant.send("go")

        #expect(runs.withLock { $0 } == 1)
        #expect(assistant.messages.map(\.role) == [.user, .assistant, .toolResult, .toolResult])
        #expect(assistant.messages.compactMap(\.toolCallId) == ["a", "b"])
        #expect(assistant.messages.last?.content.contains("stopped") == true)
        #expect(assistant.currentError.map { "\($0)" } == nil)
        #expect(!assistant.isProcessing)
    }

    @Test("Stopping when no reply is running changes nothing")
    func stopWhenIdle() {
        let assistant = Assistant(provider: MockLLMProvider(), tools: [], contextProvider: { MockContext() })
        assistant.stop()
        #expect(assistant.messages.isEmpty)
    }
}
