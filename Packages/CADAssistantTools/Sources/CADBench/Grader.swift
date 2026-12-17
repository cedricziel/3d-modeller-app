import CADModel
import Foundation

public struct CheckOutcome: Sendable, Codable, Equatable {
    public let check: String
    public let passed: Bool
    public let detail: String

    public init(check: String, passed: Bool, detail: String) {
        self.check = check
        self.passed = passed
        self.detail = detail
    }
}

public struct Grade: Sendable, Codable, Equatable {
    public let outcomes: [CheckOutcome]
    public let passed: Bool

    public init(outcomes: [CheckOutcome]) {
        self.outcomes = outcomes
        passed = !outcomes.isEmpty && outcomes.allSatisfy(\.passed)
    }

    public var failures: [CheckOutcome] { outcomes.filter { !$0.passed } }
}

public struct Grader<Kernel: GeometryKernel>: Sendable {
    public let kernel: Kernel
    public let sketchSolver: (any SketchSolving)?
    public let assemblySolver: (any AssemblySolving)?

    public init(
        kernel: Kernel, sketchSolver: (any SketchSolving)? = nil, assemblySolver: (any AssemblySolving)? = nil
    ) {
        self.kernel = kernel
        self.sketchSolver = sketchSolver
        self.assemblySolver = assemblySolver
    }

    private var engine: RebuildEngine<Kernel> {
        RebuildEngine(kernel: kernel, sketchSolver: sketchSolver, assemblySolver: assemblySolver)
    }

    public func grade(_ task: BenchTask, document: CADDocument) async -> Grade {
        let model: RebuiltModel
        do {
            model = try await engine.build(document)
        } catch {
            return Grade(
                outcomes: task.checks.map {
                    CheckOutcome(check: $0.description, passed: false, detail: "rebuild failed: \(error)")
                })
        }
        var outcomes: [CheckOutcome] = []
        for check in task.checks {
            let (passed, detail) = await evaluate(check, task: task, document: document, model: model)
            outcomes.append(CheckOutcome(check: check.description, passed: passed, detail: detail))
        }
        return Grade(outcomes: outcomes)
    }

    private func evaluate(
        _ check: Check, task: BenchTask, document: CADDocument, model: RebuiltModel
    ) async -> (Bool, String) {
        let result = model.result
        switch check {
        case .gate:
            return gate(result, document: document)
        case .bodyCount(let expected):
            let count = result.bodies.count
            return (count == expected, count == 1 ? "1 body" : "\(count) bodies")
        case .boundingBox(let selector, let min, let max, let size, let tolerance):
            let bodies: [BodyResult]
            switch select(selector, in: result) {
            case .success(let selected): bodies = selected
            case .failure(let problem): return (false, problem.message)
            }
            return Self.compare(bodies, min: min, max: max, size: size, tolerance: tolerance)
        case .instanceCount(let expected):
            let count = document.instances.count
            return (count == expected, count == 1 ? "1 instance" : "\(count) instances")
        case .instanceBounds(let name, let min, let max, let size, let tolerance):
            let instances = result.assembly?.instances ?? []
            var selected = instances
            if let name {
                selected = instances.filter { $0.name == name }
                guard !selected.isEmpty else {
                    let names = instances.map(\.name).joined(separator: ", ")
                    return (false, "no instance named \(name) (instances: \(names.isEmpty ? "none" : names))")
                }
            }
            guard !selected.isEmpty else { return (false, "no instances") }
            if let failed = selected.first(where: { $0.status != .ok }) {
                return (false, "instance \(failed.name): \(failed.status)")
            }
            return Self.compare(selected.flatMap(\.bodies), min: min, max: max, size: size, tolerance: tolerance)
        case .noInterference:
            return interference(result, model.geometry)
        case .jointsSatisfied(let minimum, let kinds):
            return Self.joints(document, result, minimum: minimum, kinds: kinds)
        case .instancePosition(let name, let relativeTo, let expected, let tolerance):
            return Self.position(result, name, relativeTo: relativeTo, expected: expected, tolerance: tolerance)
        case .jointValue(let name, let expected, let tolerance):
            return Self.jointValue(result, name, expected: expected, tolerance: tolerance)
        case .instanceFreedoms(let name, let expected):
            return Self.freedoms(result, name, expected: expected)
        case .volume(let selector, let expected, let tolerance):
            let bodies: [BodyResult]
            switch select(selector, in: result) {
            case .success(let selected): bodies = selected
            case .failure(let problem): return (false, problem.message)
            }
            let volumes = bodies.map { $0.metrics?.volume }
            guard volumes.allSatisfy({ $0 != nil }) else { return (false, "a selected body has no volume") }
            let volume = volumes.compactMap { $0 }.reduce(0, +)
            return (abs(volume - expected) <= tolerance * abs(expected), "\(BenchFormat.number(volume)) mm³")
        case .parameter(let name, let expected, let tolerance):
            switch result.parameters.value(of: name) {
            case nil: return (false, "no parameter named \(name)")
            case .failure(let error)?: return (false, "\(name) does not evaluate: \(error)")
            case .success(let value)?:
                return (abs(value - expected) <= tolerance, "\(name) = \(BenchFormat.number(value))")
            }
        case .featureCount(let type, let min, let max):
            let count = document.parts.flatMap(\.features).count { !$0.suppressed && FeatureType($0.kind) == type }
            let passed = count >= (min ?? 0) && count <= (max ?? .max)
            return (passed, "\(count) \(type.rawValue) feature\(count == 1 ? "" : "s")")
        case .referenceIoU(let threshold):
            guard let reference = task.reference else { return (false, "the task has no reference") }
            do {
                guard let overlap = try await overlap(document, reference) else { return (false, "no bodies") }
                let detail =
                    "overlap \(BenchFormat.number(overlap.ratio)) (intersection "
                    + "\(BenchFormat.number(overlap.intersection)) mm³, union \(BenchFormat.number(overlap.union)) mm³)"
                return (overlap.ratio >= threshold, detail)
            } catch {
                return (false, "overlap could not be computed: \(error)")
            }
        case .unchangedExcept(let features, let parameters, let instances, let joints, let allowNewFeatures):
            guard let seed = task.seed else { return (false, "the task has no seed") }
            let differences = DocumentComparison.differences(
                from: seed, to: document, features: Set(features), parameters: Set(parameters),
                instances: Set(instances), joints: Set(joints), allowNewFeatures: allowNewFeatures)
            return (differences.isEmpty, differences.isEmpty ? "unchanged" : differences.joined(separator: "; "))
        }
    }

