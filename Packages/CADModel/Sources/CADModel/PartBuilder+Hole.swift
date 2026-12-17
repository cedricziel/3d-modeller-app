import Foundation
import simd

extension PartBuilder {
    /// Tools stick this far out of the face, so the cut leaves no skin on it.
    private static var overshoot: Double { 1 }

    /// One solid holding every hole's cutter: a cylinder from the hole's floor out through the face, joined with
    /// its counterbore or countersink. Each hole's faces are named `<feature>.p<n>.side`, `.bottom`, and for the
    /// head `<feature>.p<n>.bore.*` or `<feature>.p<n>.sink.*`.
    func holeTool(_ hole: HoleFeature, in body: Kernel.Body, feature: String) throws(Stop) -> Kernel.Body {
        guard !hole.positions.isEmpty else { throw .failed(.hole("a hole needs at least one position")) }
        let plane = try frame(of: .face(body: hole.body, face: hole.face, offset: 0), role: "the hole's face")
        let normal = simd_normalize(plane.normal)
        let radius = try value(hole.diameter, "diameter") / 2
        guard radius > 0 else { throw .failed(.hole("diameter must be more than 0")) }
        let depth: Double
        if let given = hole.depth {
            depth = try value(given, "depth")
            guard depth > 0 else { throw .failed(.hole("depth must be more than 0")) }
        } else {
            let bounds = try kernelCall { try kernel.metrics(of: body) }
            depth = simd_distance(bounds.boundsMin, bounds.boundsMax) + Self.overshoot
        }
        let head = try headShape(hole.head, radius: radius, depth: hole.depth == nil ? nil : depth)

        var tool: Kernel.Body?
        for (index, position) in hole.positions.enumerated() {
            let name = "\(feature).p\(index + 1)"
            let point = plane.point(
                SIMD2(try value(position.x, "positions[\(index)].x"), try value(position.y, "positions[\(index)].y")))
            func placed(_ below: Double) -> ResolvedPlacement {
                Self.placement(at: point - below * normal, along: normal)
            }
            var pieces = [
                try kernelCall {
                    try kernel.cylinder(
                        radius: radius, height: depth + Self.overshoot, placement: placed(depth), feature: name)
                }
            ]
            switch head {
            case .none:
                break
            case .counterbore(let boreRadius, let boreDepth):
                pieces.append(
                    try kernelCall {
                        try kernel.cylinder(
                            radius: boreRadius, height: boreDepth + Self.overshoot, placement: placed(boreDepth),
                            feature: "\(name).bore")
                    })
            case .countersink(let sinkRadius, let height, let slope):
                pieces.append(
                    try kernelCall {
                        try kernel.cone(
                            bottomRadius: radius, topRadius: sinkRadius + Self.overshoot * slope,
                            height: height + Self.overshoot, placement: placed(height), feature: "\(name).sink")
                    })
            }
            for piece in pieces {
                if let current = tool {
                    tool = try kernelCall { try kernel.boolean(.union, current, piece, feature: feature) }
                } else {
                    tool = piece
                }
            }
        }
        guard let tool else { throw .failed(.hole("a hole needs at least one position")) }
        return tool
    }

    private enum HeadShape {
        case none
        case counterbore(radius: Double, depth: Double)
        /// The cone's radius at the face, its height below the face and how much the radius grows per mm.
        case countersink(radius: Double, height: Double, slope: Double)
    }

    /// The head in mm, checked against the hole: wider than it, and shallower than a blind hole's `depth`.
    private func headShape(_ head: HoleHead, radius: Double, depth: Double?) throws(Stop) -> HeadShape {
        switch head {
        case .plain:
            return .none
        case .counterbore(let diameter, let boreDepth):
            let boreRadius = try value(diameter, "head.diameter") / 2
            let boreDepth = try value(boreDepth, "head.depth")
            guard boreRadius > radius else { throw .failed(.hole("a counterbore must be wider than the hole")) }
            guard boreDepth > 0, depth.map({ boreDepth < $0 }) ?? true else {
                throw .failed(.hole("a counterbore's depth must be more than 0 and less than the hole's"))
            }
            return .counterbore(radius: boreRadius, depth: boreDepth)
        case .countersink(let diameter, let angle):
            let sinkRadius = try value(diameter, "head.diameter") / 2
            let angle = try value(angle, "head.angle")
            guard sinkRadius > radius else { throw .failed(.hole("a countersink must be wider than the hole")) }
            guard angle > 0, angle < 180 else {
                throw .failed(.hole("a countersink's angle must be between 0 and 180"))
            }
            let slope = tan(angle / 2 * .pi / 180)
            let height = (sinkRadius - radius) / slope
            guard depth.map({ height < $0 }) ?? true else {
                throw .failed(.hole("the countersink reaches below the hole's depth"))
            }
            return .countersink(radius: sinkRadius, height: height, slope: slope)
        }
    }

    /// A placement that stands a primitive's +Z on `direction` with its base at `point`.
    private static func placement(at point: SIMD3<Double>, along direction: SIMD3<Double>) -> ResolvedPlacement {
        let z = SIMD3<Double>(0, 0, 1)
        let axis = simd_cross(z, direction)
        if simd_length(axis) < 1e-9 {
            return direction.z > 0
                ? ResolvedPlacement(translation: point)
                : ResolvedPlacement(translation: point, rotationAxis: SIMD3(1, 0, 0), rotationDegrees: 180)
        }
        let angle = acos(max(-1, min(1, simd_dot(z, direction)))) * 180 / .pi
        return ResolvedPlacement(translation: point, rotationAxis: simd_normalize(axis), rotationDegrees: angle)
    }
}
