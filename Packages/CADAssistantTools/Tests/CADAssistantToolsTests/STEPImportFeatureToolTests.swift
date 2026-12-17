import CADModel
import Foundation
import SwiftUIAssistant
import Testing

@testable import CADAssistantTools

@MainActor
@Suite("STEP import features in the tools")
struct STEPImportFeatureToolTests {
    private let data = Data("cube 10".utf8)

    private func harness() -> Harness {
        Harness(
            CADDocument(parts: [
                Part(
                    name: "Plate",
                    features: [
                        Fixtures.box("Base", 40, 40, 5),
                        Feature(
                            name: "Import1", kind: .stepImport(STEPImportFeature(fileName: "cube.step", data: data))),
                    ])
            ]))
    }

    @Test("The listing names the file, the placement and the body")
    func listing() async throws {
        let harness = harness()
        _ = try await harness.session.rebuild()

        let listing = DocumentListing.render(harness.document, result: harness.session.result)

        #expect(listing.contains(#"Import1  STEP import "cube.step" at origin → Body2  ok"#))
    }

    @Test("edit_feature moves an import and joins it into a body, keeping its data")
    func edit() async throws {
        let harness = harness()

        let result = try await harness.call(
            "edit_feature",
            ["feature": "Import1", "placement": ["translation": ["z": 5]], "operation": "join", "body": "Body1"])

        #expect(result.success)
        #expect(
            harness.document.parts[0].features[1].kind
                == .stepImport(
                    STEPImportFeature(
                        fileName: "cube.step", data: data, placement: Placement(translation: Vector3(0, 0, 5)),
                        operation: .join("Body1"))))
        #expect(result.message.contains(#"+ Import1  STEP import "cube.step" at (0, 0, 5), join Body1 → Body1"#))
    }

    @Test("edit_feature refuses dimensions on an import")
    func refusesDimensions() async throws {
        let refusal = try await harness().refused("edit_feature", ["feature": "Import1", "width": 3])

        #expect(refusal?.contains("A STEP import does not take 'width'") == true)
    }
}
