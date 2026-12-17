import CADModel
import Foundation
import Testing

@testable import CADAssistantTools

@Suite("Sweep and loft tools")
struct SweepLoftToolTests {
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
