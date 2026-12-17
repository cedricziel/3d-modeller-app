import Foundation
import Testing

@testable import CADModel

@Suite("Hole features")
struct HoleFeatureTests {
    @Test("Holes round-trip through JSON, with and without a head and a depth")
    func coding() throws {
        let kinds: [FeatureKind] = [
            .hole(HoleFeature(body: "Body1", face: .name("A.top"), positions: [HolePosition(1, "w / 2")], diameter: 5)),
            .hole(
                HoleFeature(
                    body: "Body1", face: .filter("normal +Z"), positions: [HolePosition(0, 0), HolePosition(10, 0)],
                    diameter: 6, depth: 8, head: .counterbore(diameter: 10, depth: 3))),
            .hole(
                HoleFeature(
                    body: "Body2", face: .name("A.front"), positions: [HolePosition(2, 2)], diameter: 4,
                    head: .countersink(diameter: 8, angle: 82))),
        ]
        let document = CADDocument(parts: [
            Part(name: "P", features: kinds.enumerated().map { Feature(name: "F\($0.offset)", kind: $0.element) })
        ])

        #expect(try CADDocument(json: try document.jsonData()) == document)
    }

    @Test("A countersink's angle defaults to 90 degrees")
    func countersinkDefault() throws {
        let json = #"""
            {"type": "hole", "body": "Body1", "face": {"name": "A.top"}, "positions": [{"x": 1, "y": 2}], "diameter": 3,
             "head": {"kind": "countersink", "diameter": 6}}
            """#
        let kind = try JSONDecoder().decode(FeatureKind.self, from: Data(json.utf8))

        #expect(
            kind
                == .hole(
                    HoleFeature(
                        body: "Body1", face: .name("A.top"), positions: [HolePosition(1, 2)], diameter: 3,
                        head: .countersink(diameter: 6, angle: 90))))
    }
}
