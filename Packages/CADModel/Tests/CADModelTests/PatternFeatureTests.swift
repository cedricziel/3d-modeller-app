import Foundation
import Testing

@testable import CADModel

@Suite("Pattern and mirror features")
struct PatternFeatureTests {
    @Test("Patterns and mirrors round-trip through JSON")
    func coding() throws {
        let kinds: [FeatureKind] = [
            .pattern(PatternFeature(body: "Body1", layout: .linear(direction: Vector3(1), spacing: "pitch"), count: 4)),
            .pattern(
                PatternFeature(
                    body: "Body1", layout: .circular(origin: Vector3(5, 5), axis: Vector3(0, 0, 1), angle: 90),
                    count: "n")),
            .mirror(MirrorFeature(body: "Body1", plane: .face(body: "Body2", face: .name("A.top"), offset: 1))),
        ]
        let document = CADDocument(parts: [
            Part(name: "P", features: kinds.enumerated().map { Feature(name: "F\($0.offset)", kind: $0.element) })
        ])
        let json = try document.jsonData()

        #expect(try CADDocument(json: json) == document)
        let text = String(decoding: json, as: UTF8.self)
        #expect(text.contains(#""layout" : "circular""#))
        #expect(text.contains(#""type" : "mirror""#))
    }

    @Test("A circular pattern defaults to a full turn about an axis through the origin")
    func circularDefaults() throws {
        let json = #"{"type": "pattern", "body": "Body1", "layout": "circular", "axis": {"z": 1}, "count": 6}"#
        let kind = try JSONDecoder().decode(FeatureKind.self, from: Data(json.utf8))

        #expect(
            kind
                == .pattern(
                    PatternFeature(
                        body: "Body1", layout: .circular(origin: Vector3(), axis: Vector3(0, 0, 1), angle: 360),
                        count: 6)))
    }

    @Test("A mirror reads its own body and the plane's body, and both follow a rename")
    func bodyReferences() {
        var kind = FeatureKind.mirror(
            MirrorFeature(body: "Body1", plane: .face(body: "Body2", face: .name("A.top"), offset: 0)))

        #expect(kind.bodyReferences == ["Body1", "Body2"])
        kind.renameBodyReferences { $0 == "Body2" ? "Body3" : $0 }
        #expect(kind.bodyReferences == ["Body1", "Body3"])
    }
}
