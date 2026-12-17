import OCCTSwift
import simd

extension Kernel {
    /// The solid joined with a copy at each placement. The faces of the copy at `copies[i]` are named
    /// `<feature>.copy<i + 2>[<name>]`, so the original counts as copy 1.
    public static func pattern(_ solid: Solid, copies: [Placement], feature: String) throws -> Solid {
        for placement in copies { try validate(placement) }
        var result = solid
        for (index, placement) in copies.enumerated() {
            let copy = try OCCTSerial.withLock {
                Solid(
                    shape: try placed(solid.shape, placement),
                    faceNames: prefixed(solid.faceNames, "\(feature).copy\(index + 2)"),
                    palette: prefixed(solid.palette, "\(feature).copy\(index + 2)"))
            }
            result = try boolean(.union, result, copy, feature: feature)
        }
        return result
    }

    /// The solid joined with its mirror image across the plane through `planeOrigin` with `normal`. The image's
    /// faces are named `<feature>.image[<name>]`.
    public static func mirror(
        _ solid: Solid, planeOrigin: SIMD3<Double>, normal: SIMD3<Double>, feature: String
    ) throws -> Solid {
        let values = [planeOrigin, normal].flatMap { [$0.x, $0.y, $0.z] }
        guard values.allSatisfy(\.isFinite) else {
            throw KernelError.invalidDimensions("mirror plane values must be finite")
        }
        guard simd_length(normal) > 1e-12 else { throw KernelError.invalidDimensions("mirror normal must not be zero") }
        let image = try OCCTSerial.withLock {
            guard let shape = solid.shape.mirrored(planeNormal: simd_normalize(normal), planeOrigin: planeOrigin),
                shape.isValid
            else { throw KernelError.operationFailed("mirror the solid") }
            return Solid(
                shape: shape, faceNames: prefixed(solid.faceNames, "\(feature).image"),
                palette: prefixed(solid.palette, "\(feature).image"))
        }
        return try boolean(.union, solid, image, feature: feature)
    }

    private static func prefixed(_ palette: [String: SIMD3<Double>], _ prefix: String) -> [String: SIMD3<Double>] {
        Dictionary(uniqueKeysWithValues: palette.map { ("\(prefix)[\($0.key)]", $0.value) })
    }

    /// Wraps every name in `prefix[…]`; a piece number stays the last bracket, `prefix[Plate.top][1]`.
    private static func prefixed(_ names: [[String]], _ prefix: String) -> [[String]] {
        names.map { faceNames in
            guard let primary = faceNames.first else { return [] }
            return faceNames.map { name in
                Naming.pieceNumber(name, of: primary).map { Naming.pieceName("\(prefix)[\(primary)]", $0) }
                    ?? "\(prefix)[\(name)]"
            }
        }
    }
}
