import CADModel
import CADModelKernel
import Foundation
import Testing
import simd

@Suite("Patterns and mirrors with the OCCT kernel")
struct PatternIntegrationTests {
    let engine = RebuildEngine(kernel: OCCTGeometryKernel())

    private func approx(_ a: Double?, _ b: Double, _ tolerance: Double = 1e-4) -> Bool {
        guard let a else { return false }
        return abs(a - b) <= tolerance * max(1, abs(b))
    }

    private func close(_ a: SIMD3<Double>?, _ b: SIMD3<Double>) -> Bool {
        guard let a else { return false }
        return simd_distance(a, b) <= 1e-4
    }

    private static let plate = Feature(
        name: "Plate", kind: .primitive(PrimitiveFeature(.box(width: 60, depth: 40, height: 10))))

    private func rebuild(_ features: [Feature]) async throws -> PartResult {
        try #require(try await engine.rebuild(CADDocument(parts: [Part(name: "P", features: features)])).parts.first)
    }

    private func feature(_ name: String, _ kind: FeatureKind) -> Feature { Feature(name: name, kind: kind) }

    @Test("A row of holes: pattern the tool, then cut it from the plate")
    func rowOfHoles() async throws {
        let part = try await rebuild([
            Self.plate,
            feature(
                "Hole",
                .primitive(
                    PrimitiveFeature(
                        .cylinder(radius: 4, height: 20), placement: Placement(translation: Vector3(10, 20, -5))))),
            feature(
                "Row",
                .pattern(
                    PatternFeature(
                        body: "Body2", layout: .linear(direction: Vector3(1, 0, 0), spacing: "40 / 2"), count: 3))),
            feature("Drill", .boolean(BooleanFeature(operation: .subtract, target: "Body1", tools: ["Body2"]))),
        ])
        let body = try #require(part.bodies.first)
        let names = Set(body.topology?.faces.flatMap(\.names) ?? [])

        #expect(part.features.map(\.status) == [.ok, .ok, .ok, .ok])
        #expect(approx(body.metrics?.volume, 60 * 40 * 10 - 3 * .pi * 16 * 10))
        #expect(names.isSuperset(of: ["Hole.side", "Row.copy2[Hole.side]", "Row.copy3[Hole.side]"]))
    }

    @Test("A circular pattern over 360 degrees spreads the copies evenly around the axis")
    func boltCircle() async throws {
        let part = try await rebuild([
            feature(
                "Lug",
                .primitive(
                    PrimitiveFeature(
                        .box(width: 10, depth: 10, height: 5), placement: Placement(translation: Vector3(25, 15, 0))))),
            feature(
                "Ring",
                .pattern(
                    PatternFeature(
                        body: "Body1",
                        layout: .circular(origin: Vector3(20, 20, 0), axis: Vector3(0, 0, 1), angle: 360), count: 4))),
        ])
        let metrics = try #require(part.bodies.first?.metrics)

        #expect(part.features.last?.status == .ok)
        #expect(approx(metrics.volume, 4 * 500))
        #expect(close(metrics.boundsMin, SIMD3(5, 5, 0)))
        #expect(close(metrics.boundsMax, SIMD3(35, 35, 5)))
    }

    @Test("A pattern refuses a count that is not a whole number of at least 2")
    func badCount() async throws {
        let part = try await rebuild([
            Self.plate,
            feature(
                "Row",
                .pattern(
                    PatternFeature(body: "Body1", layout: .linear(direction: Vector3(1), spacing: 70), count: 2.5))),
        ])

        guard case .failed(let error) = part.features.last?.status else {
            Issue.record("expected a failure, got \(String(describing: part.features.last?.status))")
            return
        }
        #expect(error.description.contains("whole number"))
    }

    @Test("A mirror across a base plane joins the image on the other side")
    func mirrorAcrossBasePlane() async throws {
        let part = try await rebuild([
            Self.plate,
            feature("Twin", .mirror(MirrorFeature(body: "Body1", plane: .base(.yz, offset: 0)))),
        ])
        let body = try #require(part.bodies.first)

        #expect(part.features.last?.status == .ok)
        #expect(approx(body.metrics?.volume, 2 * 60 * 40 * 10))
        #expect(close(body.metrics?.boundsMin, SIMD3(-60, 0, 0)))
        #expect(body.topology?.faces.contains { $0.names.contains("Twin.image[Plate.right]") } == true)
    }

    @Test("A mirror across a face of a moved body uses the face where the body is")
    func mirrorAcrossMovedFace() async throws {
        let part = try await rebuild([
            Self.plate,
            feature(
                "Shift",
                .transform(TransformFeature(body: "Body1", placement: Placement(translation: Vector3(0, 0, 50))))),
            feature(
                "Stack", .mirror(MirrorFeature(body: "Body1", plane: .face(body: "Body1", face: .name("Plate.top"))))),
        ])
        let metrics = try #require(part.bodies.first?.metrics)

        #expect(part.features.last?.status == .ok)
        #expect(close(metrics.boundsMin, SIMD3(0, 0, 50)))
        #expect(close(metrics.boundsMax, SIMD3(60, 40, 70)))
    }
}
