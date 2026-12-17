import OCCTSwift

enum Naming {
    static func fallback(_ count: Int, feature: String, existing: Set<String> = []) -> [[String]] {
        var next = 0
        return (0..<count).map { _ in [freeName(feature, &next, existing)] }
    }

    static func freeName(_ feature: String, _ next: inout Int, _ existing: Set<String>) -> String {
        while existing.contains("\(feature).face[\(next)]") { next += 1 }
        defer { next += 1 }
        return "\(feature).face[\(next)]"
    }

    /// Names the faces of a freshly made primitive by the role each plays in its own frame.
    static func roles(of shape: Shape, feature: String, role: (Face) -> String) -> [[String]] {
        shape.subShapes(ofType: .face).map { face in
            [Face(face).map { "\(feature).\(role($0))" } ?? "\(feature).face"]
        }
    }

    static func boxRole(_ face: Face) -> String {
        let n = face.normal ?? .zero
        let magnitudes = [abs(n.x), abs(n.y), abs(n.z)]
        switch magnitudes.firstIndex(of: magnitudes.max()!)! {
        case 0: return n.x < 0 ? "left" : "right"
        case 1: return n.y < 0 ? "front" : "back"
        default: return n.z < 0 ? "bottom" : "top"
        }
    }

    static func axialRole(_ face: Face) -> String {
        guard face.surfaceType == .plane else { return "side" }
        return (face.normal?.z ?? 0) < 0 ? "bottom" : "top"
    }
}

extension Naming {
    struct Input {
        let shape: Shape
        let names: [[String]]
    }

    /// Names the faces of an operation's result from the inputs they came from, following OCCT's history: a face
    /// left alone or modified keeps its names; a face generated from a named face gets `generatedFromFace(name)`;
    /// a face generated from `edges[i]` gets `generatedFromEdge(i)`; every other face `<feature>.face[k]`.
    /// A face the operation splits gives each piece a number (see `pieceNames`), kept from then on.
    static func carry(
        _ inputs: [Input], into result: Shape, history: ShapeHistoryRef, feature: String,
        edges: [Shape] = [], generatedFromEdge: ((Int) -> String)? = nil,
        generatedFromFace: ((String) -> String)? = nil
    ) -> [[String]] {
        let faces = result.subShapes(ofType: .face)
        var names = [[String]](repeating: [], count: faces.count)
        func indices(of shapes: [Shape]) -> [Int] {
            shapes.compactMap { shape in faces.firstIndex { $0.isSame(as: shape) } }
        }
        var generated: [(index: Int, name: String)] = []
        for input in inputs {
            for (face, faceNames) in zip(input.shape.subShapes(ofType: .face), input.names) {
                let record = history.record(of: face)
                var targets = indices(of: record.modified)
                if let same = faces.firstIndex(where: { $0.isSame(as: face) }) { targets.append(same) }
                targets = targets.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
                var carried = faceNames
                var numbers: [String] = []
                if targets.count > 1, let primary = faceNames.first {
                    carried.removeAll { pieceNumber($0, of: primary) != nil }
                    let inUse = inputs.flatMap(\.names).flatMap(\.self)
                    numbers = pieceNames(of: faceNames, pieces: targets.map { faces[$0] }, inputNames: inUse)
                }
                for (position, index) in targets.enumerated() {
                    let own = numbers.isEmpty ? carried : carried + [numbers[position]]
                    for name in own where !names[index].contains(name) { names[index].append(name) }
                }
                if let generatedFromFace, let primary = faceNames.first {
                    generated += indices(of: record.generated).map { ($0, generatedFromFace(primary)) }
                }
            }
        }
        if let generatedFromEdge {
            for (position, edge) in edges.enumerated() {
                generated += indices(of: history.record(of: edge).generated).map { ($0, generatedFromEdge(position)) }
            }
        }
        for (index, name) in generated where names[index].isEmpty { names[index] = [name] }
        return fillGaps(names, feature: feature)
    }

    /// Gives every unnamed face the next free `<feature>.face[k]`.
    static func fillGaps(_ names: [[String]], feature: String) -> [[String]] {
        let existing = Set(names.flatMap(\.self))
        var next = 0
        return names.map { $0.isEmpty ? [freeName(feature, &next, existing)] : $0 }
    }

    /// Names of each solid's faces, looked up in the solid it was taken from.
    static func names(of part: Shape, in whole: Shape, names: [[String]]) -> [[String]] {
        let faces = whole.subShapes(ofType: .face)
        return part.subShapes(ofType: .face).map { face in
            faces.firstIndex { $0.isSame(as: face) }.map { names[$0] } ?? []
        }
    }
}

extension Naming {
    /// The name that numbers a piece of a split face: `<primary>[k]`. It sits among the face's names, so it follows
    /// the face through every later operation, and the pieces keep their numbers when other features move.
    static func pieceName(_ primary: String, _ number: Int) -> String { "\(primary)[\(number)]" }

    /// `k` when `name` is `<primary>[k]`.
    static func pieceNumber(_ name: String, of primary: String) -> Int? {
        guard name.hasPrefix(primary + "["), name.hasSuffix("]") else { return nil }
        return Int(name.dropFirst(primary.count + 1).dropLast())
    }

    /// The numbering names for the pieces a face of `faceNames` was split into, in the order of `pieces`. A face
    /// split for the first time numbers its pieces from 0 by centroid x, then y, then z. A piece that already had
    /// a number keeps it on the largest piece; the others take the next free numbers by centroid, so a split
    /// never renames a face that was already told apart.
    static func pieceNames(of faceNames: [String], pieces: [Shape], inputNames: [String]) -> [String] {
        guard let primary = faceNames.first else { return [] }
        let measured = pieces.map { piece -> (centre: [Double], area: Double) in
            let inertia = piece.surfaceInertia
            let c = inertia?.centerOfMass ?? .zero
            return ([c.x, c.y, c.z].map { ($0 * 1e6).rounded() }, inertia?.area ?? 0)
        }
        let byCentre = pieces.indices.sorted { measured[$0].centre.lexicographicallyPrecedes(measured[$1].centre) }
        var next = (inputNames.compactMap { pieceNumber($0, of: primary) }.max() ?? -1) + 1
        let inherited = faceNames.compactMap { pieceNumber($0, of: primary) }.min()
        let keeper = inherited == nil ? nil : byCentre.max { measured[$0].area < measured[$1].area }
        var names: [String] = Array(repeating: "", count: pieces.count)
        for index in byCentre {
            if index == keeper, let inherited {
                names[index] = pieceName(primary, inherited)
            } else {
                names[index] = pieceName(primary, next)
                next += 1
            }
        }
        return names
    }
}
