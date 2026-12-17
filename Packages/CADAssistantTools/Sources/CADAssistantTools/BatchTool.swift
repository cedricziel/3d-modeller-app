import CADModel
import Foundation
import SwiftUIAssistant

public struct BatchTool: AssistantTool {
    let session: CADSession
    let writes: [any AssistantTool]

    public init(session: CADSession) {
        self.session = session
        writes = CADTools.writes(session: session)
    }

    public let name = "batch"

    public let description = """
        Runs several write tools in order as one edit: one undo step and one rebuild. Each operation names a write \
        tool and its arguments, exactly as when calling that tool; lengths are in mm, angles in degrees. Later \
        operations see what earlier ones made. If any operation fails, nothing is changed and the error names it. \
        Returns what each operation did, then one report of statuses, bodies and listing changes. Load the batch \
        skill before the first use.
        """

    public var parameters: [ToolParameter] {
        [
            .custom(
                "operations",
                description: "The writes to run, in order.",
                required: true,
                schema: [
                    "type": "array",
                    "minItems": 1,
                    "items": [
                        "type": "object",
                        "properties": [
                            "tool": ["type": "string", "enum": .array(writes.map { .string($0.name) })],
                            "arguments": ["type": "object", "description": "The tool's arguments."],
                        ],
                        "required": ["tool", "arguments"],
                    ],
                ])
        ]
    }

    public func execute(arguments: [String: JSONValue]) async throws -> ToolExecutionResult {
        guard case .array(let items)? = arguments["operations"], !items.isEmpty else {
            return .failure("Give 'operations': a list of at least one {tool, arguments}.")
        }
        var operations: [(tool: any AssistantTool, arguments: [String: JSONValue])] = []
        for (index, item) in items.enumerated() {
            guard case .object(let operation) = item, case .string(let name)? = operation["tool"] else {
                return .failure("Operation \(index + 1) needs 'tool' and 'arguments'.")
            }
            guard let tool = writes.first(where: { $0.name == name }) else {
                return .failure(
                    "Operation \(index + 1): \(name) cannot be batched; only write tools can: "
                        + writes.map(\.name).joined(separator: ", ") + ".")
            }
            guard case .object(let toolArguments)? = operation["arguments"] ?? .object([:]) else {
                return .failure("Operation \(index + 1): 'arguments' must be an object.")
            }
            operations.append((tool, toolArguments))
        }
        return await session.batch(operations)
    }

    public func summary(arguments: [String: JSONValue]) -> String? {
        guard case .array(let operations)? = arguments["operations"] else { return "Batch" }
        return "Batch · \(ToolLabel.count(operations.count, "edit"))"
    }
}

/// The edits of a running batch: the document they produce and what `write` would have reported for each.
struct StagedBatch {
    var document: CADDocument
    var focuses: [WriteFocus] = []
    var notes: [String] = []
}

extension CADSession {
    /// Runs `operations` against a staged copy of the document, then commits it as one edit, or nothing if any
    /// operation fails.
    func batch(_ operations: [(tool: any AssistantTool, arguments: [String: JSONValue])]) async
        -> ToolExecutionResult
    {
        var beforeResult = await currentResult()
        if !isResultCurrent { beforeResult = nil }
        let before = document
        staged = StagedBatch(document: before)
        defer { staged = nil }
        for (index, operation) in operations.enumerated() {
            let result: ToolExecutionResult
            do {
                result = try await operation.tool.execute(arguments: operation.arguments)
            } catch {
                result = .failure(error.localizedDescription)
            }
            guard result.success else {
                return .failure(
                    "Operation \(index + 1) (\(operation.tool.name)) failed, so nothing was changed: \(result.message)")
            }
        }
        guard let batch = staged, document == before else {
            return .failure("The model changed while the batch ran, so nothing was changed.")
        }
        staged = nil
        let summary = batch.focuses.map(\.summary).joined(separator: "\n")
        guard batch.document != before else { return .success("\(summary)\nNothing changed.") }
        let first = batch.focuses[0].actionName
        let actionName = batch.focuses.count == 1 ? first : "\(first) and \(batch.focuses.count - 1) more"
        let afterResult = await apply(batch.document, actionName: actionName)
        let last = batch.focuses.last
        let report = WriteReport(
            summary: summary, focus: last?.feature, instanceFocus: last?.instance, jointFocus: last?.joint,
            notes: batch.notes, referenceNotes: batch.focuses.flatMap(\.referenceNotes),
            before: before, beforeResult: beforeResult,
            after: batch.document, afterResult: afterResult)
        return .success(report.render())
    }

    /// One write of a batch: validated like a commit, but kept in `staged` instead of committed.
    func stage(_ change: (inout CADDocument) throws(ToolError) -> WriteFocus, onto batch: StagedBatch)
        -> ToolExecutionResult
    {
        var batch = batch
        var after = batch.document
        do throws(ToolError) {
            let focus = try change(&after)
            batch.notes += try BodyReferenceRepair.apply(from: batch.document, to: &after)
            try ExpressionAudit.check(before: batch.document, after: after)
            batch.focuses.append(focus)
        } catch {
            return .failure(error.description)
        }
        batch.document = after
        staged = batch
        return .success(batch.focuses.last?.summary ?? "")
    }
}
