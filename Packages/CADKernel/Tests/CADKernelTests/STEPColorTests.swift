import Foundation
import OCCTSwift
import Testing
import simd
@testable import CADKernel

@Suite("STEP colours")
struct STEPColorTests {
    private let red = SIMD3<Double>(0.8, 0.1, 0.1)
    private let blue = SIMD3<Double>(0.1, 0.2, 0.9)

    /// Runs `body` with a file URL in a folder that is removed afterwards.
    private func withTemporaryFile<T>(_ name: String, _ body: (URL) throws -> T) throws -> T {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cadkernel-colour-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try body(folder.appending(path: name))
    }

    private func stepData(products: [STEPProduct], occurrences: [STEPOccurrence] = []) throws -> Data {
        try withTemporaryFile("colours.step") { url in
            try Kernel.writeSTEP(products: products, occurrences: occurrences, name: "Assembly", to: url)
            return try Data(contentsOf: url)
        }
    }

    /// A red box and a blue box side by side, 10 mm apart in x, written as two products.
    private func twoColouredBoxes() throws -> Data {
        let first = try Kernel.box(width: 10, depth: 10, height: 10)
        let second = try Kernel.box(
            width: 10, depth: 10, height: 10, placement: Placement(translation: SIMD3(20, 0, 0)))
        return try stepData(products: [
            STEPProduct(name: "Left", bodies: [("Body1", first)], color: red),
            STEPProduct(name: "Right", bodies: [("Body1", second)], color: blue),
        ])
    }

    /// The colour of each face, split by which side of x = 15 the face's centre lies on.
    private func colours(of solid: Solid) throws -> (left: [SIMD3<Double>?], right: [SIMD3<Double>?]) {
        let faces = try Kernel.topology(of: solid).faces
        let colours = solid.faceColors
        guard colours.count == faces.count else {
            Issue.record("\(colours.count) colours for \(faces.count) faces")
            return ([], [])
        }
        let left = faces.indices.filter { faces[$0].centroid.x < 15 }.map { colours[$0] }
        let right = faces.indices.filter { faces[$0].centroid.x >= 15 }.map { colours[$0] }
        return (left, right)
    }

    private func isColour(_ actual: SIMD3<Double>?, _ expected: SIMD3<Double>) -> Bool {
        guard let actual else { return false }
        return simd_length(actual - expected) < 0.01
    }

    @Test("Two coloured products import with each solid's colour on all its faces")
    func productColours() throws {
        let data = try twoColouredBoxes()

        let imported = try Kernel.importSTEP(data, feature: "Import1")
        let (left, right) = try colours(of: imported)

        #expect(left.count == 6 && left.allSatisfy { isColour($0, red) })
        #expect(right.count == 6 && right.allSatisfy { isColour($0, blue) })
    }

    @Test("Placed occurrences keep their product's colour")
    func occurrenceColours() throws {
        let box = try Kernel.box(width: 10, depth: 10, height: 10)
        let data = try stepData(
            products: [STEPProduct(name: "Block", bodies: [("Body1", box)], color: red)],
            occurrences: [
                STEPOccurrence(name: "A", product: 0, rotation: matrix_identity_double3x3, translation: .zero),
                STEPOccurrence(
                    name: "B", product: 0, rotation: matrix_identity_double3x3, translation: SIMD3(20, 0, 0)),
            ])

        let (left, right) = try colours(of: try Kernel.importSTEP(data, feature: "Import1"))

        #expect(left.count == 6 && left.allSatisfy { isColour($0, red) })
        #expect(right.count == 6 && right.allSatisfy { isColour($0, red) })
    }

    @Test("A file without colours imports without face colours")
    func uncoloured() throws {
        let box = try Kernel.box(width: 10, depth: 10, height: 10)
        let data = try withTemporaryFile("plain.step") { url in
            try Exporter.writeSTEP(shape: box.shape, to: url)
            return try Data(contentsOf: url)
        }
        let solid = try Kernel.importSTEP(data, feature: "Import1")

        #expect(solid.faceColors.allSatisfy { $0 == nil })
    }

