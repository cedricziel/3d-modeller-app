@testable import _D_Modeller
import CADModel
import Foundation
import Testing

@Suite("File ▸ Import STEP")
struct STEPImportTests {
    private let data = Data("ISO-10303-21;".utf8)
    private let plate = Part(
        name: "Plate",
        features: [
            Feature(name: "Box", kind: .primitive(PrimitiveFeature(.box(width: 60, depth: 40, height: 5)))),
            Feature(name: "Import1", kind: .stepImport(STEPImportFeature(fileName: "a.step", data: Data()))),
        ])
    private let pin = Part(name: "Pin")

    @Test("With a feature selected, the import goes at the end of that feature's part with the next free name")
    func intoSelectedPart() throws {
        var document = CADDocument(parts: [pin, plate])

        let id = STEPImport.add(fileName: "bracket.step", data: data, selection: plate.features[0].id, to: &document)

        let feature = try #require(document.parts[1].features.last)
        #expect(document.parts.count == 2)
        #expect(feature.id == id)
        #expect(feature.name == "Import2")
        #expect(feature.kind == .stepImport(STEPImportFeature(fileName: "bracket.step", data: data)))
    }

    @Test("Without a selected feature, the import makes a part named after the file")
    func newPart() throws {
        var document = CADDocument(parts: [plate, Part(name: "bracket")])

        let id = STEPImport.add(fileName: "bracket.step", data: data, selection: nil, to: &document)

        let part = try #require(document.parts.last)
        #expect(part.name == "bracket 2")
        #expect(part.features.map(\.name) == ["Import1"])
        #expect(part.features.first?.id == id)
    }
}
