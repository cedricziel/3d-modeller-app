import simd

/// Where a sketch lies in space: its 2D x and y map to `xAxis` and `yAxis` from `origin`.
public struct SketchFrame: Sendable, Hashable {
    public var origin: SIMD3<Double>
    public var xAxis: SIMD3<Double>
    public var yAxis: SIMD3<Double>

    public init(origin: SIMD3<Double>, xAxis: SIMD3<Double>, yAxis: SIMD3<Double>) {
        self.origin = origin
        self.xAxis = xAxis
        self.yAxis = yAxis
    }

    public var normal: SIMD3<Double> { simd_cross(xAxis, yAxis) }

    /// The frame as a transform from sketch coordinates (x, y, normal) into part space.
    public var transform: RigidTransform {
        RigidTransform(rotation: simd_double3x3(columns: (xAxis, yAxis, normal)), translation: origin)
    }

    /// This frame moved by `transform`.
    public func transformed(by transform: RigidTransform) -> SketchFrame {
        SketchFrame(
            origin: transform.point(origin), xAxis: transform.direction(xAxis), yAxis: transform.direction(yAxis))
    }

    public func point(_ p: SIMD2<Double>) -> SIMD3<Double> { origin + p.x * xAxis + p.y * yAxis }

    /// XY: x = X, y = Y, normal +Z. XZ: x = X, y = Z, normal −Y. YZ: x = Y, y = Z, normal +X.
    public static func base(_ plane: SketchBasePlane, offset: Double) -> SketchFrame {
        let (x, y): (SIMD3<Double>, SIMD3<Double>) =
            switch plane {
            case .xy: (SIMD3(1, 0, 0), SIMD3(0, 1, 0))
            case .xz: (SIMD3(1, 0, 0), SIMD3(0, 0, 1))
            case .yz: (SIMD3(0, 1, 0), SIMD3(0, 0, 1))
            }
        return SketchFrame(origin: offset * simd_cross(x, y), xAxis: x, yAxis: y)
    }

    /// The plane of a planar face: the normal points out of the body, the origin is the coordinate origin projected
    /// onto the plane, x is `xReference(for:)` projected onto it, y = normal × x. Give the face in its body's own
    /// coordinates so the frame moves with the body.
    public static func face(_ face: FaceDescriptor, offset: Double) -> SketchFrame? {
        guard face.surface == .plane, let normal = face.normal, simd_length(normal) > 0 else { return nil }
        let n = simd_normalize(normal)
        let x = inPlane(xReference(for: n), of: n)
        return SketchFrame(origin: (simd_dot(face.centroid, n) + offset) * n, xAxis: x, yAxis: simd_cross(n, x))
    }

    /// The direction whose projection onto a face with normal `n` becomes the sketch's x axis: +X for faces whose
    /// normal is perpendicular to X, +Y for faces facing ±X (where the projection of X vanishes), and a smooth blend
    /// in between. A tangent field on a sphere cannot avoid a zero, so the x axis is undefined for two opposite
    /// normals, about 40° from ±X and off every coordinate plane; everywhere else it turns smoothly with the normal,
    /// so a face that tilts a little never turns its sketch a lot.
    static func xReference(for n: SIMD3<Double>) -> SIMD3<Double> {
        let weight = pow(n.x * n.x, 3)
        let angle = maximumTwist * (1 - weight)
        return SIMD3(1, reach * weight * cos(angle), reach * weight * sin(angle))
    }

    private static let reach = 4.0
    private static let maximumTwist = 40 * Double.pi / 180

    private static func inPlane(_ reference: SIMD3<Double>, of n: SIMD3<Double>) -> SIMD3<Double> {
        let projection = reference - simd_dot(reference, n) * n
        if simd_length(projection) > 1e-9 * simd_length(reference) { return simd_normalize(projection) }
        // Only at the zero of the field: any direction in the plane will do.
        let axis: SIMD3<Double> = abs(n.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        return simd_normalize(simd_cross(axis, n))
    }
}

/// Closed regions of a sketch placed in space, with curve names qualified by the sketch (`Sketch1.line3`).
public struct SketchProfile: Sendable, Equatable {
    public var frame: SketchFrame
    public var regions: [SketchRegion]

    public init(frame: SketchFrame, regions: [SketchRegion]) {
        self.frame = frame
        self.regions = regions
    }
}
