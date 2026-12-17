import Foundation
import Testing
import simd
@testable import CADKernel

@Suite("STEP import")
struct STEPImportTests {
    private func stepData(_ bodies: [(name: String, solid: Solid)]) throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cadkernel-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "part.step")
        try Kernel.writeSTEP(
            products: [STEPProduct(name: "Part", bodies: bodies, color: SIMD3(0.5, 0.5, 0.5))], occurrences: [],
            name: "Assembly", to: url)
        return try Data(contentsOf: url)
    }

    @Test("A box written to STEP imports with its volume, bounds and file-order face names")
    func boxRoundTrip() throws {
        let box = try Kernel.box(
            width: 10, depth: 20, height: 30, placement: Placement(translation: SIMD3(5, 0, 0)))
        let data = try stepData([("Body1", box)])

        let imported = try Kernel.importSTEP(data, feature: "Import1")
        let metrics = try Kernel.metrics(of: imported)

        #expect(approx(metrics.volume, 6000))
        #expect(approx(metrics.boundsMin, SIMD3(5, 0, 0)))
        #expect(approx(metrics.boundsMax, SIMD3(15, 20, 30)))
        #expect(metrics.solidCount == 1)
        #expect(imported.faceNames.map(\.first) == (0..<6).map { "Import1.face[\($0)]" })
    }

    @Test("The placement moves the imported geometry")
    func placementMoves() throws {
        let data = try stepData([("Body1", try Kernel.box(width: 10, depth: 20, height: 30))])

        let imported = try Kernel.importSTEP(
            data, placement: Placement(translation: SIMD3(0, 0, 100)), feature: "Import1")
        let metrics = try Kernel.metrics(of: imported)

        #expect(approx(metrics.boundsMin, SIMD3(0, 0, 100)))
        #expect(approx(metrics.boundsMax, SIMD3(10, 20, 130)))
    }

    @Test("Every solid of the file lands in one body")
    func severalSolidsOneBody() throws {
        let first = try Kernel.box(width: 10, depth: 10, height: 10)
        let second = try Kernel.box(width: 5, depth: 5, height: 5, placement: Placement(translation: SIMD3(20, 0, 0)))
        let data = try stepData([("Body1", first), ("Body2", second)])

        let metrics = try Kernel.metrics(of: try Kernel.importSTEP(data, feature: "Import1"))

        #expect(metrics.solidCount == 2)
        #expect(approx(metrics.volume, 1125))
    }

    @Test("A file in metres is scaled to millimetres")
    func unitsConvert() throws {
        let data = try stepData([("Body1", try Kernel.box(width: 1, depth: 1, height: 1))])
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("SI_UNIT(.MILLI.,.METRE.)"))
        let metres = Data(text.replacingOccurrences(of: "SI_UNIT(.MILLI.,.METRE.)", with: "SI_UNIT($,.METRE.)").utf8)

        let metrics = try Kernel.metrics(of: try Kernel.importSTEP(metres, feature: "Import1"))

        #expect(approx(metrics.boundsMax, SIMD3(1000, 1000, 1000), tolerance: 1e-6))
    }

    @Test("Data that is not STEP, or holds no solid, is an error", arguments: [
        Data(), Data("not a step file".utf8),
        Data("ISO-10303-21;\nHEADER;\nENDSEC;\nDATA;\nENDSEC;\nEND-ISO-10303-21;\n".utf8),
    ])
    func badDataThrows(data: Data) {
        #expect(throws: KernelError.self) { try Kernel.importSTEP(data, feature: "Import1") }
    }

    @Test("Truncated STEP data is an error, not a crash")
    func truncatedThrows() throws {
        let data = try stepData([("Body1", try Kernel.box(width: 10, depth: 20, height: 30))])

        #expect(throws: KernelError.self) { try Kernel.importSTEP(data.prefix(data.count / 2), feature: "Import1") }
    }
}
