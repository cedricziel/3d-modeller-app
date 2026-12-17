import CADModel
import CADModelKernel
import Foundation
import Testing
import simd

@Suite("STEP import through Open CASCADE")
struct STEPImportIntegrationTests {
    let engine = RebuildEngine(kernel: OCCTGeometryKernel())

    private func exportedBox() async throws -> Data {
        let document = CADDocument(parts: [
            Part(
                name: "Block",
                features: [
                    Feature(
                        name: "Box",
                        kind: .primitive(
                            PrimitiveFeature(
                                .box(width: 60, depth: 40, height: 10),
                                placement: Placement(translation: Vector3(5, 5, 0)))))
                ])
        ])
        let model = try await engine.build(document)
        let folder = FileManager.default.temporaryDirectory.appending(path: "cadmodel-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "block.step")
        _ = try model.geometry.export(.document, of: model.result, as: .step, to: url)
        return try Data(contentsOf: url)
    }

    private func importing(_ data: Data, placement: Placement = .identity) -> CADDocument {
        CADDocument(parts: [
            Part(
                name: "Imported",
                features: [
                    Feature(
                        name: "Import1",
                        kind: .stepImport(STEPImportFeature(fileName: "block.step", data: data, placement: placement)))
                ])
        ])
    }

    @Test("An exported box imports with the same volume and bounds, its faces named in file order")
    func roundTrip() async throws {
        let result = try await engine.rebuild(importing(try await exportedBox()))
        let part = try #require(result.parts.first)
        let body = try #require(part.bodies.first)
        let metrics = try #require(body.metrics)

        #expect(part.features.map(\.status) == [.ok])
        #expect(abs((metrics.volume ?? 0) - 24000) < 1e-6)
        #expect(simd_distance(metrics.boundsMin, SIMD3(5, 5, 0)) < 1e-6)
        #expect(simd_distance(metrics.boundsMax, SIMD3(65, 45, 10)) < 1e-6)
        #expect(body.topology?.faces.map(\.names.first) == (0..<6).map { "Import1.face[\($0)]" })
    }

    @Test("The placement moves the imported body")
    func placed() async throws {
        let document = importing(
            try await exportedBox(), placement: Placement(translation: Vector3(0, 0, 100)))

        let metrics = try #require(try await engine.rebuild(document).parts.first?.bodies.first?.metrics)

        #expect(simd_distance(metrics.boundsMin, SIMD3(5, 5, 100)) < 1e-6)
    }

    @Test("Corrupt data fails the import without stopping the rebuild")
    func corrupt() async throws {
        let data = try await exportedBox()

        let result = try await engine.rebuild(importing(data.prefix(data.count / 3)))
        let part = try #require(result.parts.first)

        guard case .failed = part.features.first?.status else {
            Issue.record("expected a failed import, got \(String(describing: part.features.first?.status))")
            return
        }
        #expect(part.bodies.isEmpty)
    }
}