    private func gate(_ result: RebuildResult, document: CADDocument) -> (Bool, String) {
        let qualified = result.parts.count > 1
        func label(_ part: PartResult, _ name: String) -> String { qualified ? "\(part.name)/\(name)" : name }
        var problems: [String] = []
        for part in result.parts {
            for feature in part.features {
                switch feature.status {
                case .failed, .skipped: problems.append("\(label(part, feature.name)): \(feature.status)")
                case .ok, .suppressed: continue
                }
            }
            let imported = document.parts.first { $0.id == part.id }?.importedBodies() ?? []
            for body in part.bodies {
                if let problem = Self.problem(with: body, imported: imported.contains(body.name)) {
                    problems.append("\(label(part, body.name)): \(problem)")
                }
            }
        }
        for instance in result.assembly?.instances ?? [] where instance.status != .ok {
            problems.append("instance \(instance.name): \(instance.status)")
        }
        for joint in result.assembly?.joints ?? [] where !joint.status.holds {
            problems.append("joint \(joint.name): \(joint.status)")
        }
        if result.bodies.isEmpty { problems.append("no bodies") }
        return (problems.isEmpty, problems.isEmpty ? "ok" : problems.joined(separator: "; "))
    }

    private static func joints(_ document: CADDocument, _ result: RebuildResult, minimum: Int, kinds: [JointKind])
        -> (Bool, String)
    {
        let joints = document.joints
        guard !joints.isEmpty else { return (false, "no joints") }
        let failed = joints.compactMap { joint -> String? in
            let status = result.assembly?.joint(id: joint.id)?.status ?? .failed("not built")
            return status.holds ? nil : "\(joint.name): \(status)"
        }
        guard failed.isEmpty else { return (false, failed.joined(separator: "; ")) }
        let present = joints.map(\.kind)
        var problems: [String] = []
        if joints.count < minimum { problems.append("fewer than \(minimum)") }
        problems += kinds.filter { !present.contains($0) }.map { "no \($0.rawValue) joint" }
        let counted =
            "\(joints.count) joint\(joints.count == 1 ? "" : "s") (\(present.map(\.rawValue).joined(separator: ", ")))"
        return (problems.isEmpty, ([counted] + problems).joined(separator: "; "))
    }

