import CADModel
import Foundation
import SwiftUIAssistant
import Testing

@testable import CADAssistantTools

@MainActor
@Suite("Holes through the feature tools")
struct HoleToolTests {
    private func harnessWithPlate() async throws -> Harness {
        let harness = Harness()
        _ = try await harness.call(
            "add_feature", ["name": "Base", "type": "box", "width": 60, "depth": 40, "height": 10])
        return harness
    }

    @Test("A counterbored hole takes points as objects or pairs, and the listing shows it")
    func addCounterbore() async throws {
        let harness = try await harnessWithPlate()

        let result = try await harness.call(
            "add_feature",
            [
                "name": "Mount", "type": "hole", "body": "Body1", "face": "Base.top",
                "positions": [["x": 10, "y": 10], [50, "40 / 2"]], "diameter": 6, "depth": 8,
                "head": ["kind": "counterbore", "diameter": 10, "depth": 3],
            ])

        #expect(result.success)
        #expect(
            harness.document.parts[0].features[1].kind
                == .hole(
                    HoleFeature(
                        body: "Body1", face: .name("Base.top"),
                        positions: [HolePosition(10, 10), HolePosition(50, "40 / 2")], diameter: 6, depth: 8, head: .counterbore(diameter: 10, depth: 3))))
        #expect(
            result.message.contains(
                "+ Mount  hole ⌀6 depth 8 into Base.top of Body1 at (10, 10), (50, (40 / 2)), "
                    + "counterbore ⌀10 depth 3 → Body1"))
    }

    @Test("A hole without a depth goes through, and an edit can turn a blind hole into a through hole")
    func throughAndEdit() async throws {
        let harness = try await harnessWithPlate()
        _ = try await harness.call(
            "add_feature",
            ["name": "Pin", "type": "hole", "body": "Body1", "face": "Base.top", "positions": [[30, 20]],
             "diameter": 4, "depth": 5])

        let edited = try await harness.call("edit_feature", ["feature": "Pin", "extent": "throughAll"])
        let deepened = try await harness.call("edit_feature", ["feature": "Pin", "depth": 7])

        #expect(edited.success)
        #expect(edited.message.contains("hole ⌀4 through into Base.top"))
        #expect(deepened.message.contains("hole ⌀4 depth 7 into Base.top"))
    }

    @Test("Missing and misplaced hole arguments are refused")
    func refusals() async throws {
        let harness = try await harnessWithPlate()
        let base: [String: JSONValue] = [
            "type": "hole", "body": "Body1", "face": "Base.top", "positions": [[1, 1]], "diameter": 3,
        ]
        func with(_ changes: [String: JSONValue?]) -> [String: JSONValue] {
            var arguments = base
            for (key, value) in changes { arguments[key] = value }
            return arguments
        }

        #expect(
            try await harness.refused("add_feature", with(["positions": nil]))
                == "A hole needs 'positions', a non-empty list of points in the face's plane.")
        #expect(
            try await harness.refused("add_feature", with(["diameter": nil]))
                == "A hole needs 'diameter' in mm.")
        #expect(
            try await harness.refused("add_feature", with(["head": ["kind": "counterbore", "diameter": 6]]))
                == "A counterbore head needs 'diameter' and 'depth' in mm.")
        #expect(
            try await harness.refused("add_feature", with(["depth": 4, "extent": "throughAll"]))
                == "A hole takes 'depth' or extent throughAll, not both.")
        #expect(
            try await harness.refused("add_feature", with(["radius": 2]))
                == "A hole does not take 'radius'.")
        #expect(
            try await harness.refused(
                "add_feature", ["type": "box", "width": 1, "depth": 1, "height": 1, "positions": [[0, 0]]])
                == "A box does not take 'positions'.")
    }
}
