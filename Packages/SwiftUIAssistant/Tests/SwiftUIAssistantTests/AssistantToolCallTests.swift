import Foundation
import Testing

@testable import SwiftUIAssistant

@Suite("Assistant tool calls")
@MainActor
struct AssistantToolCallTests {
    private struct Labelled: AssistantTool {
        let name = "add_box"
        let description = "Adds a box"
        let result: ToolExecutionResult
        var pause: Duration = .zero

        func summary(arguments: [String: JSONValue]) -> String? {
            arguments["name"]?.stringValue.map { "Add box \($0)" }
        }

        func execute(arguments: [String: JSONValue]) async throws -> ToolExecutionResult {
            try await Task.sleep(for: pause)
            return result
        }
    }

    private func run(_ tool: any AssistantTool, call: ToolCall) async throws -> Assistant {
        let provider = MockLLMProvider()
        await provider.queueToolCallResponse(content: "On it", toolCalls: [call])
        await provider.queueTextResponse("Done")
        let assistant = Assistant(provider: provider, tools: [tool], contextProvider: { MockContext() })
        try await assistant.send("go")
        return assistant
    }

    @Test("A finished call keeps its result, a duration and the tool's label")
    func storesResultAndDuration() async throws {
        let tool = Labelled(result: .success("Added Mount"), pause: .milliseconds(30))
        let call = ToolCall(id: "c1", name: "add_box", arguments: ["name": "Mount"])
        let assistant = try await run(tool, call: call)

        let stored = try #require(assistant.messages.compactMap(\.toolCalls).first?.first)
        #expect(stored.status == .completed)
        #expect(stored.result == .success("Added Mount"))
        #expect(try #require(stored.duration) >= 0.03)
        #expect(stored.summary == "Add box Mount")
        #expect(stored.title == "Add box Mount")
    }

    @Test("A tool that reports failure marks the call failed and keeps the error")
    func storesFailure() async throws {
        let assistant = try await run(
            Labelled(result: .failure("No such part")), call: ToolCall(id: "c1", name: "add_box", arguments: [:]))

        let stored = try #require(assistant.messages.compactMap(\.toolCalls).first?.first)
        #expect(stored.status == .failed)
        #expect(stored.result == .failure("No such part"))
        #expect(stored.duration != nil)
    }

    @Test("A thrown error and an unknown tool both fail the call")
    func throwsAndUnknown() async throws {
        let thrown = try await run(
            ThrowingMockTool(), call: ToolCall(id: "c1", name: "throwing_tool", arguments: [:]))
        let unknown = try await run(
            MockTool(id: "t", name: "t", description: "d"), call: ToolCall(id: "c2", name: "missing", arguments: [:]))

        let thrownCall = try #require(thrown.messages.compactMap(\.toolCalls).first?.first)
        let unknownCall = try #require(unknown.messages.compactMap(\.toolCalls).first?.first)
        #expect(thrownCall.status == .failed && thrownCall.result?.success == false)
        #expect(unknownCall.status == .failed && unknownCall.result?.message.contains("missing") == true)
    }

    @Test("Without a label from the tool the call is titled by its name")
    func titleFallsBackToName() async throws {
        let assistant = try await run(
            MockTool(id: "t", name: "measure", description: "d"),
            call: ToolCall(id: "c1", name: "measure", arguments: [:]))

        let stored = try #require(assistant.messages.compactMap(\.toolCalls).first?.first)
        #expect(stored.summary == nil)
        #expect(stored.title == "measure")
    }

    @Test("A call shows as running while its tool executes")
    func runningWhileExecuting() async throws {
        let provider = MockLLMProvider()
        await provider.queueToolCallResponse(content: nil, toolCalls: [ToolCall(id: "c1", name: "add_box", arguments: [:])])
        await provider.queueTextResponse("Done")
        let assistant = Assistant(
            provider: provider, tools: [Labelled(result: .success("ok"), pause: .milliseconds(200))],
            contextProvider: { MockContext() })

        let task = Task { try await assistant.send("go") }
        var status: ToolCall.Status?
        for _ in 0..<200 where status != .executing {
            try await Task.sleep(for: .milliseconds(5))
            status = assistant.messages.compactMap(\.toolCalls).first?.first?.status
        }
        try await task.value

        #expect(status == .executing)
    }

    @Test("The raw content sent back to the API is untouched by the stored result")
    func rawContentUnchanged() async throws {
        let raw: [JSONValue] = [["type": "tool_use", "id": "c1", "name": "add_box", "input": [:]]]
        let provider = MockLLMProvider()
        await provider.queueResponse(
            LLMResponse(
                content: nil, toolCalls: [ToolCall(id: "c1", name: "add_box", arguments: [:])], stopReason: .toolUse,
                rawContent: raw))
        await provider.queueTextResponse("Done")
        let assistant = Assistant(
            provider: provider, tools: [Labelled(result: .success("ok"))], contextProvider: { MockContext() })
        try await assistant.send("go")

        #expect(assistant.messages.first { $0.role == .assistant }?.rawContent == raw)
    }

    @Test("A tool_use block that starts streaming is shown by name until the call runs")
    func writingToolShown() async throws {
        let provider = GatedStreamingProvider(
            [.event(.toolUseStarted(name: "add_sketch")), .gate],
            response: LLMResponse(
                content: nil, toolCalls: [ToolCall(id: "c1", name: "add_sketch", arguments: [:])], stopReason: .toolUse))
        let assistant = Assistant(
            provider: provider, tools: [MockTool(id: "add_sketch", name: "add_sketch", description: "d")],
            contextProvider: { MockContext() })

        let task = Task { try await assistant.send("go") }
        var shown: String?
        for _ in 0..<200 where shown == nil {
            try await Task.sleep(for: .milliseconds(5))
            shown = assistant.streamingReply?.writingTool
        }
        assistant.stop()
        await provider.release()
        try await task.value

        #expect(shown == "add_sketch")
    }
    @Test("Text or thinking after a tool_use block replaces the writing indicator")
    func writingToolClearedByLaterOutput() async throws {
        let provider = GatedStreamingProvider(
            [.event(.toolUseStarted(name: "add_sketch")), .event(.text("Next.")), .gate],
            response: LLMResponse(content: "Next.", toolCalls: nil, stopReason: .endTurn))
        let assistant = Assistant(provider: provider, tools: [], contextProvider: { MockContext() })

        let task = Task { try await assistant.send("go") }
        var reply: StreamingReply?
        for _ in 0..<200 where reply?.text != "Next." {
            try await Task.sleep(for: .milliseconds(5))
            reply = assistant.streamingReply
        }
        assistant.stop()
        await provider.release()
        try await task.value

        #expect(reply?.text == "Next.")
        #expect(reply?.writingTool == nil)
    }
}
