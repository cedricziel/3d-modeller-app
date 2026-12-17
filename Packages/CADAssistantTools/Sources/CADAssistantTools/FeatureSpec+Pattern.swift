import CADModel
import SwiftUIAssistant

extension FeatureSpec {
    static let patternKeys = ["layout", "direction", "origin", "plane"]
    static let layouts = ["linear", "circular"]
    static let basePlanes = SketchBasePlane.allCases.map(\.rawValue)

    var patternKeysGiven: [String] {
        [
            ("layout", layout != nil), ("direction", !direction.isEmpty), ("origin", !origin.isEmpty),
            ("plane", plane != nil),
        ].filter(\.1).map(\.0)
    }

    mutating func readPatternFields(_ arguments: Arguments) throws(ToolError) {
        layout = try arguments.string("layout")
        direction = try Self.axis(arguments["direction"], "direction")
        origin = try Self.vector(arguments["origin"], "origin")
        plane = try arguments.string("plane")
    }

    mutating func setPattern(_ pattern: PatternFeature) {
        (type, body) = ("pattern", pattern.body)
        switch pattern.layout {
        case .linear(let direction, let spacing):
            layout = "linear"
            self.direction = Self.components(direction)
            dimensions = ["count": pattern.count, "spacing": spacing]
        case .circular(let origin, let axis, let angle):
            layout = "circular"
            (self.origin, direction) = (Self.components(origin), Self.components(axis))
            dimensions = ["count": pattern.count, "angle": angle]
        }
    }

    mutating func setMirror(_ mirror: MirrorFeature) {
        (type, body) = ("mirror", mirror.body)
        switch mirror.plane {
        case .base(let base, let offset): (plane, dimensions) = (base.rawValue, ["offset": offset])
        case .face(let owner, let reference, let offset):
            (face, referenceBody, dimensions) = (reference, owner, ["offset": offset])
        }
    }

    func patternKind(given: FeatureSpec) throws(ToolError) -> FeatureKind {
        try given.reject(placement: true, operation: true, tools: true, references: true, type: "pattern")
        try given.rejectKeys(["plane": given.plane != nil], type: "a pattern")
        guard let body else { throw ToolError("A pattern needs 'body', the body to copy.") }
        guard let count = dimensions["count"] else {
            throw ToolError("A pattern needs 'count', how many there are with the original, at least 2.")
        }
        let layoutName = layout ?? "linear"
        switch layoutName {
        case "linear":
            try given.rejectKeys(["origin": !given.origin.isEmpty], type: "a linear pattern")
            try given.rejectDimensions(except: "count", "spacing", type: "a linear pattern")
            guard !direction.isEmpty else {
                throw ToolError("A linear pattern needs 'direction', the way the copies step, such as {\"x\": 1}.")
            }
            guard let spacing = dimensions["spacing"] else {
                throw ToolError("A linear pattern needs 'spacing', the distance between neighbours in mm.")
            }
            return .pattern(
                PatternFeature(
                    body: body, layout: .linear(direction: Self.vector3(direction), spacing: spacing), count: count))
        case "circular":
            try given.rejectDimensions(except: "count", "angle", type: "a circular pattern")
            let axis = direction.isEmpty ? Vector3(0, 0, 1) : Self.vector3(direction)
            return .pattern(
                PatternFeature(
                    body: body,
                    layout: .circular(origin: Self.vector3(origin), axis: axis, angle: dimensions["angle"] ?? 360),
                    count: count))
        default:
            throw ToolError("'layout' is one of \(Self.layouts.joined(separator: ", ")), not '\(layoutName)'.")
        }
    }

    func mirrorKind(given: FeatureSpec) throws(ToolError) -> FeatureKind {
        try given.reject(placement: true, operation: true, tools: true, references: true, type: "mirror")
        try given.rejectKeys(
            ["layout": given.layout != nil, "direction": !given.direction.isEmpty, "origin": !given.origin.isEmpty],
            type: "a mirror")
        try given.rejectDimensions(except: "offset", type: "a mirror")
        guard let body else { throw ToolError("A mirror needs 'body', the body to mirror.") }
        let offset = dimensions["offset"] ?? 0
        if given.plane != nil && given.face != nil {
            throw ToolError("A mirror takes 'plane' or 'face', not both.")
        }
        if let plane {
            try given.rejectKeys(["referenceBody": given.referenceBody != nil], type: "a mirror across a base plane")
            guard let base = SketchBasePlane(rawValue: plane.uppercased()) else {
                throw ToolError("'plane' is one of \(Self.basePlanes.joined(separator: ", ")), not '\(plane)'.")
            }
            return .mirror(MirrorFeature(body: body, plane: .base(base, offset: offset)))
        }
        guard let face else {
            throw ToolError(
                "A mirror needs 'plane' (\(Self.basePlanes.joined(separator: ", "))) or 'face', a planar face name.")
        }
        return .mirror(
            MirrorFeature(body: body, plane: .face(body: referenceBody ?? body, face: face, offset: offset)))
    }

    private static func components(_ vector: Vector3) -> [String: Scalar] {
        ["x": vector.x, "y": vector.y, "z": vector.z]
    }

    private static func vector3(_ components: [String: Scalar]) -> Vector3 {
        Vector3(components["x"] ?? 0, components["y"] ?? 0, components["z"] ?? 0)
    }
}
