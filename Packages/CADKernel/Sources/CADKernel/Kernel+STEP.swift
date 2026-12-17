import Foundation
import OCCTSwift
import Synchronization
import simd

/// A part written once to a STEP file: its bodies at the part's own coordinates.
public struct STEPProduct: @unchecked Sendable {
    public var name: String
    public var bodies: [(name: String, solid: Solid)]
    /// Red, green and blue in 0…1.
    public var color: SIMD3<Double>

    public init(name: String, bodies: [(name: String, solid: Solid)], color: SIMD3<Double>) {
        self.name = name
        self.bodies = bodies
        self.color = color
    }
}

/// A product placed in the assembly by a rotation followed by a translation (mm).
public struct STEPOccurrence: Sendable {
    public var name: String
    public var product: Int
    public var rotation: simd_double3x3
    public var translation: SIMD3<Double>
    /// Overrides the product's colour for this occurrence; red, green and blue in 0…1.
    public var color: SIMD3<Double>?

    public init(
        name: String, product: Int, rotation: simd_double3x3, translation: SIMD3<Double>, color: SIMD3<Double>? = nil
    ) {
        self.name = name
        self.product = product
        self.rotation = rotation
        self.translation = translation
        self.color = color
    }
}

/// What a STEP file holds, read back through Open CASCADE.
public struct STEPContents: @unchecked Sendable {
    /// Every solid, placed in the file's coordinates.
    public let solids: [Solid]
    /// The name of every node in the product tree, depth first.
    public let names: [String]
    /// The colour of every coloured node.
    public let colors: [SIMD3<Double>]
    /// The colour of each named node that has one; an occurrence shows its own colour, else its product's.
    public let namedColors: [String: SIMD3<Double>]
}

extension Kernel {
    /// Writes the products with their names and colours, in millimetres. Without occurrences each product is a free
    /// shape; otherwise one assembly named `name` places them, and each product's geometry is written once.
    public static func writeSTEP(
        products: [STEPProduct], occurrences: [STEPOccurrence], name: String, to url: URL
    ) throws {
        try OCCTSerial.withLock {
            guard let document = Document.create() else { throw KernelError.operationFailed("write the STEP file") }
            var productLabels: [Int64] = []
            for product in products {
                try productLabels.append(add(product, to: document))
            }
            if !occurrences.isEmpty {
                let root = document.newShapeLabel()
                try setName(root, name, in: document)
                for occurrence in occurrences {
                    guard productLabels.indices.contains(occurrence.product) else {
                        throw KernelError.operationFailed("place \(occurrence.name): it has no product")
                    }
                    let component = document.addComponent(
                        assemblyLabelId: root, shapeLabelId: productLabels[occurrence.product],
                        matrix: rowMajor(occurrence.rotation, occurrence.translation)
                    )
                    try setName(component, occurrence.name, in: document)
                    if let color = occurrence.color {
                        document.node(at: component)?.setColor(
                            OCCTSwift.Color(red: color.x, green: color.y, blue: color.z))
                    }
                }
            }
            document.updateAssemblies()
            do {
                try Exporter.writeSTEPAssembly(document, to: url)
            } catch {
                throw KernelError.operationFailed("write the STEP file \(url.lastPathComponent)")
            }
        }
    }

    public static func readSTEP(from url: URL) throws -> STEPContents {
        try OCCTSerial.withLock {
            let document: Document
            let shape: Shape
            do {
                document = try Document.loadSTEP(from: url)
                shape = try Shape.loadSTEP(from: url)
            } catch {
                throw KernelError.operationFailed("read the STEP file \(url.lastPathComponent)")
            }
            var names: [String] = []
            var colors: [SIMD3<Double>] = []
            var namedColors: [String: SIMD3<Double>] = [:]
            func walk(_ node: AssemblyNode) {
                let name = node.name ?? ""
                if !name.isEmpty {
                    names.append(name)
                }
                if let color = node.color {
                    colors.append(SIMD3(color.red, color.green, color.blue))
                    if !name.isEmpty { namedColors[name] = SIMD3(color.red, color.green, color.blue) }
                }
                node.children.forEach(walk)
            }
            document.rootNodes.forEach(walk)
            for shape in document.allShapes() {
                if let color = document.shapeColor(shape) {
                    colors.append(SIMD3(color.red, color.green, color.blue))
                }
            }
            return STEPContents(
                solids: shape.solids.map { Solid(shape: $0, feature: "STEP") }, names: names, colors: colors,
                namedColors: namedColors)
        }
    }

