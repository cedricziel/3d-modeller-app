import Foundation
import Testing
import simd

@testable import CADModel

private func circleSketch(_ radius: Double = 2, at center: SketchPoint2 = SketchPoint2(0, 0)) -> SketchFeature {
    SketchFeature(plane: .base(.xy), entities: [SketchEntity(name: "circle1", .circle(center: center, radius: radius))])
}

private func squareSketch(_ half: Double) -> SketchFeature {
    let corners = [
        SketchPoint2(-half, -half), SketchPoint2(half, -half), SketchPoint2(half, half), SketchPoint2(-half, half),
    ]
    return SketchFeature(
        plane: .base(.xy),
        entities: corners.indices.map { index in
            SketchEntity(name: "line\(index + 1)", .line(start: corners[index], end: corners[(index + 1) % 4]))
        }
    )
}

/// An L in the XZ plane, listed out of order and backwards: down from (0, 0, 50) to the origin, then in from
/// (20, 0, 50) to (0, 0, 50).
private let ellPath = SketchFeature(
    plane: .base(.xz),
    entities: [
        SketchEntity(name: "line1", .line(start: SketchPoint2(0, 50), end: SketchPoint2(0, 0))),
        SketchEntity(name: "line2", .line(start: SketchPoint2(20, 50), end: SketchPoint2(0, 50))),
        SketchEntity(name: "line3", .line(start: SketchPoint2(-5, 0), end: SketchPoint2(5, 0)), construction: true),
    ]
)

private func sketch(_ name: String, _ sketch: SketchFeature, plane: SketchPlane? = nil) -> Feature {
    var sketch = sketch
    if let plane { sketch.plane = plane }
    return Feature(name: name, kind: .sketch(sketch))
}

private func sweep(
    _ name: String = "Sweep1", profile: String = "Profile", path: SweepPath = .sketch("Path", entities: []),
    operation: SolidOperation = .newBody
) -> Feature {
    Feature(name: name, kind: .sweep(SweepFeature(sketch: profile, path: path, operation: operation)))
}

private func loft(_ sketches: [String], name: String = "Loft1", ruled: Bool = false) -> Feature {
    Feature(name: name, kind: .loft(LoftFeature(sections: sketches.map { LoftSection(sketch: $0) }, ruled: ruled)))
}

@Suite("Sweep and loft features")
struct SweepLoftFeatureTests {
    let kernel = FakeKernel()

    private func rebuild(
        _ features: [Feature], solver: (any SketchSolving)? = FakeSketchSolver()
    ) async throws
        -> PartResult
    {
        let engine = RebuildEngine(kernel: kernel, sketchSolver: solver)
        let document = CADDocument(parts: [Part(name: "P", features: features)])
        return try #require(try await engine.rebuild(document).parts.first)
    }

    private var calls: [String] { kernel.calls.filter { $0.hasPrefix("sweep") || $0.hasPrefix("loft") } }

