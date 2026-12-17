import Foundation

public struct Feature: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var suppressed: Bool
    public var kind: FeatureKind

    public init(id: UUID = UUID(), name: String, suppressed: Bool = false, kind: FeatureKind) {
        self.id = id
        self.name = name
        self.suppressed = suppressed
        self.kind = kind
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        suppressed = try container.decodeIfPresent(Bool.self, forKey: .suppressed) ?? false
        kind = try container.decode(FeatureKind.self, forKey: .kind)
    }
}

public enum FeatureKind: Sendable, Hashable {
    case primitive(PrimitiveFeature)
    case boolean(BooleanFeature)
    case transform(TransformFeature)
    case fillet(FilletFeature)
    case chamfer(ChamferFeature)
    case shell(ShellFeature)
    case sketch(SketchFeature)
    case extrude(ExtrudeFeature)
    case revolve(RevolveFeature)
    case sweep(SweepFeature)
    case loft(LoftFeature)
    case pattern(PatternFeature)
    case mirror(MirrorFeature)
    case hole(HoleFeature)
    case stepImport(STEPImportFeature)
}

public struct PrimitiveFeature: Sendable, Hashable {
    public var shape: PrimitiveShape
    public var placement: Placement
    public var operation: SolidOperation

    public init(_ shape: PrimitiveShape, placement: Placement = .identity, operation: SolidOperation = .newBody) {
        self.shape = shape
        self.placement = placement
        self.operation = operation
    }
}

public enum PrimitiveShape: Sendable, Hashable {
    case box(width: Scalar, depth: Scalar, height: Scalar)
    case cylinder(radius: Scalar, height: Scalar)
    case sphere(radius: Scalar)
    case cone(bottomRadius: Scalar, topRadius: Scalar, height: Scalar)
    case torus(majorRadius: Scalar, minorRadius: Scalar)
}

public struct BooleanFeature: Sendable, Hashable {
    public var operation: BooleanOperation
    public var target: String
    public var tools: [String]

    public init(operation: BooleanOperation, target: String, tools: [String]) {
        self.operation = operation
        self.target = target
        self.tools = tools
    }
}

public struct TransformFeature: Sendable, Hashable {
    public var body: String
    public var placement: Placement

    public init(body: String, placement: Placement) {
        self.body = body
        self.placement = placement
    }
}

/// The solids of a STEP file, kept in the document so it rebuilds without the file.
public struct STEPImportFeature: Sendable, Hashable {
    /// The largest file an import takes, since the document carries its bytes (a third more as base64).
    public static let maximumSize = 20 << 20

    /// Why a file of `bytes` cannot be imported, or nil when it can.
    public static func sizeProblem(_ bytes: Int, file: String) -> String? {
        guard bytes > maximumSize else { return nil }
        let limit = ByteCountFormatter.string(fromByteCount: Int64(maximumSize), countStyle: .file)
        return "\(file) is larger than the import limit of \(limit)."
    }

    /// The name of the file the data came from.
    public var fileName: String
    /// The file's bytes.
    public var data: Data
    public var placement: Placement
    public var operation: SolidOperation

    public init(
        fileName: String, data: Data, placement: Placement = .identity, operation: SolidOperation = .newBody
    ) {
        self.fileName = fileName
        self.data = data
        self.placement = placement
        self.operation = operation
    }
}

/// Joins copies of a body to it, `count` in all with the original.
public struct PatternFeature: Sendable, Hashable {
    public var body: String
    public var layout: PatternLayout
    public var count: Scalar

    public init(body: String, layout: PatternLayout, count: Scalar) {
        self.body = body
        self.layout = layout
        self.count = count
    }
}

public enum PatternLayout: Sendable, Hashable {
    /// Each copy steps `spacing` mm further along `direction`.
    case linear(direction: Vector3, spacing: Scalar)
    /// The copies turn about the axis through `origin` along `axis`, counter-clockwise, over `angle` degrees: 360
    /// spreads them evenly around, a smaller angle puts the last copy at that angle.
    case circular(origin: Vector3, axis: Vector3, angle: Scalar)
}

