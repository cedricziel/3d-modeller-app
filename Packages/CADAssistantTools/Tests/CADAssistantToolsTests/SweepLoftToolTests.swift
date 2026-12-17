import CADModel
import Foundation
import SwiftUIAssistant
import Testing

@testable import CADAssistantTools

/// Fixtures.sketched() with a path sketch on XZ and a circle 10 mm above the XY plane.
private func document() -> CADDocument {
    var document = Fixtures.sketched()
    document.parts[0].features += [
        Feature(
            name: "Path",
            kind: .sketch(
                SketchFeature(
                    plane: .base(.xz),
                    entities: [SketchEntity(name: "line1", .line(start: SketchPoint2(0, 0), end: SketchPoint2(0, 30)))]
                ))),
        Feature(
            name: "Top",
            kind: .sketch(
                SketchFeature(
                    plane: .base(.xy, offset: 10),
                    entities: [SketchEntity(name: "circle1", .circle(center: SketchPoint2(30, 20), radius: 5))]))),
    ]
    return document
}

@MainActor
@Suite("Sweep and loft tools")
struct SweepLoftToolTests {
    private func added(_ arguments: [String: JSONValue]) async throws -> (FeatureKind, String) {
        let harness = Harness(document())
        let result = try await harness.call("add_feature", arguments)
        #expect(result.success, "\(result.message)")
        return (try #require(harness.document.parts[0].features.last).kind, result.message)
    }

    @Test("add_feature sweeps a sketch along a path sketch or along body edges")
    func addSweep() async throws {
        let (kind, message) = try await added(["type": "sweep", "sketch": "Sketch1", "path": "Path"])
        #expect(kind == .sweep(SweepFeature(sketch: "Sketch1", path: .sketch("Path", entities: []))))
        #expect(message.contains("+ Sweep1  sweep Sketch1 along Path → Body2  ok"))

        let named = try await added([
            "type": "sweep", "sketch": "Sketch1", "regions": ["line1"], "path": "Path", "pathEntities": ["line1"],
        ]).0
        #expect(
            named
                == .sweep(
                    SweepFeature(sketch: "Sketch1", regions: ["line1"], path: .sketch("Path", entities: ["line1"]))))

        let edges = try await added([
            "type": "sweep", "sketch": "Sketch1", "edges": ["edge(Box1.front, Box1.left)"], "operation": "cut",
            "body": "Body1",
        ]).0
        #expect(
            edges
                == .sweep(
                    SweepFeature(
                        sketch: "Sketch1", path: .edges(body: "Body1", edges: [.name("edge(Box1.front, Box1.left)")]),
                        operation: .cut("Body1"))))
    }

    @Test("add_feature lofts through sections given by name or with regions")
    func addLoft() async throws {
        let (kind, message) = try await added([
            "type": "loft", "sections": ["Sketch1", ["sketch": "Top", "regions": ["circle1"]]], "ruled": true,
        ])
        #expect(
            kind
                == .loft(
                    LoftFeature(
                        sections: [LoftSection(sketch: "Sketch1"), LoftSection(sketch: "Top", regions: ["circle1"])],
                        ruled: true)))
        #expect(message.contains("+ Loft1  loft Sketch1 → Top regions circle1 ruled → Body2  ok"))
    }

    @Test("Sweeps and lofts refuse missing or foreign fields")
    func refusals() async throws {
        let harness = Harness(document())
        let cases: [([String: JSONValue], String)] = [
            (["type": "sweep", "sketch": "Sketch1"], "A sweep needs 'path'"),
            (["type": "sweep", "sketch": "Sketch1", "path": "Path", "edges": ["e"]], "not both"),
            (["type": "sweep", "path": "Path"], "A sweep needs 'sketch'"),
            (["type": "sweep", "sketch": "Sketch1", "path": "Path", "distance": 3], "does not take 'distance'"),
            (["type": "sweep", "sketch": "Sketch1", "edges": ["e"], "pathEntities": ["line1"]], "'pathEntities'"),
            (["type": "loft", "sections": ["Sketch1"]], "at least two"),
            (["type": "loft", "sections": ["Sketch1", "Top"], "sketch": "Sketch1"], "does not take 'sketch'"),
            (["type": "loft", "sections": ["Sketch1", ["regions": ["x"]]]], "'sketch'"),
            (["type": "box", "width": 1, "depth": 1, "height": 1, "ruled": true], "does not take 'ruled'"),
            (["type": "extrude", "sketch": "Sketch1", "distance": 1, "path": "Path"], "does not take 'path'"),
        ]
        for (arguments, expected) in cases {
            let message = try await harness.refused("add_feature", arguments)
            #expect(message?.contains(expected) == true, "\(arguments): \(message ?? "accepted")")
        }
    }

    @Test("edit_feature changes a sweep's path or a loft's surface and keeps the rest")
    func edits() async throws {
        let harness = Harness(document())
        _ = try await harness.call(
            "add_feature", ["type": "sweep", "sketch": "Sketch1", "path": "Path", "pathEntities": ["line1"]])
        _ = try await harness.call("add_feature", ["type": "loft", "sections": ["Sketch1", "Top"]])

        let toEdges = try await harness.call(
            "edit_feature", ["feature": "Sweep1", "edges": ["edge(Box1.front, Box1.left)"], "referenceBody": "Body1"])
        #expect(toEdges.success, "\(toEdges.message)")
        #expect(
            harness.document.parts[0].features[4].kind
                == .sweep(
                    SweepFeature(
                        sketch: "Sketch1", path: .edges(body: "Body1", edges: [.name("edge(Box1.front, Box1.left)")]))))
        let back = try await harness.call("edit_feature", ["feature": "Sweep1", "path": "Path"])
        #expect(back.success, "\(back.message)")
        #expect(
            harness.document.parts[0].features[4].kind
                == .sweep(SweepFeature(sketch: "Sketch1", path: .sketch("Path", entities: []))))

        let ruled = try await harness.call("edit_feature", ["feature": "Loft1", "ruled": true])
        #expect(ruled.success, "\(ruled.message)")
        #expect(
            harness.document.parts[0].features[5].kind
                == .loft(
                    LoftFeature(sections: [LoftSection(sketch: "Sketch1"), LoftSection(sketch: "Top")], ruled: true)))
    }

    @Test("Sweeps and lofts each take one listing line")
    func listing() {
        let sweep = FeatureKind.sweep(
            SweepFeature(sketch: "Profile", regions: ["circle1"], path: .sketch("Path", entities: ["line1", "arc1"])))
        #expect(
            DocumentListing.summary(sweep, body: "Body2")
                == "sweep Profile regions circle1 along Path line1, arc1 → Body2")
        let alongEdges = FeatureKind.sweep(
            SweepFeature(
                sketch: "Profile", path: .edges(body: "Body1", edges: [.name("edge(Box1.front, Box1.top)")]),
                operation: .cut("Body1")))
        #expect(
            DocumentListing.summary(alongEdges, body: "Body1")
                == "sweep Profile along edge(Box1.front, Box1.top) of Body1, cut Body1 → Body1")
        let loft = FeatureKind.loft(
            LoftFeature(
                sections: [LoftSection(sketch: "Bottom"), LoftSection(sketch: "Top", regions: ["circle2"])],
                ruled: true))
        #expect(DocumentListing.summary(loft, body: "Body3") == "loft Bottom → Top regions circle2 ruled → Body3")
    }

    @Test("A kind the feature tools cannot build is refused, not trapped on")
    func unbuildableKindsAreRefused() {
        var spec = FeatureSpec()
        spec.type = "sketch"
        #expect(throws: ToolError.self) { try spec.kind(given: spec) }
    }
}