    private static func jointValue(_ result: RebuildResult, _ name: String, expected: Double, tolerance: Double)
        -> (Bool, String)
    {
        let joints = result.assembly?.joints ?? []
        guard let joint = joints.first(where: { $0.name == name }) else {
            let names = joints.map(\.name).joined(separator: ", ")
            return (false, "no joint named \(name) (joints: \(names.isEmpty ? "none" : names))")
        }
        guard let value = joint.value, let motion = joint.motion else {
            return (false, "\(name) has no value: \(joint.status)")
        }
        return (abs(value - expected) <= tolerance, "\(name) is at \(motion.format(value))")
    }

    private static func freedoms(_ result: RebuildResult, _ name: String, expected: Int) -> (Bool, String) {
        let instances = result.assembly?.instances ?? []
        guard let instance = instances.first(where: { $0.name == name }) else {
            let names = instances.map(\.name).joined(separator: ", ")
            return (false, "no instance named \(name) (instances: \(names.isEmpty ? "none" : names))")
        }
        guard let freedoms = instance.freedoms else {
            let reason = instance.status == .ok ? "the assembly has no joints" : "\(instance.status)"
            return (false, "\(name) reports no freedoms: \(reason)")
        }
        return (freedoms == expected, "\(name) has \(freedoms) dof")
    }

    private static func position(
        _ result: RebuildResult, _ name: String, relativeTo: String?, expected: SIMD3<Double>, tolerance: Double
    ) -> (Bool, String) {
        func origin(_ name: String) -> Result<SIMD3<Double>, SelectionProblem> {
            guard let instance = result.assembly?.instance(named: name) else {
                let names = (result.assembly?.instances ?? []).map(\.name).joined(separator: ", ")
                return .failure(
                    SelectionProblem(
                        message: "no instance named \(name) (instances: \(names.isEmpty ? "none" : names))"))
            }
            guard let transform = instance.transform else {
                return .failure(SelectionProblem(message: "instance \(name): \(instance.status)"))
            }
            return .success(transform.translation)
        }
        let position: SIMD3<Double>
        switch (origin(name), relativeTo.map(origin)) {
        case (.failure(let problem), _), (_, .failure(let problem)?): return (false, problem.message)
        case (.success(let own), .success(let other)?): position = own - other
        case (.success(let own), nil): position = own
        }
        let delta = position - expected
        let passed = abs(delta.x) <= tolerance && abs(delta.y) <= tolerance && abs(delta.z) <= tolerance
        return (passed, "\(name) is at \(BenchFormat.vector(position)) from \(relativeTo ?? "the origin")")
    }

    /// A STEP import keeps every solid of its file, so an imported body may hold several.
    private static func problem(with body: BodyResult, imported: Bool) -> String? {
        if let error = body.error { return error }
        guard let metrics = body.metrics else { return "no measurements" }
        if !metrics.isValid { return "invalid shape" }
        if !metrics.isClosed { return "not closed" }
        if metrics.solidCount == 0 || (metrics.solidCount > 1 && !imported) { return "\(metrics.solidCount) solids" }
        return nil
    }

    private static func compare(
        _ bodies: [BodyResult], min: SIMD3<Double>?, max: SIMD3<Double>?, size: SIMD3<Double>?, tolerance: Double
    ) -> (Bool, String) {
        guard let bounds = Self.bounds(of: bodies) else { return (false, "a selected body has no measurements") }
        func close(_ a: SIMD3<Double>, _ b: SIMD3<Double>?) -> Bool {
            guard let b else { return true }
            let delta = a - b
            return abs(delta.x) <= tolerance && abs(delta.y) <= tolerance && abs(delta.z) <= tolerance
        }
        let passed = close(bounds.min, min) && close(bounds.max, max) && close(bounds.max - bounds.min, size)
        return (passed, "min \(BenchFormat.vector(bounds.min)), max \(BenchFormat.vector(bounds.max))")
    }

