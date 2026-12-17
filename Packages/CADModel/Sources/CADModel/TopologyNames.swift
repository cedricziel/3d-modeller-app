/// A unique display name for every face and edge of a body. A face goes by its primary name, with `[i]` when
/// several faces share it (a face split by a later feature). The kernel numbers the pieces when it splits the face
/// and the number stays among the face's names (`Plate.top[1]`), so pieces keep their names when other features move;
/// a face without such numbers is ordered by centroid x, then y, then z. An edge goes by
/// `edge(A, B)`, the sorted primary names of its faces, with `[i]` when several edges share them, ordered by midpoint.
public struct TopologyNames: Sendable, Equatable {
    public let faces: [String]
    public let edges: [String]

    public init(_ topology: BodyTopology) {
        faces = Self.disambiguate(
            topology.faces.map { $0.names.first ?? "face" }, centres: topology.faces.map(\.centroid),
            numbers: topology.faces.map { Self.pieceNumber(in: $0.names) })
        edges = Self.disambiguate(
            topology.edges.map { Self.edgeName(faces: $0.faces.map { topology.faces[$0].names.first ?? "face" }) },
            centres: topology.edges.map(\.midpoint))
    }

    public func names(_ kind: GeometryKind) -> [String] { kind == .faces ? faces : edges }

    static func edgeName(faces: [String]) -> String {
        "edge(\(faces.sorted().joined(separator: ", ")))"
    }

    /// Faces that share a base get `[i]`: the stored number when every one of them has its own, else the position
    /// in the centroid order.
    static func disambiguate(_ bases: [String], centres: [SIMD3<Double>], numbers: [Int?] = []) -> [String] {
        var names = bases
        for indices in Dictionary(grouping: bases.indices, by: { bases[$0] }).values where indices.count > 1 {
            let stored = indices.compactMap { numbers.indices.contains($0) ? numbers[$0] : nil }
            if stored.count == indices.count, Set(stored).count == stored.count {
                for (index, number) in zip(indices, stored) { names[index] = "\(bases[index])[\(number)]" }
            } else {
                for (piece, index) in ordered(indices, centres: centres).enumerated() {
                    names[index] = "\(bases[index])[\(piece)]"
                }
            }
        }
        return names
    }

    /// The smallest piece number `<primary>[k]` among a face's names.
    static func pieceNumber(in names: [String]) -> Int? {
        guard let primary = names.first else { return nil }
        let prefix = primary + "["
        return names.dropFirst().compactMap { name in
            name.hasPrefix(prefix) && name.hasSuffix("]") ? Int(name.dropFirst(prefix.count).dropLast()) : nil
        }.min()
    }

    static func ordered(_ indices: [Int], centres: [SIMD3<Double>]) -> [Int] {
        func key(_ index: Int) -> [Double] {
            let c = centres[index]
            return [c.x, c.y, c.z].map { ($0 * 1e6).rounded() }
        }
        return indices.sorted { key($0).lexicographicallyPrecedes(key($1)) }
    }
}
