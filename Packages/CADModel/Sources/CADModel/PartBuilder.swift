struct PartBuilder<Kernel: GeometryKernel> {
    private enum Unavailable {
        case brokenBy(String)
        case consumedBy(String)
    }

    enum Stop: Error {
        case failed(FeatureError)
        case skipped(dependsOn: String)
    }

    let kernel: Kernel
    let sketchSolver: (any SketchSolving)?
    let parameters: ParameterTable
    private var bodies: [(name: String, body: Kernel.Body)] = []
    /// Each body's own coordinate frame in part space: where its creating feature put it, moved by transforms.
    /// Sketches on its faces are laid out in it, so they follow the body.
    var frames: [String: RigidTransform] = [:]
    private var unavailable: [String: Unavailable] = [:]
    private var names: Set<String> = []
    private var newBodyCount = 0
    /// Usable sketches by feature name.
    var sketches: [String: SketchResult] = [:]
    /// Sketches that did not build, with the feature that broke them.
    var unavailableSketches: [String: String] = [:]
    /// Every sketch the rebuild solved, usable or not, in feature order.
    var sketchResults: [SketchResult] = []

    init(kernel: Kernel, sketchSolver: (any SketchSolving)?, parameters: ParameterTable) {
        self.kernel = kernel
        self.sketchSolver = sketchSolver
        self.parameters = parameters
    }

    mutating func apply(_ feature: Feature) -> FeatureResult {
        var newBody: String?
        if feature.kind.createsNewBody {
            newBodyCount += 1
            newBody = "Body\(newBodyCount)"
        }
        let status: FeatureStatus
        if !names.insert(feature.name).inserted {
            status = .failed(.duplicateName(feature.name))
        } else if feature.suppressed {
            status = .suppressed
        } else {
            do throws(Stop) {
                try build(feature, newBody: newBody)
                status = .ok
            } catch {
                switch error {
                case .failed(let error): status = .failed(error)
                case .skipped(let dependency): status = .skipped(dependsOn: dependency)
                }
            }
        }
        if case .sketch = feature.kind, status != .ok {
            if case .skipped(let root) = status {
                unavailableSketches[feature.name] = root
            } else {
                unavailableSketches[feature.name] = feature.name
            }
        }
        if let newBody, status != .ok {
            if case .skipped(let root) = status {
                unavailable[newBody] = .brokenBy(root)
            } else {
                unavailable[newBody] = .brokenBy(feature.name)
            }
        }
        return FeatureResult(
            id: feature.id, name: feature.name, status: status, body: feature.kind.affectedBody(newBody: newBody))
    }

    var builtBodies: [(name: String, body: Kernel.Body)] { bodies }

    func bodyResults() throws -> [BodyResult] {
        var results: [BodyResult] = []
        for (name, body) in bodies {
            try Task.checkCancellation()
            var problems: [String] = []
            let metrics: BodyMetrics?
            do { metrics = try kernel.metrics(of: body) } catch {
                metrics = nil
                problems.append(String(describing: error))
            }
            let mesh: BodyMesh?
            do { mesh = try kernel.mesh(of: body) } catch {
                mesh = nil
                problems.append(String(describing: error))
            }
            let topology: BodyTopology?
            do { topology = try kernel.topology(of: body) } catch {
                topology = nil
                problems.append(String(describing: error))
            }
            results.append(
                BodyResult(
                    name: name, metrics: metrics, mesh: mesh, topology: topology,
                    error: problems.isEmpty ? nil : problems.joined(separator: "; ")))
        }
        return results
    }

    private mutating func build(_ feature: Feature, newBody: String?) throws(Stop) {
        switch feature.kind {
        case .primitive(let primitive):
            let target = try primitive.operation.targetBody.map { (name) throws(Stop) in try body(named: name) }
            let solid = try make(primitive.shape, primitive.placement, feature: feature.name)
            try combine(
                solid, into: target, primitive.operation, newBody: newBody,
                frame: RigidTransform(try resolve(primitive.placement)), feature: feature.name)
        case .boolean(let boolean):
            guard !boolean.tools.isEmpty else { throw .failed(.invalidTools("a boolean needs at least one tool body")) }
            guard !boolean.tools.contains(boolean.target) else {
                throw .failed(.invalidTools("\(boolean.target) cannot be a tool of itself"))
            }
            guard Set(boolean.tools).count == boolean.tools.count else {
                throw .failed(.invalidTools("a tool body is listed more than once"))
            }
            var result = try body(named: boolean.target)
            var tools: [Kernel.Body] = []
            for name in boolean.tools { tools.append(try body(named: name)) }
            for tool in tools {
                let current = result
                result = try kernelCall { try kernel.boolean(boolean.operation, current, tool, feature: feature.name) }
            }
            store(result, as: boolean.target)
            for name in boolean.tools {
                bodies.removeAll { $0.name == name }
                unavailable[name] = .consumedBy(feature.name)
            }
        case .transform(let transform):
            let original = try body(named: transform.body)
            let placement = try resolve(transform.placement)
            store(try kernelCall { try kernel.transform(original, by: placement) }, as: transform.body)
            frames[transform.body] = RigidTransform(placement).composed(with: frames[transform.body] ?? .identity)
        case .fillet(let fillet):
            let original = try body(named: fillet.body)
            let radius = try value(fillet.radius, "radius")
            let edges = try select(fillet.edges, .edges, of: original)
            store(
                try kernelCall { try kernel.fillet(original, edges: edges, radius: radius, feature: feature.name) },
                as: fillet.body)
        case .chamfer(let chamfer):
            let original = try body(named: chamfer.body)
            let distance = try value(chamfer.distance, "distance")
            let edges = try select(chamfer.edges, .edges, of: original)
            store(
                try kernelCall {
                    try kernel.chamfer(original, edges: edges, distance: distance, feature: feature.name)
                }, as: chamfer.body)
        case .shell(let shell):
            let original = try body(named: shell.body)
            let thickness = try value(shell.thickness, "thickness")
            let faces = try select(shell.faces, .faces, of: original)
            store(
                try kernelCall {
                    try kernel.shell(original, faces: faces, thickness: thickness, feature: feature.name)
                }, as: shell.body)
        case .pattern(let pattern):
            let original = try body(named: pattern.body)
            let copies = try copies(of: pattern)
            store(
                try kernelCall { try kernel.pattern(original, copies: copies, feature: feature.name) },
                as: pattern.body)
        case .hole(let hole):
            let original = try body(named: hole.body)
            let tool = try holeTool(hole, in: original, feature: feature.name)
            store(
                try kernelCall { try kernel.boolean(.subtract, original, tool, feature: feature.name) }, as: hole.body)
        case .mirror(let mirror):
            let original = try body(named: mirror.body)
            let plane = try frame(of: mirror.plane, role: "the mirror plane")
            store(
                try kernelCall {
                    try kernel.mirror(original, planeOrigin: plane.origin, normal: plane.normal, feature: feature.name)
                }, as: mirror.body)
        case .stepImport(let stepImport):
            let target = try stepImport.operation.targetBody.map { (name) throws(Stop) in try body(named: name) }
            let placement = try resolve(stepImport.placement)
            let solid = try kernelCall {
                try kernel.importSTEP(stepImport.data, placement: placement, feature: feature.name)
            }
            try combine(
                solid, into: target, stepImport.operation, newBody: newBody, frame: RigidTransform(placement),
                feature: feature.name)
        case .sketch(let sketch):
            try buildSketch(sketch, feature: feature)
        case .extrude(let extrude):
            try buildExtrude(extrude, newBody: newBody, feature: feature.name)
        case .revolve(let revolve):
            try buildRevolve(revolve, newBody: newBody, feature: feature.name)
        case .sweep(let sweep):
            try buildSweep(sweep, newBody: newBody, feature: feature.name)
        case .loft(let loft):
            try buildLoft(loft, newBody: newBody, feature: feature.name)
        }
    }

    /// Stores a new solid as a new body, or combines it into `target` as the operation says.
    mutating func combine(
        _ solid: Kernel.Body, into target: Kernel.Body?, _ operation: SolidOperation, newBody: String?,
        frame: RigidTransform, feature: String
    ) throws(Stop) {
        if let name = operation.targetBody, let target, let boolean = operation.booleanOperation {
            store(try kernelCall { try kernel.boolean(boolean, target, solid, feature: feature) }, as: name)
        } else if let newBody {
            store(solid, as: newBody)
            frames[newBody] = frame
        }
    }

    func select(_ references: [GeometryReference], _ kind: GeometryKind, of body: Kernel.Body) throws(Stop)
        -> [Int]
    {
        guard !references.isEmpty else { throw .failed(.reference("no \(kind.rawValue) are referenced")) }
        let topology = try kernelCall { try kernel.topology(of: body) }
        do {
            return try GeometryResolver.resolve(references, kind: kind, in: topology, parameters: parameters)
        } catch {
            throw .failed(.reference(error.description))
        }
    }

    func body(named name: String) throws(Stop) -> Kernel.Body {
        if let entry = bodies.first(where: { $0.name == name }) { return entry.body }
        switch unavailable[name] {
        case .brokenBy(let feature)?: throw .skipped(dependsOn: feature)
        case .consumedBy(let feature)?: throw .failed(.bodyConsumed(name, by: feature))
        case nil: throw .failed(.unknownBody(name))
        }
    }

    private mutating func store(_ body: Kernel.Body, as name: String) {
        if let index = bodies.firstIndex(where: { $0.name == name }) {
            bodies[index].body = body
        } else {
            bodies.append((name, body))
        }
    }

    private func make(_ shape: PrimitiveShape, _ placement: Placement, feature: String) throws(Stop) -> Kernel.Body {
        switch shape {
        case .box(let width, let depth, let height):
            let (w, d, h) = (try value(width, "width"), try value(depth, "depth"), try value(height, "height"))
            let p = try resolve(placement)
            return try kernelCall { try kernel.box(width: w, depth: d, height: h, placement: p, feature: feature) }
        case .cylinder(let radius, let height):
            let (r, h) = (try value(radius, "radius"), try value(height, "height"))
            let p = try resolve(placement)
            return try kernelCall { try kernel.cylinder(radius: r, height: h, placement: p, feature: feature) }
        case .sphere(let radius):
            let r = try value(radius, "radius")
            let p = try resolve(placement)
            return try kernelCall { try kernel.sphere(radius: r, placement: p, feature: feature) }
        case .cone(let bottomRadius, let topRadius, let height):
            let (b, t, h) = (
                try value(bottomRadius, "bottomRadius"), try value(topRadius, "topRadius"), try value(height, "height")
            )
            let p = try resolve(placement)
            return try kernelCall {
                try kernel.cone(bottomRadius: b, topRadius: t, height: h, placement: p, feature: feature)
            }
        case .torus(let majorRadius, let minorRadius):
            let (major, minor) = (try value(majorRadius, "majorRadius"), try value(minorRadius, "minorRadius"))
            let p = try resolve(placement)
            return try kernelCall {
                try kernel.torus(majorRadius: major, minorRadius: minor, placement: p, feature: feature)
            }
        }
    }

    private func resolve(_ placement: Placement) throws(Stop) -> ResolvedPlacement {
        ResolvedPlacement(
            translation: try vector(placement.translation, "placement.translation"),
            rotationAxis: try vector(placement.rotationAxis, "placement.rotationAxis"),
            rotationDegrees: try value(placement.rotationDegrees, "placement.rotationDegrees")
        )
    }

    func vector(_ vector: Vector3, _ field: String) throws(Stop) -> SIMD3<Double> {
        SIMD3(try value(vector.x, "\(field).x"), try value(vector.y, "\(field).y"), try value(vector.z, "\(field).z"))
    }

    func value(_ scalar: Scalar, _ field: String) throws(Stop) -> Double {
        do {
            return try parameters.evaluate(scalar)
        } catch {
            throw .failed(.expression(field: field, error))
        }
    }

    func kernelCall<T>(_ operation: () throws -> T) throws(Stop) -> T {
        do {
            return try operation()
        } catch {
            throw .failed(.kernel(String(describing: error)))
        }
    }
}