    /// Every pair of bodies of different instances whose bounds meet is checked for shared volume.
    private func interference(_ result: RebuildResult, _ geometry: ModelGeometry) -> (Bool, String) {
        let instances = (result.assembly?.instances ?? []).filter { $0.status == .ok }
        guard instances.count > 1 else { return (true, "no overlap") }
        let bodies = instances.flatMap { instance in instance.bodies.map { (instance, $0) } }
        var overlaps: [String] = []
        for (i, (first, a)) in bodies.enumerated() {
            for (second, b) in bodies[(i + 1)...] where first.id != second.id {
                guard let ma = a.metrics, let mb = b.metrics,
                    ma.boundsMin.x < mb.boundsMax.x, mb.boundsMin.x < ma.boundsMax.x,
                    ma.boundsMin.y < mb.boundsMax.y, mb.boundsMin.y < ma.boundsMax.y,
                    ma.boundsMin.z < mb.boundsMax.z, mb.boundsMin.z < ma.boundsMax.z
                else { continue }
                let keys = (
                    BodyKey(owner: .instance(first.id), body: a.name),
                    BodyKey(owner: .instance(second.id), body: b.name)
                )
                do {
                    let volume = try geometry.interference(keys.0, keys.1)
                    if volume > 0 {
                        overlaps.append("\(first.name) and \(second.name) overlap by \(BenchFormat.number(volume)) mm³")
                    }
                } catch {
                    overlaps.append("\(first.name) and \(second.name) could not be compared: \(error)")
                }
            }
        }
        return (overlaps.isEmpty, overlaps.isEmpty ? "no overlap" : overlaps.joined(separator: "; "))
    }

    private struct SelectionProblem: Error {
        let message: String
    }

    private func select(_ selector: BodySelector, in result: RebuildResult) -> Result<[BodyResult], SelectionProblem> {
        var parts = result.parts
        if let name = selector.part {
            parts = parts.filter { $0.name == name }
            guard !parts.isEmpty else {
                let names = result.parts.map(\.name).joined(separator: ", ")
                return .failure(.init(message: "no part named \(name) (parts: \(names))"))
            }
        }
        guard let bodyName = selector.body else {
            let bodies = parts.flatMap(\.bodies)
            return bodies.isEmpty ? .failure(.init(message: "no bodies")) : .success(bodies)
        }
        let matches = parts.filter { $0.bodies.contains { $0.name == bodyName } }
        switch matches.count {
        case 0:
            let all = parts.flatMap { part in part.bodies.map { "\(part.name)/\($0.name)" } }
            let names = all.isEmpty ? "none" : all.joined(separator: ", ")
            return .failure(.init(message: "no body named \(bodyName) (bodies: \(names))"))
        case 1:
            return .success(matches[0].bodies.filter { $0.name == bodyName })
        default:
            let names = matches.map(\.name).joined(separator: ", ")
            return .failure(.init(message: "\(bodyName) exists in \(names); name the part"))
        }
    }

    private static func bounds(of bodies: [BodyResult]) -> (min: SIMD3<Double>, max: SIMD3<Double>)? {
        let metrics = bodies.map(\.metrics)
        guard !metrics.isEmpty, metrics.allSatisfy({ $0 != nil }) else { return nil }
        let all = metrics.compactMap { $0 }
        return (
            all.dropFirst().reduce(all[0].boundsMin) { pointwiseMin($0, $1.boundsMin) },
            all.dropFirst().reduce(all[0].boundsMax) { pointwiseMax($0, $1.boundsMax) }
        )
    }

    private struct Overlap {
        let intersection: Double
        let union: Double
        var ratio: Double { union > 0 ? intersection / union : 0 }
    }

    /// Intersection over union by inclusion–exclusion, because an empty intersection is a kernel error. When the
    /// reference has instances, the placed instances are compared instead of the parts.
    private func overlap(_ document: CADDocument, _ reference: CADDocument) async throws -> Overlap? {
        let assembled = !reference.instances.isEmpty
        let candidate = try await (assembled ? engine.instanceSolids(of: document) : engine.solids(of: document))
            .map(\.body)
        let expected = try await (assembled ? engine.instanceSolids(of: reference) : engine.solids(of: reference))
            .map(\.body)
        guard let a = try fuse(candidate), let b = try fuse(expected) else { return nil }
        let union = try kernel.boolean(.union, a, b, feature: "Overlap")
        let (va, vb, vu) = (try volume(a), try volume(b), try volume(union))
        return Overlap(intersection: max(0, va + vb - vu), union: vu)
    }

    private func fuse(_ bodies: [Kernel.Body]) throws -> Kernel.Body? {
        guard var fused = bodies.first else { return nil }
        for body in bodies.dropFirst() { fused = try kernel.boolean(.union, fused, body, feature: "Overlap") }
        return fused
    }

    private func volume(_ body: Kernel.Body) throws -> Double {
        try kernel.metrics(of: body).volume ?? 0
    }
}
