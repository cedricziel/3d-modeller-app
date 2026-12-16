import CADModel
import Foundation
import SwiftUIAssistant
import Testing

@testable import CADAssistantTools

@MainActor
@Suite("Rotation axis arguments")
struct RotationAxisArgumentTests {
    private func placement(_ harness: Harness, feature index: Int = 0) -> Placement? {
        guard case .primitive(let primitive) = harness.document.parts[0].features[index].kind else { return nil }
        return primitive.placement
    }

    @Test("An axis given in part is that axis: missing components are 0, and an edit replaces the whole axis")
    func partialAxis() async throws {
        let harness = Harness(Fixtures.plateParametersOnly())

        _ = try await harness.call(
            "add_feature",
            [
                "name": "Peg", "type": "cylinder", "radius": 2, "height": 10,
                "placement": ["rotationAxis": ["x": 1], "rotationDegrees": 90],
            ])
        #expect(placement(harness)?.rotationAxis == Vector3(1, 0, 0))

        _ = try await harness.call("edit_feature", ["feature": "Peg", "placement": ["rotationAxis": ["y": 1]]])
        #expect(placement(harness)?.rotationAxis == Vector3(0, 1, 0))
        #expect(placement(harness)?.rotationDegrees == 90)
    }

    @Test("An instance's axis given in part replaces the whole axis")
    func instanceAxis() async throws {
        let harness = Harness(Fixtures.plateParametersOnly())
        _ = try await harness.call("add_feature", ["type": "box", "width": 10, "depth": 10, "height": 10])
        _ = try await harness.call("add_instance", ["part": "Plate", "name": "A"])

        _ = try await harness.call(
            "edit_instance", ["instance": "A", "placement": ["rotationAxis": ["x": 1], "rotationDegrees": 90]])

        #expect(harness.document.instances.first?.placement.rotationAxis == Vector3(1, 0, 0))
    }

    @Test("A zero rotation axis is refused")
    func zeroAxis() async throws {
        let harness = Harness(Fixtures.plateParametersOnly())

        let refusal = try await harness.refused(
            "add_feature",
            [
                "type": "box", "width": 1, "depth": 1, "height": 1,
                "placement": ["rotationAxis": ["x": 0, "y": 0, "z": 0], "rotationDegrees": 90],
            ])

        #expect(refusal == "'placement.rotationAxis' must not be zero.")
    }
}