    /// Every solid in STEP data as one body, scaled to millimetres from the file's own unit and then placed. Its faces
    /// are named `<feature>.face[<n>]` in file order.
    public static func importSTEP(_ data: Data, placement: Placement = .identity, feature: String = "Import") throws
        -> Solid
    {
        try validate(placement)
        let shape = try importedShape(data)
        return try OCCTSerial.withLock { Solid(shape: try placed(shape, placement), feature: feature) }
    }

    /// The last few imports, because every rebuild replays them and parsing STEP is slow.
    private static let importCache = Mutex<[(data: Data, shape: Shape)]>([])

    private static func importedShape(_ data: Data) throws -> Shape {
        if let shape = importCache.withLock({ $0.first { $0.data == data }?.shape }) { return shape }
        let url = FileManager.default.temporaryDirectory.appending(path: "cadkernel-import-\(UUID().uuidString).step")
        do {
            try data.write(to: url)
        } catch {
            throw KernelError.operationFailed("read the STEP data")
        }
        defer { try? FileManager.default.removeItem(at: url) }
        let shape = try OCCTSerial.withLock {
            let solids: [Shape]
            do {
                solids = try Shape.loadSTEP(from: url, unitInMeters: 0.001).solids
            } catch {
                throw KernelError.operationFailed("read the STEP data")
            }
            guard !solids.isEmpty else { throw KernelError.operationFailed("find a solid in the STEP data") }
            guard let shape = solids.count == 1 ? solids[0] : Shape.compound(solids) else {
                throw KernelError.operationFailed("combine the solids of the STEP data")
            }
            return shape
        }
        importCache.withLock { cache in
            cache.insert((data, shape), at: 0)
            cache = Array(cache.prefix(4))
        }
        return shape
    }

    private static func add(_ product: STEPProduct, to document: Document) throws -> Int64 {
        let color = OCCTSwift.Color(red: product.color.x, green: product.color.y, blue: product.color.z)
        guard product.bodies.count != 1 else {
            let label = document.addShape(product.bodies[0].solid.shape, makeAssembly: false)
            try setName(label, product.name, in: document)
            document.node(at: label)?.setColor(color)
            return label
        }
        let label = document.newShapeLabel()
        try setName(label, product.name, in: document)
        for body in product.bodies {
            let bodyLabel = document.addShape(body.solid.shape, makeAssembly: false)
            try setName(bodyLabel, body.name, in: document)
            document.node(at: bodyLabel)?.setColor(color)
            let component = document.addComponent(
                assemblyLabelId: label, shapeLabelId: bodyLabel,
                matrix: rowMajor(matrix_identity_double3x3, .zero)
            )
            try setName(component, body.name, in: document)
        }
        return label
    }

    private static func setName(_ label: Int64, _ name: String, in document: Document) throws {
        guard label >= 0, let node = document.node(at: label), node.setName(name) else {
            throw KernelError.operationFailed("write \(name) to the STEP file")
        }
    }

    /// The rotation re-orthonormalised, because Open CASCADE refuses a placement that is not exactly rigid.
    private static func rowMajor(_ rotation: simd_double3x3, _ translation: SIMD3<Double>) -> [Double] {
        let r = simd_double3x3(simd_normalize(simd_quatd(rotation)))
        return [
            r[0][0], r[1][0], r[2][0],
            r[0][1], r[1][1], r[2][1],
            r[0][2], r[1][2], r[2][2],
            translation.x, translation.y, translation.z,
        ]
    }
}
