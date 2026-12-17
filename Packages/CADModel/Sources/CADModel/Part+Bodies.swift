import Foundation

extension Part {
    /// The body each `newBody` feature creates, by name: the n-th such feature owns `Body<n>`.
    public func createdBodies() -> [String: UUID] {
        var bodies: [String: UUID] = [:]
        for feature in features where feature.kind.createsNewBody {
            bodies["Body\(bodies.count + 1)"] = feature.id
        }
        return bodies
    }

    /// Bodies an unsuppressed STEP import creates or joins into. They may hold several solids, one per solid of the
    /// file; an import that cuts or intersects adds none.
    public func importedBodies() -> Set<String> {
        let affected = affectedBodies()
        return Set(
            features.compactMap { feature in
                guard case .stepImport(let stepImport) = feature.kind, !feature.suppressed else { return nil }
                switch stepImport.operation {
                case .newBody, .join: return affected[feature.id]
                case .cut, .intersect: return nil
                }
            })
    }

    /// The body each feature creates or changes, by feature id.
    public func affectedBodies() -> [UUID: String] {
        var bodies: [UUID: String] = [:]
        var created = 0
        for feature in features {
            var newBody: String?
            if feature.kind.createsNewBody {
                created += 1
                newBody = "Body\(created)"
            }
            bodies[feature.id] = feature.kind.affectedBody(newBody: newBody)
        }
        return bodies
    }
}

extension FeatureKind {
    /// Names of the existing bodies this feature reads or changes.
    public var bodyReferences: [String] {
        switch self {
        case .primitive(let primitive): primitive.operation.targetBody.map { [$0] } ?? []
        case .boolean(let boolean): [boolean.target] + boolean.tools
        case .transform(let transform): [transform.body]
        case .fillet(let fillet): [fillet.body]
        case .chamfer(let chamfer): [chamfer.body]
        case .shell(let shell): [shell.body]
        case .pattern(let pattern): [pattern.body]
        case .hole(let hole): [hole.body]
        case .stepImport(let stepImport): stepImport.operation.targetBody.map { [$0] } ?? []
        case .mirror(let mirror):
            if case .face(let body, _, _) = mirror.plane, body != mirror.body {
                [mirror.body, body]
            } else {
                [mirror.body]
            }
        case .sketch(let sketch):
            if case .face(let body, _, _) = sketch.plane { [body] } else { [] }
        case .extrude(let extrude):
            [extrude.operation.targetBody, extrude.extent.referenceBody].compactMap(\.self)
        case .revolve(let revolve):
            [revolve.operation.targetBody, revolve.axis.referenceBody].compactMap(\.self)
        case .sweep(let sweep):
            [sweep.operation.targetBody, sweep.path.referenceBody].compactMap(\.self)
        case .loft(let loft):
            [loft.operation.targetBody].compactMap(\.self)
        }
    }

    public mutating func renameBodyReferences(_ rename: (String) -> String) {
        switch self {
        case .primitive(var primitive):
            primitive.operation = primitive.operation.renamingBody(rename)
            self = .primitive(primitive)
        case .stepImport(var stepImport):
            stepImport.operation = stepImport.operation.renamingBody(rename)
            self = .stepImport(stepImport)
        case .sketch(var sketch):
            if case .face(let body, let face, let offset) = sketch.plane {
                sketch.plane = .face(body: rename(body), face: face, offset: offset)
            }
            self = .sketch(sketch)
        case .extrude(var extrude):
            extrude.operation = extrude.operation.renamingBody(rename)
            if case .upToFace(let body, let face) = extrude.extent {
                extrude.extent = .upToFace(body: rename(body), face: face)
            }
            self = .extrude(extrude)
        case .revolve(var revolve):
            revolve.operation = revolve.operation.renamingBody(rename)
            if case .edge(let body, let edge) = revolve.axis { revolve.axis = .edge(body: rename(body), edge: edge) }
            self = .revolve(revolve)
        case .sweep(var sweep):
            sweep.operation = sweep.operation.renamingBody(rename)
            if case .edges(let body, let edges) = sweep.path { sweep.path = .edges(body: rename(body), edges: edges) }
            self = .sweep(sweep)
        case .loft(var loft):
            loft.operation = loft.operation.renamingBody(rename)
            self = .loft(loft)
        case .boolean(var boolean):
            boolean.target = rename(boolean.target)
            boolean.tools = boolean.tools.map(rename)
            self = .boolean(boolean)
        case .transform(var transform):
            transform.body = rename(transform.body)
            self = .transform(transform)
        case .fillet(var fillet):
            fillet.body = rename(fillet.body)
            self = .fillet(fillet)
        case .chamfer(var chamfer):
            chamfer.body = rename(chamfer.body)
            self = .chamfer(chamfer)
        case .shell(var shell):
            shell.body = rename(shell.body)
            self = .shell(shell)
        case .pattern(var pattern):
            pattern.body = rename(pattern.body)
            self = .pattern(pattern)
        case .hole(var hole):
            hole.body = rename(hole.body)
            self = .hole(hole)
        case .mirror(var mirror):
            mirror.body = rename(mirror.body)
            if case .face(let body, let face, let offset) = mirror.plane {
                mirror.plane = .face(body: rename(body), face: face, offset: offset)
            }
            self = .mirror(mirror)
        }
    }
}

extension SolidOperation {
    func renamingBody(_ rename: (String) -> String) -> SolidOperation {
        switch self {
        case .newBody: .newBody
        case .join(let body): .join(rename(body))
        case .cut(let body): .cut(rename(body))
        case .intersect(let body): .intersect(rename(body))
        }
    }
}

extension ExtrudeExtent {
    /// The body an up-to face belongs to.
    public var referenceBody: String? {
        if case .upToFace(let body, _) = self { body } else { nil }
    }
}

extension RevolveAxis {
    /// The body an axis edge belongs to.
    public var referenceBody: String? {
        if case .edge(let body, _) = self { body } else { nil }
    }
}