    /// A STEP file of one box whose top face has its own colour, written with Open CASCADE's XDE directly because
    /// `Kernel.writeSTEP` colours whole products.
    private func faceColouredBox() throws -> Data {
        let box = try Kernel.box(width: 10, depth: 10, height: 10)
        let document = try #require(Document.create())
        let label = document.addShape(box.shape, makeAssembly: false)
        document.node(at: label)?.setColor(OCCTSwift.Color(red: red.x, green: red.y, blue: red.z))
        let top = try #require(
            box.shape.subShapes(ofType: .face).first { Face($0)?.normal.map { $0.z > 0.9 } ?? false })
        document.setShapeColor(top, color: OCCTSwift.Color(red: blue.x, green: blue.y, blue: blue.z))
        return try withTemporaryFile("faces.step") { url in
            try Exporter.writeSTEPAssembly(document, to: url)
            return try Data(contentsOf: url)
        }
    }

    @Test("A face's own colour wins over its solid's")
    func faceColourOverridesSolid() throws {
        let solid = try Kernel.importSTEP(faceColouredBox(), feature: "Import1")
        let faces = try Kernel.topology(of: solid).faces
        let colours = solid.faceColors

        let blueFaces = faces.indices.filter { isColour(colours[$0], blue) }
        let redFaces = faces.indices.filter { isColour(colours[$0], red) }

        #expect(blueFaces.count == 1)
        #expect(faces[blueFaces[0]].normal.map { $0.z > 0.9 } == true)
        #expect(redFaces.count == 5)
    }

    @Test("A colour on the product's compound reaches its solids that have none of their own")
    func compoundColour() throws {
        let first = try Kernel.box(width: 10, depth: 10, height: 10)
        let second = try Kernel.box(
            width: 10, depth: 10, height: 10, placement: Placement(translation: SIMD3(20, 0, 0)))
        let compound = try #require(Shape.compound([first.shape, second.shape]))
        let document = try #require(Document.create())
        let label = document.addShape(compound, makeAssembly: false)
        document.node(at: label)?.setColor(OCCTSwift.Color(red: red.x, green: red.y, blue: red.z))
        let data = try withTemporaryFile("compound.step") { url in
            try Exporter.writeSTEPAssembly(document, to: url)
            return try Data(contentsOf: url)
        }

        let solid = try Kernel.importSTEP(data, feature: "Import1")

        #expect(solid.faceColors.count == 12)
        #expect(solid.faceColors.allSatisfy { isColour($0, red) })
    }

    @Test("An occurrence's own colour wins over its product's")
    func occurrenceOverridesProduct() throws {
        let box = try Kernel.box(width: 10, depth: 10, height: 10)
        let data = try stepData(
            products: [STEPProduct(name: "Block", bodies: [("Body1", box)], color: red)],
            occurrences: [
                STEPOccurrence(name: "A", product: 0, rotation: matrix_identity_double3x3, translation: .zero),
                STEPOccurrence(
                    name: "B", product: 0, rotation: matrix_identity_double3x3, translation: SIMD3(20, 0, 0),
                    color: blue),
            ])

        let (left, right) = try colours(of: try Kernel.importSTEP(data, feature: "Import1"))

        #expect(left.allSatisfy { isColour($0, red) })
        #expect(right.allSatisfy { isColour($0, blue) })
    }

    @Test("A product of several bodies colours every body")
    func multiBodyProduct() throws {
        let first = try Kernel.box(width: 10, depth: 10, height: 10)
        let second = try Kernel.box(
            width: 10, depth: 10, height: 10, placement: Placement(translation: SIMD3(20, 0, 0)))
        let data = try stepData(products: [
            STEPProduct(name: "Plate", bodies: [("A", first), ("B", second)], color: red)
        ])

        let solid = try Kernel.importSTEP(data, feature: "Import1")

        #expect(solid.faceColors.count == 12)
        #expect(try Kernel.topology(of: solid).faces.map(\.color) == solid.faceColors)
        #expect(solid.faceColors.allSatisfy { isColour($0, red) })
    }

    @Test("Colours follow their faces through booleans, transforms, patterns and mirrors")
    func coloursSurviveOperations() throws {
        let data = try twoColouredBoxes()
        let imported = try Kernel.importSTEP(data, feature: "Import1")

        let moved = try Kernel.transform(imported, by: Placement(translation: SIMD3(0, 0, 5)))
        #expect(try colours(of: moved).left.allSatisfy { isColour($0, red) })

        let notch = try Kernel.box(
            width: 4, depth: 4, height: 20, placement: Placement(translation: SIMD3(3, 3, -5)))
        let cut = try Kernel.boolean(.subtract, imported, notch, feature: "Cut1")
        let (cutLeft, cutRight) = try colours(of: cut)
        #expect(cutLeft.count > 6 && cutLeft.filter { isColour($0, red) }.count == 6)
        #expect(cutLeft.filter { $0 == nil }.count == cutLeft.count - 6)
        #expect(cutRight.count == 6 && cutRight.allSatisfy { isColour($0, blue) })

        let rounded = try Kernel.fillet(imported, edges: [0], radius: 1, feature: "Fillet1")
        #expect(rounded.faceColors.filter { isColour($0, red) }.count == 6)
        #expect(rounded.faceColors.filter { isColour($0, blue) }.count == 6)

        let copies = try Kernel.pattern(
            imported, copies: [Placement(translation: SIMD3(0, 40, 0))], feature: "Pattern1")
        #expect(copies.faceColors.filter { isColour($0, red) }.count == 12)
        #expect(copies.faceColors.filter { isColour($0, blue) }.count == 12)

        let mirrored = try Kernel.mirror(
            imported, planeOrigin: SIMD3(0, -1, 0), normal: SIMD3(0, 1, 0), feature: "Mirror1")
        #expect(mirrored.faceColors.filter { isColour($0, red) }.count == 12)
        #expect(mirrored.faceColors.filter { isColour($0, blue) }.count == 12)
    }

    /// A box whose faces 0 and 1 carry their own colours; the other four have none.
    private func boxWithTwoColouredFaces() throws -> Solid {
        let box = try Kernel.box(width: 10, depth: 20, height: 30)
        let palette = [box.faceNames[0][0]: red, box.faceNames[1][0]: blue]
        return Solid(shape: box.shape, faceNames: box.faceNames, palette: palette)
    }

    private let grey = SIMD3<Double>(0.5, 0.5, 0.5)

    @Test("A face's own colour survives a write and re-import; the other faces keep the product's colour")
    func faceColoursRoundTrip() throws {
        let source = try boxWithTwoColouredFaces()
        let data = try stepData(products: [STEPProduct(name: "Block", bodies: [("Body1", source)], color: grey)])

        let imported = try Kernel.importSTEP(data, feature: "Import1")

        // Same faces, same order as the source, because the file stores them as the shape holds them.
        let sourceFaces = try Kernel.topology(of: source).faces
        let importedFaces = try Kernel.topology(of: imported).faces
        #expect(importedFaces.count == sourceFaces.count)
        for (index, face) in sourceFaces.enumerated() {
            let match = try #require(importedFaces.firstIndex { simd_length($0.centroid - face.centroid) < 1e-6 })
            let expected = source.faceColors[index] ?? grey
            #expect(isColour(imported.faceColors[match], expected), "face \(index)")
        }
        #expect(imported.faceColors.filter { isColour($0, red) }.count == 1)
        #expect(imported.faceColors.filter { isColour($0, blue) }.count == 1)
        #expect(imported.faceColors.filter { isColour($0, grey) }.count == 4)
    }

    @Test("Face colours survive a write in a product of several bodies and an assembly occurrence")
    func faceColoursInAssembly() throws {
        let coloured = try boxWithTwoColouredFaces()
        let plain = try Kernel.box(
            width: 10, depth: 10, height: 10, placement: Placement(translation: SIMD3(40, 0, 0)))
        let data = try stepData(
            products: [STEPProduct(name: "Pair", bodies: [("A", coloured), ("B", plain)], color: grey)],
            occurrences: [
                STEPOccurrence(name: "One", product: 0, rotation: matrix_identity_double3x3, translation: .zero)
            ])

        let imported = try Kernel.importSTEP(data, feature: "Import1")

        #expect(imported.faceColors.count == 12)
        #expect(imported.faceColors.filter { isColour($0, red) }.count == 1)
        #expect(imported.faceColors.filter { isColour($0, blue) }.count == 1)
        #expect(imported.faceColors.filter { isColour($0, grey) }.count == 10)
    }

    @Test("Face colours stay on their faces when products are placed several times among other products")
    func faceColoursOnPlacedCopies() throws {
        let green = SIMD3<Double>(0.1, 0.8, 0.1)
        let coloured = try boxWithTwoColouredFaces()
        let plain = try Kernel.box(width: 10, depth: 10, height: 10)
        func place(_ name: String, _ product: Int, x: Double, turn: Double = 0) -> STEPOccurrence {
            STEPOccurrence(
                name: name, product: product, rotation: simd_double3x3(simd_quatd(angle: turn, axis: SIMD3(0, 0, 1))),
                translation: SIMD3(x, 0, 0))
        }
        let data = try stepData(
            products: [
                STEPProduct(name: "Coloured", bodies: [("Body1", coloured)], color: grey),
                STEPProduct(name: "Plain", bodies: [("Body1", plain)], color: green),
            ],
            occurrences: [place("A", 0, x: 0), place("B", 1, x: 50), place("C", 0, x: 100, turn: .pi / 2)])

        let imported = try Kernel.importSTEP(data, feature: "Import1")

        #expect(imported.faceColors.count == 18)
        #expect(imported.faceColors.filter { isColour($0, red) }.count == 2)
        #expect(imported.faceColors.filter { isColour($0, blue) }.count == 2)
        #expect(imported.faceColors.filter { isColour($0, grey) }.count == 8)
        #expect(imported.faceColors.filter { isColour($0, green) }.count == 6)
        // The one red face of each copy is on a copy of the coloured product, not the plain one between them.
        let faces = try Kernel.topology(of: imported).faces
        let redX = faces.indices.filter { isColour(imported.faceColors[$0], red) }.map { faces[$0].centroid.x }
        #expect(redX.allSatisfy { $0 < 40 || $0 > 70 })
    }

    @Test("Writing face colours adds no extra product to the file")
    func faceColoursAddNoProducts() throws {
        let source = try boxWithTwoColouredFaces()
        let plain = try stepData(products: [
            STEPProduct(
                name: "Block", bodies: [("Body1", try Kernel.box(width: 10, depth: 20, height: 30))], color: grey)
        ])
        let coloured = try stepData(products: [STEPProduct(name: "Block", bodies: [("Body1", source)], color: grey)])

        func contents(_ data: Data) throws -> STEPContents {
            try withTemporaryFile("check.step") { url in
                try data.write(to: url)
                return try Kernel.readSTEP(from: url)
            }
        }

        #expect(try contents(coloured).solids.count == contents(plain).solids.count)
        #expect(try contents(coloured).names == contents(plain).names)
    }

    @Test("The mesh groups triangles into one run per face colour, after the uncoloured ones")
    func meshColourRuns() throws {
        let data = try twoColouredBoxes()
        let imported = try Kernel.importSTEP(data, feature: "Import1")
        let drill = try Kernel.cylinder(
            radius: 2, height: 30, placement: Placement(translation: SIMD3(5, 5, -5)))
        let cut = try Kernel.boolean(.subtract, imported, drill, feature: "Cut1")

        let mesh = try Kernel.tessellate(cut)

        #expect(mesh.colorRuns.count == 2)
        #expect(mesh.colorRuns.map(\.color) == [SIMD3<Float>(red), SIMD3<Float>(blue)])
        let uncoloured = mesh.indices.count / 3 - mesh.colorRuns.reduce(0) { $0 + $1.triangleCount }
        #expect(uncoloured > 0)
        #expect(mesh.colorRuns[0].firstTriangle == uncoloured)
        #expect(mesh.colorRuns[1].firstTriangle == uncoloured + mesh.colorRuns[0].triangleCount)
        for (run, onLeft) in zip(mesh.colorRuns, [true, false]) {
            let triangles = mesh.indices[3 * run.firstTriangle..<3 * (run.firstTriangle + run.triangleCount)]
            let centreX = triangles.map { Double(mesh.positions[Int($0)].x) }.reduce(0, +) / Double(triangles.count)
            #expect((centreX < 15) == onLeft)
        }
    }

    @Test("A solid without colours has no colour runs")
    func plainMeshHasNoRuns() throws {
        let mesh = try Kernel.tessellate(Kernel.box(width: 1, depth: 1, height: 1))

        #expect(mesh.colorRuns.isEmpty)
    }
}
