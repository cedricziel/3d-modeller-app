import Foundation

extension FeatureKind: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, width, depth, height, radius, bottomRadius, topRadius, majorRadius, minorRadius
        case placement, operation, target, tools, body, edges, faces, distance, thickness
        case plane, entities, constraints, sketch, regions, extent, reversed, axis, angle
        case count, layout, direction, spacing, origin, positions, diameter, head, face, fileName, data
        case path, sections, ruled
    }

    private enum LayoutName: String, Codable { case linear, circular }

    private enum KindName: String, Codable {
        case box, cylinder, sphere, cone, torus, boolean, transform, fillet, chamfer, shell, sketch, extrude, revolve
        case pattern, mirror, hole, stepImport, sweep, loft
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func scalar(_ key: CodingKeys) throws -> Scalar { try container.decode(Scalar.self, forKey: key) }
        let shape: PrimitiveShape
        switch try container.decode(KindName.self, forKey: .type) {
        case .boolean:
            self = .boolean(
                BooleanFeature(
                    operation: try container.decode(BooleanOperation.self, forKey: .operation),
                    target: try container.decode(String.self, forKey: .target),
                    tools: try container.decode([String].self, forKey: .tools)
                ))
            return
        case .transform:
            self = .transform(
                TransformFeature(
                    body: try container.decode(String.self, forKey: .body),
                    placement: try container.decodeIfPresent(Placement.self, forKey: .placement) ?? .identity
                ))
            return
        case .fillet:
            self = .fillet(
                FilletFeature(
                    body: try container.decode(String.self, forKey: .body),
                    edges: try container.decode([GeometryReference].self, forKey: .edges), radius: try scalar(.radius)))
            return
        case .chamfer:
            self = .chamfer(
                ChamferFeature(
                    body: try container.decode(String.self, forKey: .body),
                    edges: try container.decode([GeometryReference].self, forKey: .edges),
                    distance: try scalar(.distance)))
            return
        case .shell:
            self = .shell(
                ShellFeature(
                    body: try container.decode(String.self, forKey: .body),
                    faces: try container.decode([GeometryReference].self, forKey: .faces),
                    thickness: try scalar(.thickness)))
            return
        case .pattern:
            let layout: PatternLayout =
                switch try container.decode(LayoutName.self, forKey: .layout) {
                case .linear:
                    .linear(
                        direction: try container.decode(Vector3.self, forKey: .direction),
                        spacing: try scalar(.spacing))
                case .circular:
                    .circular(
                        origin: try container.decodeIfPresent(Vector3.self, forKey: .origin) ?? Vector3(),
                        axis: try container.decode(Vector3.self, forKey: .axis),
                        angle: try container.decodeIfPresent(Scalar.self, forKey: .angle) ?? 360)
                }
            self = .pattern(
                PatternFeature(
                    body: try container.decode(String.self, forKey: .body), layout: layout, count: try scalar(.count)))
            return
        case .hole:
            self = .hole(
                HoleFeature(
                    body: try container.decode(String.self, forKey: .body),
                    face: try container.decode(GeometryReference.self, forKey: .face),
                    positions: try container.decode([HolePosition].self, forKey: .positions),
                    diameter: try scalar(.diameter),
                    depth: try container.decodeIfPresent(Scalar.self, forKey: .depth),
                    head: try container.decodeIfPresent(HoleHead.self, forKey: .head) ?? .plain))
            return
        case .stepImport:
            self = .stepImport(
                STEPImportFeature(
                    fileName: try container.decode(String.self, forKey: .fileName),
                    data: try container.decode(Data.self, forKey: .data),
                    placement: try container.decodeIfPresent(Placement.self, forKey: .placement) ?? .identity,
                    operation: try container.decodeIfPresent(SolidOperation.self, forKey: .operation) ?? .newBody))
            return
        case .mirror:
            self = .mirror(
                MirrorFeature(
                    body: try container.decode(String.self, forKey: .body),
                    plane: try container.decode(SketchPlane.self, forKey: .plane)))
            return
        case .sketch:
            self = .sketch(try SketchFeature(from: decoder))
            return
        case .extrude:
            self = .extrude(
                ExtrudeFeature(
                    sketch: try container.decode(String.self, forKey: .sketch),
                    regions: try container.decodeIfPresent([String].self, forKey: .regions) ?? [],
                    extent: try container.decode(ExtrudeExtent.self, forKey: .extent),
                    reversed: try container.decodeIfPresent(Bool.self, forKey: .reversed) ?? false,
                    operation: try container.decodeIfPresent(SolidOperation.self, forKey: .operation) ?? .newBody))
            return
        case .revolve:
            self = .revolve(
                RevolveFeature(
                    sketch: try container.decode(String.self, forKey: .sketch),
                    regions: try container.decodeIfPresent([String].self, forKey: .regions) ?? [],
                    axis: try container.decode(RevolveAxis.self, forKey: .axis),
                    angle: try container.decodeIfPresent(Scalar.self, forKey: .angle) ?? 360,
                    operation: try container.decodeIfPresent(SolidOperation.self, forKey: .operation) ?? .newBody))
            return
        case .sweep:
            self = .sweep(
                SweepFeature(
                    sketch: try container.decode(String.self, forKey: .sketch),
                    regions: try container.decodeIfPresent([String].self, forKey: .regions) ?? [],
                    path: try container.decode(SweepPath.self, forKey: .path),
                    operation: try container.decodeIfPresent(SolidOperation.self, forKey: .operation) ?? .newBody))
            return
        case .loft:
            self = .loft(
                LoftFeature(
                    sections: try container.decode([LoftSection].self, forKey: .sections),
                    ruled: try container.decodeIfPresent(Bool.self, forKey: .ruled) ?? false,
                    operation: try container.decodeIfPresent(SolidOperation.self, forKey: .operation) ?? .newBody))
            return
        case .box:
            shape = .box(width: try scalar(.width), depth: try scalar(.depth), height: try scalar(.height))
        case .cylinder:
            shape = .cylinder(radius: try scalar(.radius), height: try scalar(.height))
        case .sphere:
            shape = .sphere(radius: try scalar(.radius))
        case .cone:
            shape = .cone(
                bottomRadius: try scalar(.bottomRadius), topRadius: try scalar(.topRadius), height: try scalar(.height))
        case .torus:
            shape = .torus(majorRadius: try scalar(.majorRadius), minorRadius: try scalar(.minorRadius))
        }
        self = .primitive(
            PrimitiveFeature(
                shape,
                placement: try container.decodeIfPresent(Placement.self, forKey: .placement) ?? .identity,
                operation: try container.decodeIfPresent(SolidOperation.self, forKey: .operation) ?? .newBody
            ))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .boolean(let boolean):
            try container.encode(KindName.boolean, forKey: .type)
            try container.encode(boolean.operation, forKey: .operation)
            try container.encode(boolean.target, forKey: .target)
            try container.encode(boolean.tools, forKey: .tools)
        case .transform(let transform):
            try container.encode(KindName.transform, forKey: .type)
            try container.encode(transform.body, forKey: .body)
            try container.encode(transform.placement, forKey: .placement)
        case .fillet(let fillet):
            try container.encode(KindName.fillet, forKey: .type)
            try container.encode(fillet.body, forKey: .body)
            try container.encode(fillet.edges, forKey: .edges)
            try container.encode(fillet.radius, forKey: .radius)
        case .chamfer(let chamfer):
            try container.encode(KindName.chamfer, forKey: .type)
            try container.encode(chamfer.body, forKey: .body)
            try container.encode(chamfer.edges, forKey: .edges)
            try container.encode(chamfer.distance, forKey: .distance)
        case .shell(let shell):
            try container.encode(KindName.shell, forKey: .type)
            try container.encode(shell.body, forKey: .body)
            try container.encode(shell.faces, forKey: .faces)
            try container.encode(shell.thickness, forKey: .thickness)
        case .pattern(let pattern):
            try container.encode(KindName.pattern, forKey: .type)
            try container.encode(pattern.body, forKey: .body)
            try container.encode(pattern.count, forKey: .count)
            switch pattern.layout {
            case .linear(let direction, let spacing):
                try container.encode(LayoutName.linear, forKey: .layout)
                try container.encode(direction, forKey: .direction)
                try container.encode(spacing, forKey: .spacing)
            case .circular(let origin, let axis, let angle):
                try container.encode(LayoutName.circular, forKey: .layout)
                try container.encode(origin, forKey: .origin)
                try container.encode(axis, forKey: .axis)
                try container.encode(angle, forKey: .angle)
            }
        case .hole(let hole):
            try container.encode(KindName.hole, forKey: .type)
            try container.encode(hole.body, forKey: .body)
            try container.encode(hole.face, forKey: .face)
            try container.encode(hole.positions, forKey: .positions)
            try container.encode(hole.diameter, forKey: .diameter)
            try container.encodeIfPresent(hole.depth, forKey: .depth)
            if hole.head != .plain { try container.encode(hole.head, forKey: .head) }
        case .stepImport(let stepImport):
            try container.encode(KindName.stepImport, forKey: .type)
            try container.encode(stepImport.fileName, forKey: .fileName)
            try container.encode(stepImport.data, forKey: .data)
            try container.encode(stepImport.placement, forKey: .placement)
            try container.encode(stepImport.operation, forKey: .operation)
        case .mirror(let mirror):
            try container.encode(KindName.mirror, forKey: .type)
            try container.encode(mirror.body, forKey: .body)
            try container.encode(mirror.plane, forKey: .plane)
        case .sketch(let sketch):
            try container.encode(KindName.sketch, forKey: .type)
            try sketch.encode(to: encoder)
        case .extrude(let extrude):
            try container.encode(KindName.extrude, forKey: .type)
            try container.encode(extrude.sketch, forKey: .sketch)
            try container.encode(extrude.regions, forKey: .regions)
            try container.encode(extrude.extent, forKey: .extent)
            try container.encode(extrude.reversed, forKey: .reversed)
            try container.encode(extrude.operation, forKey: .operation)
        case .revolve(let revolve):
            try container.encode(KindName.revolve, forKey: .type)
            try container.encode(revolve.sketch, forKey: .sketch)
            try container.encode(revolve.regions, forKey: .regions)
            try container.encode(revolve.axis, forKey: .axis)
            try container.encode(revolve.angle, forKey: .angle)
            try container.encode(revolve.operation, forKey: .operation)
        case .sweep(let sweep):
            try container.encode(KindName.sweep, forKey: .type)
            try container.encode(sweep.sketch, forKey: .sketch)
            try container.encode(sweep.regions, forKey: .regions)
            try container.encode(sweep.path, forKey: .path)
            try container.encode(sweep.operation, forKey: .operation)
        case .loft(let loft):
            try container.encode(KindName.loft, forKey: .type)
            try container.encode(loft.sections, forKey: .sections)
            try container.encode(loft.ruled, forKey: .ruled)
            try container.encode(loft.operation, forKey: .operation)
        case .primitive(let primitive):
            try container.encode(primitive.placement, forKey: .placement)
            try container.encode(primitive.operation, forKey: .operation)
            switch primitive.shape {
            case .box(let width, let depth, let height):
                try container.encode(KindName.box, forKey: .type)
                try container.encode(width, forKey: .width)
                try container.encode(depth, forKey: .depth)
                try container.encode(height, forKey: .height)
            case .cylinder(let radius, let height):
                try container.encode(KindName.cylinder, forKey: .type)
                try container.encode(radius, forKey: .radius)
                try container.encode(height, forKey: .height)
            case .sphere(let radius):
                try container.encode(KindName.sphere, forKey: .type)
                try container.encode(radius, forKey: .radius)
            case .cone(let bottomRadius, let topRadius, let height):
                try container.encode(KindName.cone, forKey: .type)
                try container.encode(bottomRadius, forKey: .bottomRadius)
                try container.encode(topRadius, forKey: .topRadius)
                try container.encode(height, forKey: .height)
            case .torus(let majorRadius, let minorRadius):
                try container.encode(KindName.torus, forKey: .type)
                try container.encode(majorRadius, forKey: .majorRadius)
                try container.encode(minorRadius, forKey: .minorRadius)
            }
        }
    }
}

