import CADModel
import Foundation
import Synchronization
import simd

struct FakeBody: Sendable, Equatable {
    var volume: Double
    var topology = BodyTopology(faces: [], edges: [])
    var bounds: Bounds?
}

extension BodyTopology {
    /// The faces and edges of an axis-aligned box from `origin` to `origin + size`, named `<feature>.<role>`.
    static func box(_ feature: String, origin: SIMD3<Double> = .zero, size: SIMD3<Double>) -> BodyTopology {
        let roles: [(String, SIMD3<Double>)] = [
            ("left", SIMD3(-1, 0, 0)), ("right", SIMD3(1, 0, 0)), ("front", SIMD3(0, -1, 0)),
            ("back", SIMD3(0, 1, 0)), ("bottom", SIMD3(0, 0, -1)), ("top", SIMD3(0, 0, 1)),
        ]
        let centre = origin + size / 2
        let faces = roles.map { role, normal in
            FaceDescriptor(
                names: ["\(feature).\(role)"], surface: .plane, centroid: centre + normal * size / 2,
                area: 1, normal: normal)
        }
        var edges: [EdgeDescriptor] = []
        for a in faces.indices {
            for b in faces.indices where a < b && abs(simd_dot(faces[a].normal!, faces[b].normal!)) < 0.5 {
                let (na, nb) = (faces[a].normal!, faces[b].normal!)
                let midpoint = centre + (na + nb) * size / 2
                let direction = simd_cross(na, nb)
                let half = abs(direction) * size / 2
                edges.append(
                    EdgeDescriptor(
                        faces: [a, b], curve: .line, length: simd_length(abs(direction) * size),
                        start: midpoint - half, end: midpoint + half, midpoint: midpoint, direction: abs(direction)))
            }
        }
        return BodyTopology(faces: faces, edges: edges)
    }

    static func + (lhs: BodyTopology, rhs: BodyTopology) -> BodyTopology {
        let offset = lhs.faces.count
        let shifted = rhs.edges.map { edge in
            var edge = edge
            edge.faces = edge.faces.map { $0 + offset }
            return edge
        }
        return BodyTopology(faces: lhs.faces + rhs.faces, edges: lhs.edges + shifted)
    }
}

struct FakeKernelError: Error, CustomStringConvertible {
    let description: String
}

final class FakeKernel: GeometryKernel {
    private let log = Mutex<[String]>([])
    private let mainThreadCalls = Mutex(0)
    let onCall: @Sendable (String) -> Void

    init(onCall: @escaping @Sendable (String) -> Void = { _ in }) {
        self.onCall = onCall
    }

    var calls: [String] {
        log.withLock { $0 }
    }

    var callsOnMainThread: Int {
        mainThreadCalls.withLock { $0 }
    }

    private func record(_ call: String) {
        log.withLock { $0.append(call) }
        if Thread.isMainThread {
            mainThreadCalls.withLock { $0 += 1 }
        }
        onCall(call)
    }

    private static func text(_ p: ResolvedPlacement) -> String {
        let t = p.translation
        let a = p.rotationAxis
        return "@(\(Scalar.number(t.x)),\(Scalar.number(t.y)),\(Scalar.number(t.z)))"
            + " \(Scalar.number(p.rotationDegrees))°(\(Scalar.number(a.x)),\(Scalar.number(a.y)),\(Scalar.number(a.z)))"
    }

    private static func requirePositive(_ values: Double...) throws {
        guard values.allSatisfy({ $0 > 0 }) else { throw FakeKernelError(description: "dimensions must be positive") }
    }

    func box(width: Double, depth: Double, height: Double, placement: ResolvedPlacement, feature: String) throws
        -> FakeBody
    {
        record("box \(Scalar.number(width))x\(Scalar.number(depth))x\(Scalar.number(height)) \(Self.text(placement))")
        try Self.requirePositive(width, depth, height)
        let size = SIMD3(width, depth, height)
        return FakeBody(
            volume: width * depth * height, topology: .box(feature, origin: placement.translation, size: size),
            bounds: Bounds(min: placement.translation, max: placement.translation + size))
    }

    func cylinder(radius: Double, height: Double, placement: ResolvedPlacement, feature: String) throws -> FakeBody {
        record("cylinder r\(Scalar.number(radius)) h\(Scalar.number(height)) \(Self.text(placement))")
        try Self.requirePositive(radius, height)
        let side = FaceDescriptor(
            names: ["\(feature).side"], surface: .cylinder, centroid: placement.translation, area: 1,
            axisOrigin: placement.translation, axis: SIMD3(0, 0, 1), radius: radius)
        return FakeBody(volume: 100 * radius * radius * height, topology: BodyTopology(faces: [side], edges: []))
    }

