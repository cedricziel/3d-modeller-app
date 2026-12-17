import Foundation
import Testing

@testable import SwiftUIAssistant

@Suite("Tool call rows")
@MainActor
struct ToolCallRowTests {
    @Test("Arguments are shown as pretty JSON with sorted keys")
    func prettyArguments() {
        let call = ToolCall(
            id: "1", name: "add_feature", arguments: ["type": "hole", "depth": 4, "centers": [[1, 2]]])

        #expect(
            call.prettyArguments
                == """
                {
                  "centers" : [
                    [
                      1,
                      2
                    ]
                  ],
                  "depth" : 4,
                  "type" : "hole"
                }
                """)
        #expect(ToolCall(id: "2", name: "measure", arguments: [:]).prettyArguments == "{}")
    }

    @Test("Durations read as milliseconds, seconds or minutes")
    func durationText() {
        #expect(ToolExecutionView.durationText(0.34) == "340 ms")
        #expect(ToolExecutionView.durationText(0.0004) == "<1 ms")
        #expect(ToolExecutionView.durationText(1.24) == "1.2 s")
        #expect(ToolExecutionView.durationText(65) == "1 min 5 s")
    }

    @Test("A tool the model is still writing shows by name instead of the typing dots")
    func writingIndicator() {
        let reply = StreamingReply(writingTool: "add_sketch")

        #expect(MessageListView.indicator(isProcessing: true, reply: reply) == .writing("add_sketch"))
        #expect(MessageListView.indicator(isProcessing: false, reply: reply) == .none)
    }

    @Test("Tool result messages are left out of the list because the call rows show them")
    func hidesToolResults() {
        let messages: [Message] = [
            .user("go"), .assistant("On it"), .toolResult(toolCallId: "c1", content: "Success: done"),
        ]

        #expect(MessageListView.visible(messages).map(\.role) == [.user, .assistant])
    }
}
