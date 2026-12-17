import simd

/// A curve of a sweep path, in part coordinates.
public enum PathSegment: Sendable, Hashable {
    case line(SIMD3<Double>, SIMD3<Double>)
    /// Runs from `start` through `mid` to `end`.
    case arc(start: SIMD3<Double>, mid: SIMD3<Double>, end: SIMD3<Double>)
    case circle(center: SIMD3<Double>, normal: SIMD3<Double>, radius: Double)

    var start: SIMD3<Double>? {
        switch self {
        case .line(let start, _), .arc(let start, _, _): start
        case .circle: nil
        }
    }

    var end: SIMD3<Double>? {
        switch self {
        case .line(_, let end), .arc(_, _, let end): end
        case .circle: nil
        }
    }

    /// The segment with its ends moved to `start` and `end`; a circle has no ends to move.
    func joined(start: SIMD3<Double>, end: SIMD3<Double>) -> PathSegment {
        switch self {
        case .line: .line(start, end)
        case .arc(_, let mid, _): .arc(start: start, mid: mid, end: end)
        case .circle: self
        }
    }

    var reversed: PathSegment {
        switch self {
        case .line(let start, let end): .line(end, start)
        case .arc(let start, let mid, let end): .arc(start: end, mid: mid, end: start)
        case .circle: self
        }
    }
}

enum PathChain {
    static let tolerance = 1e-4

    /// The segments joined end to end into one chain, each turned to run the same way. An open chain starts at its
    /// end nearer `anchor`; a closed one at its joint nearest `anchor`.
    static func ordered(
        _ segments: [PathSegment], startingNear anchor: SIMD3<Double>
    ) throws(FeatureError)
        -> [PathSegment]
    {
        guard !segments.isEmpty else { throw .sketch("the path has no curves") }
        if segments.contains(where: { $0.start == nil }) {
            guard segments.count == 1 else { throw .sketch("a circle can only be a path on its own") }
            return segments
        }
        func meets(_ a: SIMD3<Double>?, _ b: SIMD3<Double>?) -> Bool {
            guard let a, let b else { return false }
            return simd_distance(a, b) <= tolerance
        }
        let ends = segments.flatMap { [$0.start!, $0.end!] }
        if ends.contains(where: { end in ends.count { meets($0, end) } > 2 }) {
            throw .sketch("the path branches: more than two curves meet at one point")
        }
        var chain = [segments[0]]
        var rest = Array(segments.dropFirst())
        while !rest.isEmpty {
            if let index = rest.firstIndex(where: { meets($0.start, chain.last!.end) || meets($0.end, chain.last!.end) }
            ) {
                let next = rest.remove(at: index)
                chain.append(meets(next.start, chain.last!.end) ? next : next.reversed)
            } else if let index = rest.firstIndex(where: {
                meets($0.end, chain.first!.start) || meets($0.start, chain.first!.start)
            }) {
                let previous = rest.remove(at: index)
                chain.insert(meets(previous.end, chain.first!.start) ? previous : previous.reversed, at: 0)
            } else {
                throw .sketch("the path curves do not join end to end into one chain")
            }
        }
        let closed = chain.count > 1 && meets(chain.first!.start, chain.last!.end)
        if closed {
            let nearest = chain.indices.min { a, b in
                simd_distance(chain[a].start!, anchor) < simd_distance(chain[b].start!, anchor)
            }!
            chain = Array(chain[nearest...] + chain[..<nearest])
        } else if simd_distance(chain.last!.end!, anchor) < simd_distance(chain.first!.start!, anchor) {
            chain = chain.reversed().map(\.reversed)
        }
        return snapped(chain, closed: closed)
    }

    /// The chain with each curve starting exactly where the one before it ends (and a closed chain's last curve
    /// ending where the first starts), since the kernel joins curves only at coincident points.
    private static func snapped(_ chain: [PathSegment], closed: Bool) -> [PathSegment] {
        chain.indices.map { index in
            let start = index == 0 ? chain[0].start! : chain[index - 1].end!
            let end = closed && index == chain.count - 1 ? chain[0].start! : chain[index].end!
            return chain[index].joined(start: start, end: end)
        }
    }
}
