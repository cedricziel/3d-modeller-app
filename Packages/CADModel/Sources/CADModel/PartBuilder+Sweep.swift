import simd

extension PartBuilder {
    mutating func buildSweep(_ sweep: SweepFeature, newBody: String?, feature: String) throws(Stop) {
        let sketch = try sketch(named: sweep.sketch)
        let profile = try profile(of: sketch, selecting: sweep.regions)
        let target = try sweep.operation.targetBody.map { (name) throws(Stop) in try body(named: name) }
        let segments = try pathSegments(sweep.path)
        let path: [PathSegment]
        do throws(FeatureError) {
            path = try PathChain.ordered(segments, startingNear: Self.centre(of: profile))
        } catch {
            throw .failed(error)
        }
        let solid = try kernelCall { try kernel.sweep(profile, along: path, feature: feature) }
        try combine(
            solid, into: target, sweep.operation, newBody: newBody, frame: sketch.frame.transform, feature: feature)
    }

    mutating func buildLoft(_ loft: LoftFeature, newBody: String?, feature: String) throws(Stop) {
        guard loft.sections.count >= 2 else { throw .failed(.sketch("a loft needs at least two sections")) }
        var sections: [SketchProfile] = []
        for section in loft.sections {
            let sketch = try sketch(named: section.sketch)
            let profile = try profile(of: sketch, selecting: section.regions)
            guard profile.regions.count == 1 else {
                throw .failed(
                    .sketch(
                        "\(section.sketch) gives the loft \(profile.regions.count) regions; "
                            + "pick one with the section's regions"))
            }
            sections.append(profile)
        }
        let target = try loft.operation.targetBody.map { (name) throws(Stop) in try body(named: name) }
        let solid = try kernelCall { try kernel.loft(sections, ruled: loft.ruled, feature: feature) }
        try combine(
            solid, into: target, loft.operation, newBody: newBody, frame: sections[0].frame.transform, feature: feature)
    }

    private func pathSegments(_ path: SweepPath) throws(Stop) -> [PathSegment] {
        switch path {
        case .sketch(let name, let names):
            let sketch = try sketch(named: name)
            let curves = sketch.entities.compactMap { entity in
                SketchCurveGeometry(entity.geometry).map { (entity: entity, geometry: $0) }
            }
            guard !names.isEmpty else {
                return curves.filter { !$0.entity.construction }.map { sketch.frame.segment($0.geometry) }
            }
            return try names.map { (entity) throws(Stop) in
                guard let curve = curves.first(where: { $0.entity.name == entity }) else {
                    throw .failed(.sketch("\(name) has no line, arc or circle named \(entity)"))
                }
                return sketch.frame.segment(curve.geometry)
            }
        case .edges(let bodyName, let references):
            let body = try body(named: bodyName)
            let topology = try kernelCall { try kernel.topology(of: body) }
            return try select(references, .edges, of: body).map { (index) throws(Stop) in
                let edge = topology.edges[index]
                switch edge.curve {
                case .line:
                    return .line(edge.start, edge.end)
                // A closed circular edge starts and ends on one vertex; an arc with a tiny gap is still an arc.
                case .circle where simd_distance(edge.start, edge.end) > 1e-9:
                    return .arc(start: edge.start, mid: edge.midpoint, end: edge.end)
                case .circle:
                    guard let center = edge.center, let axis = edge.axis, let radius = edge.radius else { fallthrough }
                    return .circle(center: center, normal: axis, radius: radius)
                default:
                    let names = TopologyNames(topology).names(.edges)
                    throw .failed(.reference("the path edge \(names[index]) must be a line or a circular arc"))
                }
            }
        }
    }

    /// The middle of the profile's outlines, where the sweep path should start.
    private static func centre(of profile: SketchProfile) -> SIMD3<Double> {
        let points = profile.regions.flatMap(\.outer).flatMap(\.geometry.samples)
        guard !points.isEmpty else { return profile.frame.origin }
        return profile.frame.point(points.reduce(.zero, +) / Double(points.count))
    }
}

extension SketchFrame {
    func segment(_ curve: SketchCurveGeometry) -> PathSegment {
        switch curve {
        case .line(let start, let end): .line(point(start), point(end))
        case .arc(_, _, let start, let mid, let end): .arc(start: point(start), mid: point(mid), end: point(end))
        case .circle(let center, let radius): .circle(center: point(center), normal: normal, radius: radius)
        }
    }
}
