import CADModel
import Foundation

/// What the viewport draws: each part's own bodies at the origin, or the assembly's placed instances.
enum ViewportContent: String, CaseIterable, Identifiable {
    case parts
    case assembly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .parts: "Parts"
        case .assembly: "Assembly"
        }
    }

    static func automatic(for document: CADDocument) -> ViewportContent {
        document.instances.isEmpty ? .parts : .assembly
    }

    /// The content that shows the selection: a feature's part, or the assembly for an instance or a joint.
    static func following(selection: UUID?, in document: CADDocument) -> ViewportContent? {
        guard let selection else { return nil }
        if document.instances.contains(where: { $0.id == selection }) { return .assembly }
        if document.joints.contains(where: { $0.id == selection }) { return .assembly }
        if document.feature(id: selection) != nil { return .parts }
        return nil
    }
}

struct DisplayBody: Equatable {
    let name: String
    let mesh: BodyMesh
    let metrics: BodyMetrics?
    var appearance: Appearance?
}

extension RebuildResult {
    /// The meshes the content shows, each named after its body or instance.
    func displayBodies(_ content: ViewportContent) -> [DisplayBody] {
        let bodies: [(String, BodyResult, Appearance?)] =
            switch content {
            case .parts: parts.flatMap { part in part.bodies.map { ($0.name, $0, part.appearance) } }
            case .assembly:
                (assembly?.instances ?? []).flatMap { instance in
                    instance.bodies.map {
                        (
                            instance.bodies.count > 1 ? "\(instance.name)/\($0.name)" : instance.name, $0,
                            instance.appearance
                        )
                    }
                }
            }
        return bodies.compactMap { name, body, appearance in
            guard let mesh = body.mesh, mesh.triangleCount > 0 else { return nil }
            return DisplayBody(name: name, mesh: mesh, metrics: body.metrics, appearance: appearance)
        }
    }
}

/// What the status pill counts for the content the viewport shows: in the assembly the placed instances and the
/// bodies and triangles they draw, in the parts view the parts' own bodies.
struct ViewportStatistics: Equatable {
    /// Placed instances that draw something; nil in the parts view.
    var instances: Int?
    var bodies: Int
    var triangles: Int

    init(instances: Int?, bodies: Int, triangles: Int) {
        self.instances = instances
        self.bodies = bodies
        self.triangles = triangles
    }

    init(_ result: RebuildResult, content: ViewportContent) {
        switch content {
        case .parts:
            self.init(instances: nil, bodies: result.bodies.count, triangles: result.triangleCount)
        case .assembly:
            let drawing = (result.assembly?.instances ?? []).filter { !$0.bodies.isEmpty }
            let drawn = result.displayBodies(.assembly)
            self.init(
                instances: drawing.count, bodies: drawn.count,
                triangles: drawn.reduce(0) { $0 + $1.mesh.triangleCount })
        }
    }

    var instanceLabel: String? { instances.map { Self.count($0, "instance", "instances") } }
    var bodyLabel: String { Self.count(bodies, "body", "bodies") }
    var triangleLabel: String { Self.count(triangles, "triangle", "triangles") }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }
}