extension SolidOperation: Codable {
    private enum CodingKeys: String, CodingKey { case mode, body }
    private enum Mode: String, Codable { case newBody, join, cut, intersect }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try container.decode(Mode.self, forKey: .mode)
        if mode == .newBody {
            self = .newBody
            return
        }
        let body = try container.decode(String.self, forKey: .body)
        self =
            switch mode {
            case .newBody: .newBody
            case .join: .join(body)
            case .cut: .cut(body)
            case .intersect: .intersect(body)
            }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let mode: Mode =
            switch self {
            case .newBody: .newBody
            case .join: .join
            case .cut: .cut
            case .intersect: .intersect
            }
        try container.encode(mode, forKey: .mode)
        try container.encodeIfPresent(targetBody, forKey: .body)
    }
}

extension HoleHead: Codable {
    private enum CodingKeys: String, CodingKey { case kind, diameter, depth, angle }
    private enum Kind: String, Codable { case plain, counterbore, countersink }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .plain:
            self = .plain
        case .counterbore:
            self = .counterbore(
                diameter: try container.decode(Scalar.self, forKey: .diameter),
                depth: try container.decode(Scalar.self, forKey: .depth))
        case .countersink:
            self = .countersink(
                diameter: try container.decode(Scalar.self, forKey: .diameter),
                angle: try container.decodeIfPresent(Scalar.self, forKey: .angle) ?? 90)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .plain:
            try container.encode(Kind.plain, forKey: .kind)
        case .counterbore(let diameter, let depth):
            try container.encode(Kind.counterbore, forKey: .kind)
            try container.encode(diameter, forKey: .diameter)
            try container.encode(depth, forKey: .depth)
        case .countersink(let diameter, let angle):
            try container.encode(Kind.countersink, forKey: .kind)
            try container.encode(diameter, forKey: .diameter)
            try container.encode(angle, forKey: .angle)
        }
    }
}

extension SweepPath: Codable {
    private enum CodingKeys: String, CodingKey { case sketch, entities, body, edges }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let body = try container.decodeIfPresent(String.self, forKey: .body) {
            self = .edges(body: body, edges: try container.decode([GeometryReference].self, forKey: .edges))
        } else {
            self = .sketch(
                try container.decode(String.self, forKey: .sketch),
                entities: try container.decodeIfPresent([String].self, forKey: .entities) ?? [])
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .sketch(let sketch, let entities):
            try container.encode(sketch, forKey: .sketch)
            try container.encode(entities, forKey: .entities)
        case .edges(let body, let edges):
            try container.encode(body, forKey: .body)
            try container.encode(edges, forKey: .edges)
        }
    }
}