    @Test("Sweeps and lofts survive a JSON round trip")
    func coding() throws {
        let kinds: [FeatureKind] = [
            .sweep(SweepFeature(sketch: "S1", regions: ["circle1"], path: .sketch("S2", entities: ["line1"]))),
            .sweep(
                SweepFeature(
                    sketch: "S1", path: .edges(body: "Body1", edges: [.name("edge(Box1.front, Box1.top)")]),
                    operation: .cut("Body1")
                )
            ),
            .loft(
                LoftFeature(
                    sections: [LoftSection(sketch: "A"), LoftSection(sketch: "B", regions: ["circle1"])], ruled: true,
                    operation: .join("Body2")
                )
            ),
        ]
        for kind in kinds { #expect(try roundTrip(kind) == kind) }
        let decoded = try decodeKind(
            #"{"type": "loft", "sections": [{"sketch": "A"}, {"sketch": "B"}]}"#
        )
        #expect(decoded == .loft(LoftFeature(sections: [LoftSection(sketch: "A"), LoftSection(sketch: "B")])))
        let swept = try decodeKind(#"{"type": "sweep", "sketch": "S1", "path": {"sketch": "S2"}}"#)
        #expect(swept == .sweep(SweepFeature(sketch: "S1", path: .sketch("S2", entities: []))))
    }

    @Test("Sweeps and lofts report the sketches and bodies they use and follow renames")
    func references() {
        var swept = FeatureKind.sweep(
            SweepFeature(
                sketch: "S1", path: .edges(body: "Body2", edges: [.name("Box1.top")]), operation: .join("Body1")
            )
        )
        #expect(swept.sketchReferences == ["S1"])
        #expect(swept.bodyReferences == ["Body1", "Body2"])
        #expect(swept.geometryReferences == [.name("Box1.top")])
        swept.renameFeatureReferences("Box1", to: "Base")
        swept.renameFeatureReferences("S1", to: "Profile")
        swept.renameBodyReferences { $0 == "Body2" ? "Body3" : $0 }
        #expect(
            swept
                == .sweep(
                    SweepFeature(
                        sketch: "Profile", path: .edges(body: "Body3", edges: [.name("Base.top")]),
                        operation: .join("Body1")
                    )
                )
        )

        var lofted = FeatureKind.loft(LoftFeature(sections: [LoftSection(sketch: "A"), LoftSection(sketch: "B")]))
        #expect(lofted.sketchReferences == ["A", "B"])
        lofted.renameFeatureReferences("B", to: "Top")
        #expect(lofted.sketchReferences == ["A", "Top"])
        #expect(
            FeatureKind.sweep(SweepFeature(sketch: "A", path: .sketch("B", entities: []))).sketchReferences == [
                "A", "B",
            ])
    }

