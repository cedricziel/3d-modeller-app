import CADModel
import Foundation
import SwiftUIAssistant
import Testing

@testable import CADAssistantTools

@MainActor
@Suite("batch")
struct BatchToolTests {
    private func operation(_ tool: String, _ arguments: [String: JSONValue]) -> JSONValue {
        ["tool": .string(tool), "arguments": .object(arguments)]
    }

    @Test("Several writes become one commit; later operations see what earlier ones made")
    func oneCommit() async throws {
        let harness = Harness(Fixtures.plateParametersOnly())

        let result = try await harness.call(
            "batch",
            [
                "operations": [
                    operation("add_feature", ["name": "Base", "type": "box", "width": 60, "depth": 40, "height": 10]),
                    operation(
                        "add_feature",
                        [
                            "name": "Hole", "type": "cylinder", "radius": 5, "height": 10, "operation": "cut",
                            "body": "Body1",
                        ]),
                    operation("edit_feature", ["feature": "Base", "width": 80]),
                ]
            ])

        #expect(result.success, "\(result.message)")
        #expect(harness.commits == ["Add Base and 2 more"])
        #expect(harness.features() == ["Base", "Hole"])
        #expect(result.message.hasPrefix("Added Base to part Plate\nAdded Hole to part Plate\nEdited Base\n"))
        #expect(result.message.contains("+ Hole  cylinder r=5 h=10 at origin, cut Body1 → Body1  ok"))
    }

    @Test("A failing operation leaves the document and the undo history untouched, and says which one failed")
    func atomic() async throws {
        let harness = Harness(Fixtures.plateParametersOnly())

        let message = try await harness.refused(
            "batch",
            [
                "operations": [
                    operation("add_feature", ["name": "Base", "type": "box", "width": 60, "depth": 40, "height": 10]),
                    operation("edit_feature", ["feature": "Missing", "width": 80]),
                ]
            ])

        let refusal = try #require(message)
        #expect(refusal.hasPrefix("Operation 2 (edit_feature) failed, so nothing was changed:"))
        #expect(harness.features().isEmpty)
    }

    @Test("Only write tools may be batched, and at least one operation is needed")
    func refusesOthers() async throws {
        let harness = Harness(Fixtures.plateParametersOnly())

        let render = try await harness.refused("batch", ["operations": [operation("render_views", [:])]])
        let nested = try await harness.refused("batch", ["operations": [operation("batch", ["operations": []])]])
        let empty = try await harness.refused("batch", ["operations": []])

        #expect(render?.contains("render_views cannot be batched") == true)
        #expect(nested?.contains("batch cannot be batched") == true)
        #expect(empty != nil)
    }

    @Test("A batch that changes nothing commits nothing")
    func noChange() async throws {
        let harness = Harness(Fixtures.plateParametersOnly())
        _ = try await harness.call("add_feature", ["name": "Base", "type": "box", "width": 60, "depth": 40, "height": 10])

        let result = try await harness.call(
            "batch", ["operations": [operation("edit_feature", ["feature": "Base", "width": 60])]])

        #expect(result.success)
        #expect(harness.commits == ["Add Base"])
    }
}