    func sphere(radius: Double, placement _: ResolvedPlacement, feature _: String) throws -> FakeBody {
        record("sphere r\(Scalar.number(radius))")
        try Self.requirePositive(radius)
        return FakeBody(volume: 1000 * radius)
    }

    func cone(
        bottomRadius: Double, topRadius: Double, height: Double, placement _: ResolvedPlacement, feature _: String
    ) throws -> FakeBody {
        record("cone")
        guard bottomRadius != topRadius else { throw FakeKernelError(description: "cone radii must differ") }
        return FakeBody(volume: height)
    }

    func torus(majorRadius: Double, minorRadius: Double, placement _: ResolvedPlacement, feature _: String) throws
        -> FakeBody
    {
        record("torus")
        return FakeBody(volume: majorRadius * minorRadius)
    }

    func boolean(_ operation: BooleanOperation, _ target: FakeBody, _ tool: FakeBody, feature _: String) throws
        -> FakeBody
    {
        record("\(operation.rawValue) \(Scalar.number(target.volume)) \(Scalar.number(tool.volume))")
        let volume =
            switch operation {
            case .union: target.volume + tool.volume
            case .subtract: target.volume - tool.volume
            case .intersect: min(target.volume, tool.volume)
            }
        guard volume > 0 else { throw FakeKernelError(description: "The operation left no solid") }
        return FakeBody(volume: volume, topology: target.topology + tool.topology, bounds: target.bounds)
    }

    func transform(_ body: FakeBody, by placement: ResolvedPlacement) throws -> FakeBody {
        record("transform \(Scalar.number(body.volume)) \(Self.text(placement))")
        guard placement.translation.x.isFinite, placement.translation.y.isFinite, placement.translation.z.isFinite
        else { throw FakeKernelError(description: "the placement is not finite") }
        return body
    }

    /// Records the call; each copy adds the body's volume and faces.
    func pattern(_ body: FakeBody, copies: [ResolvedPlacement], feature: String) throws -> FakeBody {
        record("pattern \(Scalar.number(body.volume)) x\(copies.count + 1) as \(feature)")
        var result = body
        result.volume *= Double(copies.count + 1)
        return result
    }

    func mirror(_ body: FakeBody, planeOrigin: SIMD3<Double>, normal: SIMD3<Double>, feature: String) throws
        -> FakeBody
    {
        record("mirror \(Scalar.number(body.volume)) as \(feature)")
        var result = body
        result.volume *= 2
        return result
    }

    /// Records the call; each selected edge adds a face `<feature>.face[i]` and takes one unit of volume.
    func fillet(_ body: FakeBody, edges: [Int], radius: Double, feature: String) throws -> FakeBody {
        try dressUp("fillet", body, edges, radius, feature)
    }

    func chamfer(_ body: FakeBody, edges: [Int], distance: Double, feature: String) throws -> FakeBody {
        try dressUp("chamfer", body, edges, distance, feature)
    }

    func shell(_ body: FakeBody, faces: [Int], thickness: Double, feature: String) throws -> FakeBody {
        record("shell \(faces) t\(Scalar.number(thickness)) as \(feature)")
        try Self.requirePositive(thickness)
        var result = body
        result.volume -= thickness
        result.topology.faces = body.topology.faces.enumerated().filter { !faces.contains($0.offset) }.map(\.element)
        result.topology.edges = []
        return result
    }

    private func dressUp(_ name: String, _ body: FakeBody, _ edges: [Int], _ size: Double, _ feature: String) throws
        -> FakeBody
    {
        record("\(name) \(edges) \(Scalar.number(size)) as \(feature)")
        try Self.requirePositive(size)
        guard size < 100 else { throw FakeKernelError(description: "\(name) is too large for the edges") }
        var result = body
        result.volume -= Double(edges.count)
        result.topology.faces += edges.indices.map { index in
            FaceDescriptor(
                names: ["\(feature).face[\(index)]"], surface: .cylinder,
                centroid: body.topology.edges[edges[index]].midpoint,
                area: 1, radius: size)
        }
        result.topology.edges = body.topology.edges.enumerated().filter { !edges.contains($0.offset) }.map(\.element)
        return result
    }

    /// Records the regions, the offsets and the curve names; each curve becomes a side face.
    func extrude(_ profile: SketchProfile, from: Double, to: Double, feature: String) throws -> FakeBody {
        let curves = profile.regions.flatMap { $0.outer + $0.holes.flatMap(\.self) }.map(\.entity)
        record(
            "extrude \(profile.regions.count) regions \(Scalar.number(from))...\(Scalar.number(to)) as \(feature): "
                + curves.joined(separator: ", "))
        return FakeBody(volume: abs(to - from), topology: Self.sides(curves, feature))
    }

