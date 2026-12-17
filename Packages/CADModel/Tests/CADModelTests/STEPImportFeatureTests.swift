import Foundation
import Testing

@testable import CADModel

@Suite("STEP import features")
struct STEPImportFeatureTests {
    private let data = Data("volume 42".utf8)

    private func part(_ features: [(String, FeatureKind)]) -> CADDocument {
        CADDocument(parts: [Part(name: "P", features: features.map { Feature(name: $0.0, kind: $0.1) })])
    }

    @Test("An import round-trips through JSON with its data as base64")
    func coding() throws {
        let kind = FeatureKind.stepImport(
            STEPImportFeature(
                fileName: "bracket.step", data: data, placement: Placement(translation: Vector3(0, 0, "h")),
                operation: .join("Body1")))
        let document = part([("Import1", kind)])
        let json = try document.jsonData()
        let text = String(decoding: json, as: UTF8.self)

        #expect(try CADDocument(json: json) == document)
        #expect(text.contains(#""type" : "stepImport""#))
        #expect(text.contains(#""data" : "\#(data.base64EncodedString())""#))
    }

    @Test("An import defaults to a new body at the origin")
    func defaults() throws {
        let json = #"{"type": "stepImport", "fileName": "a.step", "data": "\#(data.base64EncodedString())"}"#
        let kind = try JSONDecoder().decode(FeatureKind.self, from: Data(json.utf8))

        #expect(kind == .stepImport(STEPImportFeature(fileName: "a.step", data: data)))
    }

    @Test("An import makes a new body or joins one, placed as the feature says")
    func rebuild() async throws {
        let kernel = FakeKernel()
        let document = part([
            ("Box1", .primitive(PrimitiveFeature(.box(width: 1, depth: 2, height: 3)))),
            ("Import1", .stepImport(STEPImportFeature(fileName: "a.step", data: data))),
            (
                "Import2",
                .stepImport(
                    STEPImportFeature(
                        fileName: "a.step", data: data, placement: Placement(translation: Vector3(5, 0, 0)),
                        operation: .join("Body1")))
            ),
        ])

        let result = try await RebuildEngine(kernel: kernel).rebuild(document)
        let part = try #require(result.parts.first)

        #expect(part.features.map(\.status) == [.ok, .ok, .ok])
        #expect(part.features.map(\.body) == ["Body1", "Body2", "Body1"])
        #expect(part.bodies.map(\.name) == ["Body1", "Body2"])
        #expect(part.bodies.map { $0.metrics?.volume } == [48, 42])
        #expect(kernel.calls.contains("import 9 bytes @(5,0,0) 0°(0,0,1) as Import2"))
    }

    @Test("Data the kernel cannot read fails the import and skips what uses its body")
    func badData() async throws {
        let document = part([
            ("Import1", .stepImport(STEPImportFeature(fileName: "junk.step", data: Data("junk".utf8)))),
            ("Move", .transform(TransformFeature(body: "Body1", placement: Placement(translation: Vector3(1, 0, 0))))),
        ])

        let result = try await RebuildEngine(kernel: FakeKernel()).rebuild(document)
        let statuses = try #require(result.parts.first).features.map(\.status)

        #expect(statuses == [.failed(.kernel("not STEP data")), .skipped(dependsOn: "Import1")])
    }

    @Test("An import reads its target body, and the reference follows a rename")
    func bodyReferences() {
        var kind = FeatureKind.stepImport(STEPImportFeature(fileName: "a.step", data: data, operation: .cut("Body2")))

        #expect(kind.bodyReferences == ["Body2"])
        kind.renameBodyReferences { $0 == "Body2" ? "Body3" : $0 }
        #expect(kind.bodyReferences == ["Body3"])
        #expect(FeatureKind.stepImport(STEPImportFeature(fileName: "a.step", data: data)).bodyReferences.isEmpty)
    }
}
