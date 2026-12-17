import OCCTSwift
import simd

/// Names the faces of a swept profile from their geometry, since OCCT keeps no history for prisms and revolutions.
/// Each profile curve's midpoint is carried along the sweep: the planar face perpendicular to the sweep that holds
/// it where the sweep starts is `.start`, where it stops `.end`, and the face that holds it halfway is
/// `.side[<curve name>]`.
enum ProfileNaming {
    static let tolerance = 1e-6

    struct Sweep {
        /// Where a point of the profile plane is after `fraction` of the sweep (0 at the start, 1 at the end).
        let move: (SIMD3<Double>, Double) -> SIMD3<Double>
        /// The normal of the profile plane after `fraction` of the sweep.
        let normal: (Double) -> SIMD3<Double>
        let hasCaps: Bool
    }

    /// A solid's faces, for finding them by the points they hold.
    private struct Faces {
        let solid: Solid
        let topology: Topology

        init?(_ shape: Shape, feature: String) {
            solid = Solid(shape: shape, feature: feature)
            guard let topology = try? Kernel.topology(of: solid) else { return nil }
            self.topology = topology
        }

        func holding(_ point: SIMD3<Double>, among candidates: [Int]? = nil) -> [Int] {
            (candidates ?? Array(topology.faces.indices)).filter { index in
                ((try? Kernel.distance(from: point, to: solid, .face(index)))?.value ?? .infinity) <= tolerance
            }
        }

        /// Whether the face is planar with a normal along `normal`, either way.
        func isCap(_ index: Int, normal: SIMD3<Double>) -> Bool {
            guard topology.faces[index].surface == .plane, let faceNormal = topology.faces[index].normal else {
                return false
            }
            return abs(abs(simd_dot(faceNormal, normal)) - 1) <= 1e-9
        }
    }

    static func names(of shape: Shape, profile: Profile, sweep: Sweep, feature: String) -> [[String]] {
        guard let faces = Faces(shape, feature: feature) else {
            return Naming.fallback(shape.subShapes(ofType: .face).count, feature: feature)
        }
        var names = [[String]](repeating: [], count: faces.topology.faces.count)
        for curve in profile.curves {
            let point = profile.plane.point(curve.geometry.midpoint)
            if sweep.hasCaps {
                for (fraction, role) in [(0.0, "start"), (1.0, "end")] {
                    for index in faces.holding(sweep.move(point, fraction))
                    where names[index].isEmpty && faces.isCap(index, normal: sweep.normal(fraction)) {
                        names[index] = ["\(feature).\(role)"]
                    }
                }
            }
            for index in faces.holding(sweep.move(point, 0.5)) where names[index].isEmpty {
                names[index] = ["\(feature).side[\(curve.name)]"]
            }
        }
        return Naming.fillGaps(names, feature: feature)
    }
}

extension ProfileNaming {
    /// Where a sweep or loft starts or ends.
    enum Cap {
        /// The face the kernel reported.
        case face(Shape)
        /// The planar face in the section's plane.
        case section(ProfilePlane, [ProfileCurve])
    }

    /// Names the faces of a sweep or loft of one loop: the caps, then each face holding a curve's midpoint in the
    /// starting plane `.side[<curve name>]`, then, wave by wave, each face next to one so named takes its name, so
    /// every face a curve sweeps past corners or through sections carries it.
    static func chainNames(
        of shape: Shape, plane: ProfilePlane, curves: [ProfileCurve], start: Cap?, end: Cap?, feature: String
    ) -> [[String]] {
        guard let faces = Faces(shape, feature: feature) else {
            return Naming.fallback(shape.subShapes(ofType: .face).count, feature: feature)
        }
        let topology = faces.topology
        let shapes = shape.subShapes(ofType: .face)
        var names = [[String]](repeating: [], count: topology.faces.count)
        func indices(_ cap: Cap) -> [Int] {
            switch cap {
            case .face(let face):
                return shapes.indices.filter { shapes[$0].isSame(as: face) }
            case .section(let plane, let curves):
                guard let curve = curves.first else { return [] }
                let planar = topology.faces.indices.filter { faces.isCap($0, normal: plane.normal) }
                return faces.holding(plane.point(curve.geometry.midpoint), among: planar)
            }
        }
        for (cap, role) in [(start, "start"), (end, "end")] {
            guard let cap else { continue }
            for index in indices(cap) where names[index].isEmpty { names[index] = ["\(feature).\(role)"] }
        }
        var wave: [Int] = []
        for curve in curves {
            for index in faces.holding(plane.point(curve.geometry.midpoint)) where names[index].isEmpty {
                names[index] = ["\(feature).side[\(curve.name)]"]
                wave.append(index)
            }
        }
        var neighbours = [Set<Int>](repeating: [], count: names.count)
        for edge in topology.edges {
            for face in edge.faces { neighbours[face].formUnion(edge.faces.filter { $0 != face }) }
        }
        while !wave.isEmpty {
            var next: [Int: String] = [:]
            var ambiguous: Set<Int> = []
            for index in wave {
                for neighbour in neighbours[index] where names[neighbour].isEmpty {
                    let name = names[index][0]
                    if let other = next[neighbour], other != name { ambiguous.insert(neighbour) }
                    next[neighbour] = name
                }
            }
            wave = next.keys.filter { !ambiguous.contains($0) }
            for index in wave { names[index] = [next[index]!] }
        }
        return Naming.fillGaps(names, feature: feature)
    }
}

extension ProfileGeometry {
    /// A point on the curve away from its ends.
    var midpoint: SIMD2<Double> {
        switch self {
        case .line(let a, let b): (a + b) / 2
        case .arc(_, _, _, let mid, _): mid
        case .circle(let center, let radius): center + SIMD2(radius, 0)
        }
    }
}
