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

    @Test("A coloured export imports with each part's colour on its faces, topology and mesh")
    func coloursSurvive() async throws {
        func part(_ name: String, at translation: Vector3) -> Part {
            Part(
                name: name,
                features: [
                    Feature(
                        name: "Box",
                        kind: .primitive(
                            PrimitiveFeature(
                                .box(width: 10, depth: 10, height: 10),
                                placement: Placement(translation: translation))))
                ])
        }
        let model = try await engine.build(CADDocument(parts: [part("First", at: Vector3(0, 0, 0)), part("Second", at: Vector3(20, 0, 0))]))
        let folder = FileManager.default.temporaryDirectory.appending(path: "cadmodel-colours-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "two.step")
        _ = try model.geometry.export(.document, of: model.result, as: .step, to: url)

        let result = try await engine.rebuild(importing(try Data(contentsOf: url)))
        let body = try #require(result.parts.first?.bodies.first)
        let colours = try #require(body.topology?.faces.map(\.color))
        let mesh = try #require(body.mesh)

        #expect(colours.count == 12)
        #expect(colours.allSatisfy { $0 != nil })
        #expect(Set(colours.compactMap { $0.map { [$0.x, $0.y, $0.z] } }).count == 2)
        #expect(mesh.colorRuns.count == 2)
        #expect(mesh.colorRuns.reduce(0) { $0 + $1.triangleCount } == mesh.triangleCount)
    }

    @Test("Exporting an imported body keeps its face colours in STEP and in 3MF")
    func coloursSurviveReExport() async throws {
        func part(_ name: String, at translation: Vector3) -> Part {
            Part(
                name: name,
                features: [
                    Feature(
                        name: "Box",
                        kind: .primitive(
                            PrimitiveFeature(
                                .box(width: 10, depth: 10, height: 10),
                                placement: Placement(translation: translation))))
                ])
        }
        let source = try await engine.build(
            CADDocument(parts: [part("First", at: Vector3(0, 0, 0)), part("Second", at: Vector3(20, 0, 0))]))
        let folder = FileManager.default.temporaryDirectory.appending(path: "cadmodel-recolour-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appending(path: "two.step")
        _ = try source.geometry.export(.document, of: source.result, as: .step, to: original)
        let imported = try await engine.build(importing(try Data(contentsOf: original)))
        let importedColours = try #require(imported.result.parts.first?.bodies.first?.topology?.faces.map(\.color))

        let again = folder.appending(path: "again.step")
        _ = try imported.geometry.export(.document, of: imported.result, as: .step, to: again)
        let reimported = try await engine.rebuild(importing(try Data(contentsOf: again)))
        let reimportedColours = try #require(reimported.parts.first?.bodies.first?.topology?.faces.map(\.color))

        #expect(importedColours.allSatisfy { $0 != nil })
        #expect(Set(reimportedColours.compactMap { $0.map { [$0.x, $0.y, $0.z] } }).count == 2)
        #expect(
            zip(importedColours, reimportedColours).allSatisfy { a, b in
                guard let a, let b else { return false }
                return simd_distance(SIMD3(a), SIMD3(b)) < 0.01
            })

        let threeMF = folder.appending(path: "again.3mf")
        _ = try imported.geometry.export(.document, of: imported.result, as: .threeMF, to: threeMF)
        let item = try #require(try ThreeMFReader.read(Data(contentsOf: threeMF)).items.first)

        #expect(Set(item.triangleColors).count == 2)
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