    func revolve(
        _ profile: SketchProfile, axisOrigin: SIMD3<Double>, axisDirection: SIMD3<Double>, angleDegrees: Double,
        feature: String
    ) throws -> FakeBody {
        func text(_ v: SIMD3<Double>) -> String {
            "(\(Scalar.number(v.x)),\(Scalar.number(v.y)),\(Scalar.number(v.z)))"
        }
        record(
            "revolve \(profile.regions.count) regions about \(text(axisOrigin)) along \(text(axisDirection)) "
                + "by \(Scalar.number(angleDegrees)) as \(feature)")
        let curves = profile.regions.flatMap { $0.outer + $0.holes.flatMap(\.self) }.map(\.entity)
        return FakeBody(volume: angleDegrees, topology: Self.sides(curves, feature))
    }

    /// Records the regions, the path and the curve names; each curve becomes a side face.
    func sweep(_ profile: SketchProfile, along path: [PathSegment], feature: String) throws -> FakeBody {
        func text(_ v: SIMD3<Double>) -> String {
            "(\(Scalar.number(v.x)),\(Scalar.number(v.y)),\(Scalar.number(v.z)))"
        }
        let segments = path.map { segment in
            switch segment {
            case .line(let a, let b): "line \(text(a))-\(text(b))"
            case .arc(let a, let m, let b): "arc \(text(a))-\(text(m))-\(text(b))"
            case .circle(let c, let n, let r): "circle \(text(c)) \(text(n)) r\(Scalar.number(r))"
            }
        }
        let curves = profile.regions.flatMap { $0.outer + $0.holes.flatMap(\.self) }.map(\.entity)
        record(
            "sweep \(profile.regions.count) regions along \(segments.joined(separator: ", ")) as \(feature): "
                + curves.joined(separator: ", "))
        return FakeBody(volume: Double(path.count), topology: Self.sides(curves, feature))
    }

    /// Records each section's curve names; the first section's curves become side faces.
    func loft(_ sections: [SketchProfile], ruled: Bool, feature: String) throws -> FakeBody {
        let curves = sections.map { section in
            section.regions.flatMap { $0.outer + $0.holes.flatMap(\.self) }.map(\.entity)
        }
        record(
            "loft \(ruled ? "ruled" : "smooth") through "
                + curves.map { $0.joined(separator: ", ") }.joined(separator: " | ") + " as \(feature)")
        return FakeBody(volume: Double(sections.count), topology: Self.sides(curves[0], feature))
    }

    private static func sides(_ curves: [String], _ feature: String) -> BodyTopology {
        BodyTopology(
            faces: curves.map {
                FaceDescriptor(names: ["\(feature).side[\($0)]"], surface: .plane, centroid: .zero, area: 1)
            }, edges: [])
    }

    /// Reads data of the form `volume <n>`; anything else is not STEP.
    func importSTEP(_ data: Data, placement: ResolvedPlacement, feature: String) throws -> FakeBody {
        record("import \(data.count) bytes \(Self.text(placement)) as \(feature)")
        let text = String(decoding: data, as: UTF8.self)
        guard text.hasPrefix("volume "), let volume = Double(text.dropFirst(7)) else {
            throw FakeKernelError(description: "not STEP data")
        }
        return FakeBody(volume: volume)
    }

    func topology(of body: FakeBody) throws -> BodyTopology {
        body.topology
    }

    func metrics(of body: FakeBody) throws -> BodyMetrics {
        BodyMetrics(
            volume: body.volume, boundsMin: .zero, boundsMax: SIMD3(1, 1, 1),
            faceCount: 6, solidCount: 1, isValid: true, isClosed: true
        )
    }

    func mesh(of body: FakeBody, tolerance: Double) throws -> BodyMesh {
        record("mesh tolerance \(tolerance)")
        return try mesh(of: body)
    }

    func mesh(of _: FakeBody) throws -> BodyMesh {
        onCall("mesh")
        return BodyMesh(
            positions: [.zero, SIMD3(1, 0, 0), SIMD3(0, 1, 0)], normals: Array(repeating: SIMD3(0, 0, 1), count: 3),
            indices: [0, 1, 2]
        )
    }

    /// Bodies are one unit apart per unit of volume difference, so tests can tell operands apart.
    func distance(_ a: GeometryOperand<FakeBody>, _ b: GeometryOperand<FakeBody>) throws -> DistanceMeasurement {
        record("distance")
        return DistanceMeasurement(distance: abs(Self.volume(a) - Self.volume(b)), pointA: .zero, pointB: .zero)
    }

    func bounds(of operand: GeometryOperand<FakeBody>) throws -> Bounds {
        if case .body(let body) = operand, let bounds = body.bounds { return bounds }
        return Bounds(min: .zero, max: SIMD3(repeating: Self.volume(operand)))
    }

    private static func volume(_ operand: GeometryOperand<FakeBody>) -> Double {
        switch operand {
        case .point: 0
        case .body(let body), .face(let body, _), .edge(let body, _): body.volume
        }
    }
}
