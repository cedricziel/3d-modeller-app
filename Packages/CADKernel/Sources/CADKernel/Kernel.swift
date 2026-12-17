import OCCTSwift

public enum Kernel {
    public static func metrics(of solid: Solid) throws -> SolidMetrics {
        try OCCTSerial.withLock {
            let shape = solid.shape
            guard let bounds = shape.boundingBoxOptimal() else {
                throw KernelError.operationFailed("measure the solid")
            }
            let solids = shape.solids
            return SolidMetrics(
                volume: shape.volume,
                boundsMin: bounds.min,
                boundsMax: bounds.max,
                faceCount: shape.faceCount,
                edgeCount: shape.edgeCount,
                solidCount: solids.count,
                isValid: shape.isValid,
                isClosed: !solids.isEmpty && solids.allSatisfy(\.isValidSolid)
                    && shape.freeBounds(sewingTolerance: 0) == nil
            )
        }
    }

    public static func tessellate(_ solid: Solid, tolerance: Double = 0.001) throws -> KernelMesh {
        try OCCTSerial.withLock {
            guard let mesh = solid.shape.mesh(linearDeflection: tolerance, angularDeflection: 0.5) else {
                throw KernelError.operationFailed("tessellate the solid")
            }
            let colors = solid.faceColors.map { $0.map { SIMD3<Float>($0) } }
            guard colors.contains(where: { $0 != nil }) else {
                return KernelMesh(positions: mesh.vertices, indices: mesh.indices)
            }
            let faces = mesh.trianglesWithFaces().map(\.faceIndex)
            let (indices, runs) = groupedByColor(mesh.indices, faces: faces, colors)
            return KernelMesh(positions: mesh.vertices, indices: indices, colorRuns: runs)
        }
    }

    /// The triangles reordered so those of uncoloured faces come first, then one run per colour in order of first
    /// appearance. `faces` holds each triangle's face; a mismatch with the indices leaves everything uncoloured.
    private static func groupedByColor(_ indices: [UInt32], faces: [Int32], _ colors: [SIMD3<Float>?])
        -> (indices: [UInt32], runs: [KernelMesh.ColorRun])
    {
        guard faces.count * 3 == indices.count else { return (indices, []) }
        var palette: [SIMD3<Float>] = []
        var groupOfFace: [Int] = []
        for color in colors {
            guard let color else {
                groupOfFace.append(0)
                continue
            }
            let position = palette.firstIndex(of: color) ?? palette.count
            if position == palette.count { palette.append(color) }
            groupOfFace.append(position + 1)
        }
        let groups = faces.map { colors.indices.contains(Int($0)) ? groupOfFace[Int($0)] : 0 }
        var counts = [Int](repeating: 0, count: palette.count + 1)
        for group in groups { counts[group] += 1 }
        var starts = [Int](repeating: 0, count: counts.count)
        for group in 1..<counts.count { starts[group] = starts[group - 1] + counts[group - 1] }
        let runs = palette.indices.compactMap { group in
            counts[group + 1] == 0
                ? nil
                : KernelMesh.ColorRun(
                    color: palette[group], firstTriangle: starts[group + 1], triangleCount: counts[group + 1])
        }
        var sorted = [UInt32](repeating: 0, count: indices.count)
        var next = starts
        for (triangle, group) in groups.enumerated() {
            for corner in 0..<3 { sorted[3 * next[group] + corner] = indices[3 * triangle + corner] }
            next[group] += 1
        }
        return (sorted, runs)
    }
}
