import CADModel
import SwiftUIAssistant

extension FeatureSpec {
    static let holeKeys = ["positions", "head"]
    static let headKinds = ["plain", "counterbore", "countersink"]

    var holeKeysGiven: [String] {
        [("positions", positions != nil), ("head", head != nil)].filter(\.1).map(\.0)
    }

    mutating func readHoleFields(_ arguments: Arguments) throws(ToolError) {
        if let items = try arguments.array("positions") {
            positions = try items.enumerated().map { (index, item) throws(ToolError) in
                let pair = item.arrayValue.map { JSONValue.array($0 + [.number(0)]) } ?? item
                let point = try Self.vector(pair, "positions[\(index)]")
                guard let x = point["x"], let y = point["y"], point["z"].map({ $0 == .number(0) }) ?? true else {
                    throw ToolError(
                        "Each of 'positions' is a point {\"x\": …, \"y\": …} or [x, y] in the face's plane.")
                }
                return HolePosition(x, y)
            }
        }
        if let object = try arguments.object("head") { head = try Self.head(object) }
    }

    private static func head(_ object: [String: JSONValue]) throws(ToolError) -> HoleHead {
        let arguments = try Arguments(object, allowed: ["kind", "diameter", "depth", "angle"])
        let kind = try arguments.string("kind") ?? ""
        switch kind {
        case "plain":
            return .plain
        case "counterbore":
            guard let diameter = try arguments.scalar("diameter"), let depth = try arguments.scalar("depth") else {
                throw ToolError("A counterbore head needs 'diameter' and 'depth' in mm.")
            }
            if arguments.has("angle") { throw ToolError("A counterbore head does not take 'angle'.") }
            return .counterbore(diameter: diameter, depth: depth)
        case "countersink":
            guard let diameter = try arguments.scalar("diameter") else {
                throw ToolError("A countersink head needs 'diameter' in mm, its width at the face.")
            }
            if arguments.has("depth") { throw ToolError("A countersink head does not take 'depth'.") }
            return .countersink(diameter: diameter, angle: try arguments.scalar("angle") ?? 90)
        default:
            throw ToolError("'head.kind' is one of \(headKinds.joined(separator: ", ")).")
        }
    }

    mutating func setHole(_ hole: HoleFeature) {
        (type, body, face, positions, head) = ("hole", hole.body, hole.face, hole.positions, hole.head)
        dimensions = ["diameter": hole.diameter]
        if let depth = hole.depth { dimensions["depth"] = depth } else { extent = "throughAll" }
    }

    func holeKind(given: FeatureSpec) throws(ToolError) -> FeatureKind {
        try given.reject(placement: true, operation: true, tools: true, references: true, type: "hole")
        try given.rejectDimensions(except: "diameter", "depth", type: "a hole")
        if let extent = given.extent, extent != "throughAll" {
            throw ToolError("A hole's 'extent' can only be throughAll; give 'depth' for a blind hole.")
        }
        if given.extent != nil, given.dimensions["depth"] != nil {
            throw ToolError("A hole takes 'depth' or extent throughAll, not both.")
        }
        guard let body else { throw ToolError("A hole needs 'body', the body to drill.") }
        guard let face else {
            throw ToolError(
                "A hole needs 'face', a planar face of 'body' to drill into; call find_geometry to see them.")
        }
        guard let positions, !positions.isEmpty else {
            throw ToolError("A hole needs 'positions', a non-empty list of points in the face's plane.")
        }
        guard let diameter = dimensions["diameter"] else { throw ToolError("A hole needs 'diameter' in mm.") }
        let through =
            given.extent == "throughAll"
            || (given.dimensions["depth"] == nil && (extent == "throughAll" || dimensions["depth"] == nil))
        return .hole(
            HoleFeature(
                body: body, face: face, positions: positions, diameter: diameter,
                depth: through ? nil : dimensions["depth"], head: head ?? .plain))
    }
}
