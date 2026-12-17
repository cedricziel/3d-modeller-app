import Foundation

/// Represents a tool invocation requested by the LLM
public struct ToolCall: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let arguments: [String: JSONValue]
    public var status: Status
    public var result: ToolExecutionResult?
    /// The tool's plain-language label for this call, when it has one
    public var summary: String?
    /// Seconds the tool took to run, once it has finished
    public var duration: TimeInterval?

    /// What to show for the call: its label, or the tool's name
    public var title: String { summary ?? name }

    /// The arguments as indented JSON with sorted keys
    public var prettyArguments: String {
        guard !arguments.isEmpty else { return "{}" }
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? JSONSerialization.data(withJSONObject: arguments.toAnyDict, options: options) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// The execution status of the tool call
    public enum Status: String, Sendable, Equatable {
        case pending
        case executing
        case completed
        case failed
    }

    public init(
        id: String,
        name: String,
        arguments: [String: JSONValue],
        status: Status = .pending,
        result: ToolExecutionResult? = nil,
        summary: String? = nil,
        duration: TimeInterval? = nil
    ) {
        self.id = id
        self.name = name
        self.arguments = arguments
        self.status = status
        self.result = result
        self.summary = summary
        self.duration = duration
    }
}
