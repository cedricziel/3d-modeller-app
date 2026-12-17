import simd

extension PartBuilder {
    /// Where each copy after the original goes, as placements in part space.
    func copies(of pattern: PatternFeature) throws(Stop) -> [ResolvedPlacement] {
        let count = try value(pattern.count, "count")
        guard count.rounded() == count, count >= 2, count <= 1000 else {
            throw .failed(.pattern("count must be a whole number from 2 to 1000, the original included"))
        }
        let steps = (1..<Int(count)).map(Double.init)
        switch pattern.layout {
        case .linear(let direction, let spacing):
            let direction = try vector(direction, "direction")
            let spacing = try value(spacing, "spacing")
            guard simd_length(direction) > 1e-12 else { throw .failed(.pattern("direction must not be zero")) }
            let step = simd_normalize(direction) * spacing
            return steps.map { ResolvedPlacement(translation: $0 * step) }
        case .circular(let origin, let axis, let angle):
            let origin = try vector(origin, "origin")
            let axis = try vector(axis, "axis")
            let angle = try value(angle, "angle")
            guard simd_length(axis) > 1e-12 else { throw .failed(.pattern("axis must not be zero")) }
            guard angle > 0, angle <= 360 else { throw .failed(.pattern("angle must be more than 0 and at most 360")) }
            let step = angle == 360 ? angle / count : angle / (count - 1)
            return steps.map { k in
                let turn = RigidTransform(ResolvedPlacement(rotationAxis: axis, rotationDegrees: k * step))
                return ResolvedPlacement(
                    translation: origin - turn.direction(origin), rotationAxis: axis, rotationDegrees: k * step)
            }
        }
    }
}