    @Test("A sweep chains the path's curves end to end, starting at the profile")
    func sweepChainsPath() async throws {
        let part = try await rebuild([sketch("Profile", circleSketch()), sketch("Path", ellPath), sweep()])

        #expect(part.features.map(\.status) == [.ok, .ok, .ok])
        #expect(part.features[2].body == "Body1")
        #expect(part.bodies.map(\.name) == ["Body1"])
        #expect(
            calls == ["sweep 1 regions along line (0,0,0)-(0,0,50), line (0,0,50)-(20,0,50) as Sweep1: Profile.circle1"]
        )
    }

    @Test("A sweep can follow named curves of the path sketch only")
    func sweepNamedCurves() async throws {
        let part = try await rebuild([
            sketch("Profile", circleSketch()), sketch("Path", ellPath),
            sweep(path: .sketch("Path", entities: ["line1"])),
            sweep("Gap", path: .sketch("Path", entities: ["line2", "line3"])),
            sweep("Unknown", path: .sketch("Path", entities: ["line9"])),
        ])

        #expect(part.features[2].status == .ok)
        #expect(calls == ["sweep 1 regions along line (0,0,0)-(0,0,50) as Sweep1: Profile.circle1"])
        #expect(part.features[3].status == .failed(.sketch("the path curves do not join end to end into one chain")))
        #expect(part.features[4].status == .failed(.sketch("Path has no line, arc or circle named line9")))
    }

    @Test("A sweep can follow the edges of a body, in part coordinates")
    func sweepAlongEdges() async throws {
        let box = Feature(
            name: "Box1",
            kind: .primitive(PrimitiveFeature(.box(width: 10, depth: 10, height: 10)))
        )
        let part = try await rebuild([
            box, sketch("Profile", circleSketch(1, at: SketchPoint2(10, 0)), plane: .base(.xz)),
            sweep(
                path: .edges(body: "Body1", edges: [.name("edge(Box1.right, Box1.front)")]), operation: .cut("Body1")),
        ])

        #expect(part.features.map(\.status) == [.ok, .ok, .ok])
        #expect(calls == ["sweep 1 regions along line (10,0,0)-(10,0,10) as Sweep1: Profile.circle1"])
    }

    @Test("A sweep whose path sketch failed is skipped; one without a path fails")
    func sweepDependencies() async throws {
        let part = try await rebuild([
            sketch("Profile", circleSketch()), sketch("Path", ellPath, plane: .face(body: "Body9", face: .name("x"))),
            sweep(), sweep("NoPath", path: .sketch("Nowhere", entities: [])),
        ])

        #expect(part.features[2].status == .skipped(dependsOn: "Path"))
        #expect(part.features[3].status == .failed(.sketch("no sketch named 'Nowhere' comes before this feature")))
    }

    @Test("A loft sends one region per section to the kernel, in order")
    func loftSections() async throws {
        let part = try await rebuild([
            sketch("Bottom", squareSketch(5)), sketch("Top", circleSketch(3), plane: .base(.xy, offset: 10)),
            loft(["Bottom", "Top"], ruled: true),
        ])

        #expect(part.features.map(\.status) == [.ok, .ok, .ok])
        #expect(part.features[2].body == "Body1")
        #expect(
            calls == [
                "loft ruled through Bottom.line1, Bottom.line2, Bottom.line3, Bottom.line4 | Top.circle1 as Loft1"
            ]
        )
    }

    @Test("A loft needs two sections of one region each")
    func loftValidation() async throws {
        var twoCircles = circleSketch()
        twoCircles.entities.append(SketchEntity(name: "circle2", .circle(center: SketchPoint2(20, 0), radius: 1)))
        let part = try await rebuild([
            sketch("A", circleSketch()), sketch("B", twoCircles, plane: .base(.xy, offset: 5)),
            loft(["A"], name: "One"), loft(["A", "B"], name: "Two"),
            Feature(
                name: "Picked",
                kind: .loft(
                    LoftFeature(sections: [LoftSection(sketch: "A"), LoftSection(sketch: "B", regions: ["circle2"])]))
            ),
        ])

        #expect(part.features[2].status == .failed(.sketch("a loft needs at least two sections")))
        #expect(
            part.features[3].status
                == .failed(.sketch("B gives the loft 2 regions; pick one with the section's regions"))
        )
        #expect(part.features[4].status == .ok)
    }

    @Test("Path chains reverse curves, keep arcs' midpoints and start closed chains near the profile")
    func chaining() throws {
        let arc = PathSegment.arc(start: SIMD3(10, 0, 0), mid: SIMD3(7, 7, 0), end: SIMD3(0, 10, 0))
        let line = PathSegment.line(SIMD3(0, 0, 0), SIMD3(10, 0, 0))
        #expect(
            try PathChain.ordered([arc, line], startingNear: SIMD3(0, 10, 0)) == [
                .arc(start: SIMD3(0, 10, 0), mid: SIMD3(7, 7, 0), end: SIMD3(10, 0, 0)),
                .line(SIMD3(10, 0, 0), SIMD3(0, 0, 0)),
            ]
        )
        let square = [
            PathSegment.line(SIMD3(0, 0, 0), SIMD3(10, 0, 0)), .line(SIMD3(10, 0, 0), SIMD3(10, 10, 0)),
            .line(SIMD3(10, 10, 0), SIMD3(0, 10, 0)), .line(SIMD3(0, 10, 0), SIMD3(0, 0, 0)),
        ]
        #expect(try PathChain.ordered(square, startingNear: SIMD3(11, 11, 0)).first == square[2])
        let circle = PathSegment.circle(center: .zero, normal: SIMD3(0, 0, 1), radius: 5)
        #expect(try PathChain.ordered([circle], startingNear: .zero) == [circle])
        #expect(throws: FeatureError.self) { try PathChain.ordered([circle, line], startingNear: .zero) }
        let branch = square + [.line(SIMD3(10, 0, 0), SIMD3(20, 0, 0))]
        #expect(throws: FeatureError.self) { try PathChain.ordered(branch, startingNear: .zero) }
        let spurAtStart = square + [.line(SIMD3(0, 0, 0), SIMD3(-10, 0, 0))]
        #expect(throws: FeatureError.self) { try PathChain.ordered(spurAtStart, startingNear: .zero) }
    }

    @Test("Path curves that meet within the tolerance share their joint exactly")
    func snapsJoints() throws {
        let first = PathSegment.line(SIMD3(0, 0, 0), SIMD3(0, 0, 10))
        let second = PathSegment.line(SIMD3(0, 0, 10.00005), SIMD3(10, 0, 10.00005))
        let chain = try PathChain.ordered([first, second], startingNear: .zero)

        #expect(chain == [first, .line(SIMD3(0, 0, 10), SIMD3(10, 0, 10.00005))])
    }
}
