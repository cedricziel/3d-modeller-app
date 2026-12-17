import CADModel
import CADModelKernel
import Foundation
import Testing
import simd

@Suite("Holes with the OCCT kernel")
struct HoleIntegrationTests {
    let engine = RebuildEngine(kernel: OCCTGeometryKernel())
    private let plateVolume = 60.0 * 40 * 10

    private func approx(_ a: Double?, _ b: Double, _ tolerance: Double = 1e-4) -> Bool {
        guard let a else { return false }
        return abs(a - b) <= tolerance * max(1, abs(b))
    }

    private static let plate = Feature(
        name: "Plate", kind: .primitive(PrimitiveFeature(.box(width: 60, depth: 40, height: 10))))

    private func drill(_ hole: HoleFeature) async throws -> (FeatureStatus?, BodyResult) {
        let document = CADDocument(parts: [
            Part(name: "P", features: [Self.plate, Feature(name: "Hole1", kind: .hole(hole))])
        ])
        let part = try #require(try await engine.rebuild(document).parts.first)
        return (part.features.last?.status, try #require(part.bodies.first))
    }

    private func names(_ body: BodyResult) -> Set<String> {
        Set(body.topology?.faces.flatMap(\.names) ?? [])
    }

    @Test("Without a depth a hole goes through the body")
    func throughHole() async throws {
        let (status, body) = try await drill(
            HoleFeature(body: "Body1", face: .name("Plate.top"), positions: [HolePosition(30, 20)], diameter: 10))

        #expect(status == .ok)
        #expect(approx(body.metrics?.volume, plateVolume - .pi * 25 * 10))
        #expect(names(body).contains("Hole1.p1.side"))
        #expect(!names(body).contains("Hole1.p1.bottom"))
    }

    @Test("A blind hole stops at its depth and has a floor")
    func blindHole() async throws {
        let (status, body) = try await drill(
            HoleFeature(
                body: "Body1", face: .name("Plate.top"), positions: [HolePosition(30, 20)], diameter: 10, depth: 4))
        let floor = body.topology?.faces.first { $0.names.contains("Hole1.p1.bottom") }

        #expect(status == .ok)
        #expect(approx(body.metrics?.volume, plateVolume - .pi * 25 * 4))
        #expect(approx(floor?.centroid.z, 6))
    }

    @Test("A counterbore widens the top of each hole")
    func counterbore() async throws {
        let (status, body) = try await drill(
            HoleFeature(
                body: "Body1", face: .name("Plate.top"), positions: [HolePosition(15, 20), HolePosition(45, 20)],
                diameter: 6, head: .counterbore(diameter: 10, depth: 3)))

        #expect(status == .ok)
        #expect(approx(body.metrics?.volume, plateVolume - 2 * (.pi * 9 * 10 + .pi * 16 * 3)))
        #expect(names(body).isSuperset(of: ["Hole1.p2.side", "Hole1.p2.bore.bottom"]))
    }

    @Test("A countersink cones the top of the hole")
    func countersink() async throws {
        let (status, body) = try await drill(
            HoleFeature(
                body: "Body1", face: .name("Plate.top"), positions: [HolePosition(30, 20)], diameter: 6,
                head: .countersink(diameter: 12, angle: 90)))

        #expect(status == .ok)
        #expect(approx(body.metrics?.volume, plateVolume - 126 * .pi))
        #expect(names(body).contains("Hole1.p1.sink.side"))
    }

    @Test("A hole in a side face runs into the body along the face's normal")
    func sideHole() async throws {
        let (status, body) = try await drill(
            HoleFeature(body: "Body1", face: .name("Plate.front"), positions: [HolePosition(30, 5)], diameter: 4))

        #expect(status == .ok)
        #expect(approx(body.metrics?.volume, plateVolume - .pi * 4 * 40))
    }

    @Test("A counterbore narrower than the hole is refused")
    func narrowCounterbore() async throws {
        let (status, _) = try await drill(
            HoleFeature(
                body: "Body1", face: .name("Plate.top"), positions: [HolePosition(30, 20)], diameter: 6,
                head: .counterbore(diameter: 5, depth: 2)))

        guard case .failed(let error) = status else {
            Issue.record("expected a failure, got \(String(describing: status))")
            return
        }
        #expect(error.description.contains("wider than the hole"))
    }
}