/// Joins a body's mirror image across a plane to it.
public struct MirrorFeature: Sendable, Hashable {
    public var body: String
    public var plane: SketchPlane

    public init(body: String, plane: SketchPlane) {
        self.body = body
        self.plane = plane
    }
}

/// Drills holes into a planar face of a body, one at each position.
public struct HoleFeature: Sendable, Hashable {
    public var body: String
    public var face: GeometryReference
    /// Points in the face's plane, in the coordinates a sketch on that face would use.
    public var positions: [HolePosition]
    public var diameter: Scalar
    /// How deep each hole goes below the face; nil goes through the whole body.
    public var depth: Scalar?
    public var head: HoleHead

    public init(
        body: String, face: GeometryReference, positions: [HolePosition], diameter: Scalar, depth: Scalar? = nil,
        head: HoleHead = .plain
    ) {
        self.body = body
        self.face = face
        self.positions = positions
        self.diameter = diameter
        self.depth = depth
        self.head = head
    }
}

public struct HolePosition: Codable, Sendable, Hashable {
    public var x: Scalar
    public var y: Scalar

    public init(_ x: Scalar, _ y: Scalar) {
        self.x = x
        self.y = y
    }
}

/// What widens the top of each hole.
public enum HoleHead: Sendable, Hashable {
    case plain
    case counterbore(diameter: Scalar, depth: Scalar)
    /// A cone `diameter` wide at the face, with `angle` degrees between its sides.
    case countersink(diameter: Scalar, angle: Scalar)
}

/// Rounds the referenced edges of a body.
public struct FilletFeature: Sendable, Hashable {
    public var body: String
    public var edges: [GeometryReference]
    public var radius: Scalar

    public init(body: String, edges: [GeometryReference], radius: Scalar) {
        self.body = body
        self.edges = edges
        self.radius = radius
    }
}

/// Bevels the referenced edges of a body by the same distance on both faces.
public struct ChamferFeature: Sendable, Hashable {
    public var body: String
    public var edges: [GeometryReference]
    public var distance: Scalar

    public init(body: String, edges: [GeometryReference], distance: Scalar) {
        self.body = body
        self.edges = edges
        self.distance = distance
    }
}

/// Hollows a body, leaving walls `thickness` thick inside its outline and opening the referenced faces.
public struct ShellFeature: Sendable, Hashable {
    public var body: String
    public var faces: [GeometryReference]
    public var thickness: Scalar

    public init(body: String, faces: [GeometryReference], thickness: Scalar) {
        self.body = body
        self.faces = faces
        self.thickness = thickness
    }
}

public enum BooleanOperation: String, Codable, Sendable, Hashable, CaseIterable {
    case union, subtract, intersect
}

public enum SolidOperation: Sendable, Hashable {
    case newBody
    case join(String)
    case cut(String)
    case intersect(String)

    public var targetBody: String? {
        switch self {
        case .newBody: nil
        case .join(let body), .cut(let body), .intersect(let body): body
        }
    }

    var booleanOperation: BooleanOperation? {
        switch self {
        case .newBody: nil
        case .join: .union
        case .cut: .subtract
        case .intersect: .intersect
        }
    }
}

extension FeatureKind {
    var createsNewBody: Bool { solidOperation == .newBody }

    /// How a solid-making feature (primitive, extrude, revolve, import, sweep, loft) combines with earlier bodies.
    public var solidOperation: SolidOperation? {
        switch self {
        case .primitive(let primitive): primitive.operation
        case .extrude(let extrude): extrude.operation
        case .revolve(let revolve): revolve.operation
        case .stepImport(let stepImport): stepImport.operation
        case .sweep(let sweep): sweep.operation
        case .loft(let loft): loft.operation
        case .boolean, .transform, .fillet, .chamfer, .shell, .sketch, .pattern, .mirror, .hole: nil
        }
    }

    /// The sketches an extrude, revolve, sweep or loft uses, profile first.
    public var sketchReferences: [String] {
        switch self {
        case .extrude(let extrude): [extrude.sketch]
        case .revolve(let revolve): [revolve.sketch]
        case .sweep(let sweep): [sweep.sketch] + (sweep.path.sketch.map { [$0] } ?? [])
        case .loft(let loft): loft.sections.map(\.sketch)
        default: []
        }
    }

