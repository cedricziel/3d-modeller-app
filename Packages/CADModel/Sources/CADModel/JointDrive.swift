import simd

/// A joint's value and limits, evaluated, with what is wrong with them.
public struct JointDrive: Sendable, Equatable {
    public let motion: JointMotion?
    public let value: Double?
    public let minimum: Double?
    public let maximum: Double?
    /// Why the value or limits cannot be used; the joint then fails and is solved undriven.
    public let problem: String?

    public var isDriven: Bool {
        problem == nil && value != nil
    }

    public static func evaluate(_ joint: Joint, parameters: ParameterTable) -> JointDrive {
        let motion = joint.kind.motion
        func failed(_ problem: String, _ minimum: Double? = nil, _ maximum: Double? = nil) -> JointDrive {
            JointDrive(motion: motion, value: nil, minimum: minimum, maximum: maximum, problem: problem)
        }
        guard let motion else {
            if joint.value != nil {
                return failed("a \(joint.kind.rawValue) joint has no single motion to drive; remove its value")
            }
            if joint.limits != nil {
                return failed("a \(joint.kind.rawValue) joint has no single motion to limit; remove its limits")
            }
            return JointDrive(motion: nil, value: nil, minimum: nil, maximum: nil, problem: nil)
        }
        var numbers: [String: Double] = [:]
        for (field, scalar) in [
            ("limits.min", joint.limits?.min), ("limits.max", joint.limits?.max), ("value", joint.value),
        ] {
            guard let scalar else { continue }
            do {
                numbers[field] = try parameters.evaluate(scalar)
            } catch {
                return failed("\(field): \(error)")
            }
        }
        let (minimum, maximum, value) = (numbers["limits.min"], numbers["limits.max"], numbers["value"])
        if let minimum, let maximum, minimum > maximum {
            return failed(
                "limits min \(motion.format(minimum)) is above max \(motion.format(maximum))", minimum, maximum
            )
        }
        if let value, value < (minimum ?? -.infinity) || value > (maximum ?? .infinity) {
            return failed(
                "value \(motion.format(value)) is outside its limits \(range(motion, minimum, maximum))", minimum,
                maximum
            )
        }
        return JointDrive(motion: motion, value: value, minimum: minimum, maximum: maximum, problem: nil)
    }

    /// `min…max` in the motion's unit, with an open end as "…".
    public static func range(_ motion: JointMotion, _ minimum: Double?, _ maximum: Double?) -> String {
        "\(minimum.map(motion.format) ?? "")…\(maximum.map(motion.format) ?? "")"
    }

    /// The joint the solver gets: a driven motion is folded into side a's marker, leaving a stricter kind.
    func driven(_ kind: JointKind, markerA: RigidTransform) -> (kind: JointKind, markerA: RigidTransform) {
        guard isDriven, let value else { return (kind, markerA) }
        let along = RigidTransform(rotation: matrix_identity_double3x3, translation: SIMD3(0, 0, value))
        switch kind {
        case .revolute:
            let turn = simd_double3x3(simd_quatd(angle: value * .pi / 180, axis: SIMD3(0, 0, 1)))
            return (.fixed, markerA.composed(with: RigidTransform(rotation: turn, translation: .zero)))
        case .slider: return (.fixed, markerA.composed(with: along))
        case .cylindrical: return (.revolute, markerA.composed(with: along))
        case .fixed, .ball, .planar: return (kind, markerA)
        }
    }

    /// The motion's value between the world frames of a and b.
    func measure(a: RigidTransform, b: RigidTransform) -> Double? {
        switch motion {
        case nil:
            return nil
        case .travel:
            return simd_dot(b.translation - a.translation, a.rotation.columns.2)
        case .angle:
            let x = b.rotation.columns.0
            let degrees = atan2(simd_dot(x, a.rotation.columns.1), simd_dot(x, a.rotation.columns.0)) * 180 / .pi
            return Self.turn(degrees, minimum: minimum, maximum: maximum)
        }
    }

    /// `degrees` moved by whole turns into one turn that suits the limits: centred on the middle of both, up from a
    /// lone minimum, down to a lone maximum, or (−180, 180] without limits. A hinge a little past one of two limits
    /// so reads just past it rather than a turn away.
    static func turn(_ degrees: Double, minimum: Double?, maximum: Double?) -> Double {
        // Solver noise can leave a joint resting at a limit a hair outside it; that must not read as a full turn.
        let slack = 1e-6
        let start =
            switch (minimum, maximum) {
            case let (minimum?, maximum?): (minimum + maximum) / 2 - 180
            case let (minimum?, nil): minimum - slack
            case let (nil, maximum?): maximum + slack - 360
            case (nil, nil): -180 + slack
            }
        return degrees - ((degrees - start) / 360).rounded(.down) * 360
    }
}
