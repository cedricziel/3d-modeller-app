@testable import _D_Modeller
import AppKit
import CADModel
import CADModelKernel
import RealityKit
import Testing

@Suite("Imported colour display")
@MainActor
struct ImportedColorDisplayTests {
    private let engine = RebuildEngine(kernel: OCCTGeometryKernel())

    private func box(_ name: String, at x: Double) -> Part {
        Part(
            name: name,
            features: [
                Feature(
                    name: "Box",
                    kind: .primitive(
                        PrimitiveFeature(
                            .box(width: 10, depth: 10, height: 10),
                            placement: Placement(translation: Vector3(.number(x), 0, 0)))))
            ])
    }

    /// Two parts exported to STEP, then imported into a document of its own.
    private func importedDocument() async throws -> CADDocument {
        let model = try await engine.build(CADDocument(parts: [box("First", at: 0), box("Second", at: 20)]))
        let url = FileManager.default.temporaryDirectory.appending(path: "viewport-colours-\(UUID().uuidString).step")
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try model.geometry.export(.document, of: model.result, as: .step, to: url)
        let data = try Data(contentsOf: url)
        return CADDocument(parts: [
            Part(
                name: "Imported",
                features: [
                    Feature(name: "Import1", kind: .stepImport(STEPImportFeature(fileName: "two.step", data: data)))
                ])
        ])
    }

    private func tint(_ material: any RealityKit.Material) -> SIMD3<Int>? {
        guard let material = material as? SimpleMaterial, let tint = material.color.tint.usingColorSpace(.sRGB)
        else { return nil }
        return SIMD3(
            Int((tint.redComponent * 255).rounded()), Int((tint.greenComponent * 255).rounded()),
            Int((tint.blueComponent * 255).rounded()))
    }

    @Test("A mesh with colour runs assigns each triangle the material of its run")
    func descriptorMaterials() throws {
        let mesh = BodyMesh(
            positions: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(1, 1, 0)],
            normals: Array(repeating: SIMD3(0, 0, 1), count: 4),
            indices: [0, 1, 2, 1, 3, 2, 0, 2, 3],
            colorRuns: [.init(color: SIMD3(1, 0, 0), firstTriangle: 1, triangleCount: 2)])

        guard case .perFace(let materials) = mesh.meshDescriptor.materials else {
            Issue.record("expected per-face materials")
            return
        }

        #expect(materials == [0, 1, 1])
    }

    @Test("A mesh without colour runs has no per-face materials")
    func plainDescriptor() {
        let mesh = BodyMesh(positions: [SIMD3(0, 0, 0)], normals: [SIMD3(0, 0, 1)], indices: [0, 0, 0])

        if case .perFace = mesh.meshDescriptor.materials { Issue.record("expected one material for all faces") }
    }

    @Test("An imported body is drawn in its stored colours, one material per colour after the body's own")
    func importedBodyColours() async throws {
        let result = try await engine.rebuild(importedDocument())
        let scene = ViewportScene()

        scene.show(result)
        let materials = try #require(scene.bodyEntities.first?.model?.materials)
        let stored = Set(try #require(result.parts.first?.bodies.first?.mesh).colorRuns.map(\.color))

        #expect(scene.bodyEntities.count == 1)
        #expect(materials.count == 3)
        #expect(stored.count == 2)
        #expect(Set(materials.dropFirst().compactMap(tint)).count == 2)
        let parts = try #require(scene.bodyEntities.first?.model?.mesh.contents.models.first?.parts)
        #expect(parts.map(\.materialIndex).sorted() == [1, 2])
    }

    @Test("A body without stored colours keeps its single material")
    func plainBody() async throws {
        let result = try await engine.rebuild(CADDocument(parts: [box("Plain", at: 0)]))
        let scene = ViewportScene()

        scene.show(result)

        #expect(scene.bodyEntities.first?.model?.materials.count == 1)
    }
}