    func affectedBody(newBody: String?) -> String? {
        switch self {
        case .primitive, .extrude, .revolve, .stepImport, .sweep, .loft: solidOperation?.targetBody ?? newBody
        case .sketch: nil
        case .boolean(let boolean): boolean.target
        case .transform(let transform): transform.body
        case .fillet(let fillet): fillet.body
        case .chamfer(let chamfer): chamfer.body
        case .shell(let shell): shell.body
        case .pattern(let pattern): pattern.body
        case .mirror(let mirror): mirror.body
        case .hole(let hole): hole.body
        }
    }

    /// The face and edge references of a feature, in a fixed order.
    public var geometryReferences: [GeometryReference] {
        switch self {
        case .fillet(let fillet): fillet.edges
        case .chamfer(let chamfer): chamfer.edges
        case .shell(let shell): shell.faces
        case .hole(let hole): [hole.face]
        case .sketch(let sketch):
            if case .face(_, let face, _) = sketch.plane { [face] } else { [] }
        case .mirror(let mirror):
            if case .face(_, let face, _) = mirror.plane { [face] } else { [] }
        case .extrude(let extrude):
            if case .upToFace(_, let face) = extrude.extent { [face] } else { [] }
        case .revolve(let revolve):
            if case .edge(_, let edge) = revolve.axis { [edge] } else { [] }
        case .sweep(let sweep):
            if case .edges(_, let edges) = sweep.path { edges } else { [] }
        case .primitive, .boolean, .transform, .pattern, .stepImport, .loft: []
        }
    }

    /// Rewrites geometry references after the feature `old` was renamed to `new`.
    public mutating func renameFeatureReferences(_ old: String, to new: String) {
        func rename(_ references: [GeometryReference]) -> [GeometryReference] {
            references.map { $0.renamingFeature(old, to: new) }
        }
        switch self {
        case .fillet(var fillet):
            fillet.edges = rename(fillet.edges)
            self = .fillet(fillet)
        case .chamfer(var chamfer):
            chamfer.edges = rename(chamfer.edges)
            self = .chamfer(chamfer)
        case .shell(var shell):
            shell.faces = rename(shell.faces)
            self = .shell(shell)
        case .hole(var hole):
            hole.face = hole.face.renamingFeature(old, to: new)
            self = .hole(hole)
        case .sketch(var sketch):
            if case .face(let body, let face, let offset) = sketch.plane {
                sketch.plane = .face(body: body, face: face.renamingFeature(old, to: new), offset: offset)
            }
            self = .sketch(sketch)
        case .mirror(var mirror):
            if case .face(let body, let face, let offset) = mirror.plane {
                mirror.plane = .face(body: body, face: face.renamingFeature(old, to: new), offset: offset)
            }
            self = .mirror(mirror)
        case .extrude(var extrude):
            if extrude.sketch == old { extrude.sketch = new }
            if case .upToFace(let body, let face) = extrude.extent {
                extrude.extent = .upToFace(body: body, face: face.renamingFeature(old, to: new))
            }
            self = .extrude(extrude)
        case .revolve(var revolve):
            if revolve.sketch == old { revolve.sketch = new }
            if case .edge(let body, let edge) = revolve.axis {
                revolve.axis = .edge(body: body, edge: edge.renamingFeature(old, to: new))
            }
            self = .revolve(revolve)
        case .sweep(var sweep):
            if sweep.sketch == old { sweep.sketch = new }
            switch sweep.path {
            case .sketch(let sketch, let entities):
                sweep.path = .sketch(sketch == old ? new : sketch, entities: entities)
            case .edges(let body, let edges):
                sweep.path = .edges(body: body, edges: rename(edges))
            }
            self = .sweep(sweep)
        case .loft(var loft):
            for index in loft.sections.indices where loft.sections[index].sketch == old {
                loft.sections[index].sketch = new
            }
            self = .loft(loft)
        case .primitive, .boolean, .transform, .pattern, .stepImport:
            break
        }
    }
}
