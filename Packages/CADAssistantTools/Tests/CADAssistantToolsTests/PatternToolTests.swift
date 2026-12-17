import CADModel
import Foundation
import SwiftUIAssistant
import Testing

@testable import CADAssistantTools

@MainActor
@Suite("Pattern and mirror through the feature tools")
struct PatternToolTests {
    private func harnessWithBase() async throws -> Harness {
        let harness = Harness()
        _ = try await harness.call(
            "add_feature", ["name": "Base", "type": "box", "width": 10, "depth": 10, "height": 10])
        return harness
    }

    @Test("A linear pattern steps the copies along the direction, and the listing shows it")
    func linear() async throws {
        let harness = try await harnessWithBase()

        let result = try await harness.call(
            "add_feature",
            ["type": "pattern", "body": "Body1", "direction": ["x": 1], "spacing": 20, "count": 3])

        #expect(result.success)
        #expect(
            harness.document.parts[0].features[1].kind
                == .pattern(
                    PatternFeature(
                        body: "Body1", layout: .linear(direction: Vector3(1, 0, 0), spacing: 20), count: 3)))
        #expect(result.message.contains("+ Pattern1  pattern Body1 ×3 along (1, 0, 0) every 20 → Body1  ok"))
        #expect(result.message.contains("volume 3000"))
    }

    @Test("A circular pattern turns about Z through the origin by default")
    func circular() async throws {
        let harness = try await harnessWithBase()

        let result = try await harness.call(
            "add_feature", ["type": "pattern", "layout": "circular", "body": "Body1", "count": 6, "origin": ["x": 5]])

        #expect(result.success)
        #expect(
            harness.document.parts[0].features[1].kind
                == .pattern(
                    PatternFeature(
                        body: "Body1", layout: .circular(origin: Vector3(5), axis: Vector3(0, 0, 1), angle: 360),
                        count: 6)))
        #expect(result.message.contains("pattern Body1 ×6 over 360° about (0, 0, 1) through (5, 0, 0) → Body1  ok"))
    }

    @Test("A mirror goes across a base plane or a face, and an edit can switch between them")
    func mirror() async throws {
        let harness = try await harnessWithBase()

        let added = try await harness.call(
            "add_feature", ["name": "Twin", "type": "mirror", "body": "Body1", "plane": "yz"])
        let edited = try await harness.call(
            "edit_feature", ["feature": "Twin", "face": "Base.top", "offset": 2])

        #expect(added.message.contains("+ Twin  mirror Body1 across YZ → Body1  ok"))
        #expect(edited.success)
        #expect(
            harness.document.parts[0].features[1].kind
                == .mirror(
                    MirrorFeature(body: "Body1", plane: .face(body: "Body1", face: .name("Base.top"), offset: 2))))
    }

    @Test("An edit to part of a circular pattern's origin keeps the other coordinates")
    func partialOriginEdit() async throws {
        let harness = try await harnessWithBase()
        _ = try await harness.call(
            "add_feature",
            ["name": "Ring", "type": "pattern", "layout": "circular", "body": "Body1", "count": 4,
             "origin": ["x": 5, "y": 7]])

        let edited = try await harness.call("edit_feature", ["feature": "Ring", "origin": ["y": 9]])

        #expect(edited.success)
        #expect(
            harness.document.parts[0].features[1].kind
                == .pattern(
                    PatternFeature(
                        body: "Body1", layout: .circular(origin: Vector3(5, 9), axis: Vector3(0, 0, 1), angle: 360),
                        count: 4)))
    }

    @Test("Missing and misplaced pattern and mirror arguments are refused")
    func refusals() async throws {
        let harness = try await harnessWithBase()

        #expect(
            try await harness.refused("add_feature", ["type": "pattern", "body": "Body1", "spacing": 5, "count": 2])
                == "A linear pattern needs 'direction', the way the copies step, such as {\"x\": 1}.")
        #expect(
            try await harness.refused(
                "add_feature", ["type": "pattern", "body": "Body1", "direction": ["x": 1], "spacing": 5])
                == "A pattern needs 'count', how many there are with the original, at least 2.")
        #expect(
            try await harness.refused(
                "add_feature",
                ["type": "pattern", "layout": "circular", "body": "Body1", "count": 4, "spacing": 5])
                == "A circular pattern does not take 'spacing'.")
        #expect(
            try await harness.refused("add_feature", ["type": "mirror", "body": "Body1"])
                == "A mirror needs 'plane' (XY, XZ, YZ) or 'face', a planar face name.")
        #expect(
            try await harness.refused(
                "add_feature", ["type": "mirror", "body": "Body1", "plane": "XY", "referenceBody": "Body1"])
                == "A mirror across a base plane does not take 'referenceBody'.")
        #expect(
            try await harness.refused("add_feature", ["type": "mirror", "body": "Body1", "plane": "XW"])
                == "'plane' is one of XY, XZ, YZ, not 'XW'.")
        #expect(
            try await harness.refused(
                "add_feature", ["type": "box", "width": 1, "depth": 1, "height": 1, "plane": "XY"])
                == "A box does not take 'plane'.")
    }

    @Test("An expression in a pattern that would not evaluate is refused")
    func badExpression() async throws {
        let harness = try await harnessWithBase()

        let message = try await harness.refused(
            "add_feature", ["type": "pattern", "body": "Body1", "direction": ["x": 1], "spacing": "pitch", "count": 2])

        #expect(message?.contains("spacing") == true)
    }
}
