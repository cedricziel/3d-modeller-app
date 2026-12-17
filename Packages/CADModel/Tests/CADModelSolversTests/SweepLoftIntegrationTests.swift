import CADModel
import CADModelKernel
import CADModelSolvers
import Foundation
import Testing

@Suite("Sweeps and lofts with PlaneGCS and OCCT")
struct SweepLoftIntegrationTests {
    let engine = RebuildEngine(kernel: OCCTGeometryKernel(), sketchSolver: PlaneGCSSketchSolver())

    private func rebuild(_ kinds: [(String, FeatureKind)]) async throws -> PartResult {
        let part = Part(name: "P", features: kinds.map { Feature(name: $0.0, kind: $0.1) })
        return try #require(try await engine.rebuild(CADDocument(parts: [part])).parts.first)
    }

    private func volume(_ part: PartResult) throws -> Double {
        try #require(part.bodies.first?.metrics?.volume)
    }

    private func names(_ part: PartResult) -> Set<String> {
        Set(part.bodies.first?.topology?.faces.flatMap(\.names) ?? [])
    }

    /// A `size` square centred on the origin, fully constrained.
    private func square(_ size: Double, plane: SketchPlane = .base(.xy)) -> FeatureKind {
        var sketch = SketchBuilder()
        let half = size / 2
        sketch.rectangle(first: 1, x: -half, y: -half, width: .number(size), height: .number(size), guess: (size, size))
        sketch.constrain(.fixed, points: ["line1.start"], at: [.number(-half), .number(-half)])
        return sketch.feature(plane)
    }

    @Test("A circle swept along a straight line has a cylinder's volume")
    func circleAlongLine() async throws {
        var path = SketchBuilder()
        path.add(SketchEntity(name: "line1", .line(start: SketchPoint2(0, 30), end: SketchPoint2(0, 0))))
        let part = try await rebuild([
            (
                "Profile",
                .sketch(
                    SketchFeature(
                        plane: .base(.xy),
                        entities: [
                            SketchEntity(name: "circle1", .circle(center: SketchPoint2(0, 0), radius: 5))
                        ]))
            ),
            ("Path", path.feature(.base(.xz))),
            ("Sweep1", .sweep(SweepFeature(sketch: "Profile", path: .sketch("Path", entities: [])))),
        ])

        #expect(part.features.map(\.status) == [.ok, .ok, .ok])
        #expect(try abs(volume(part) - Double.pi * 25 * 30) < 1e-6 * Double.pi * 25 * 30)
        #expect(names(part) == ["Sweep1.start", "Sweep1.end", "Sweep1.side[Profile.circle1]"])
    }

    @Test("A loft between two equal squares is a box; to a smaller square, a frustum")
    func lofts() async throws {
        let box = try await rebuild([
            ("Bottom", square(10)), ("Top", square(10, plane: .base(.xy, offset: 10))),
            ("Loft1", .loft(LoftFeature(sections: [LoftSection(sketch: "Bottom"), LoftSection(sketch: "Top")]))),
        ])
        #expect(box.features.map(\.status) == [.ok, .ok, .ok])
        #expect(try abs(volume(box) - 1000) < 1e-6 * 1000)
        #expect(names(box).isSuperset(of: ["Loft1.start", "Loft1.end", "Loft1.side[Bottom.line1]"]))

        let frustum = try await rebuild([
            ("Bottom", square(10)), ("Top", square(4, plane: .base(.xy, offset: 10))),
            (
                "Loft1",
                .loft(
                    LoftFeature(sections: [LoftSection(sketch: "Bottom"), LoftSection(sketch: "Top")], ruled: true)
                )
            ),
        ])
        let expected = 10.0 / 3 * (100 + 16 + 40)
        #expect(try abs(volume(frustum) - expected) < 1e-6 * expected)
    }
}
