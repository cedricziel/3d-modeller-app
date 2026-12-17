import OCCTSwift
import simd

extension Kernel {
    /// Sweeps the profile's regions along the path, whose curves run end to end from where the profile lies. The
    /// profile keeps its angle to the path (corrected Frenet) and corners are mitred. Faces are named
    /// `<feature>.start` (in the profile plane), `<feature>.end` (where the path stops; neither on a closed path) and
    /// `<feature>.side[<curve name>]` for every face a profile curve sweeps.
    public static func sweep(_ profile: Profile, along path: [PathCurve], feature: String) throws -> Solid {
        guard !path.isEmpty else { throw KernelError.invalidDimensions("the sweep needs a path") }
        guard !profile.regions.isEmpty else { throw KernelError.invalidDimensions("the profile has no closed region") }
        return try OCCTSerial.withLock {
            let spine = try pathWire(path)
            let pieces = try profile.regions.map { region in
                try regionSolid(holes: region.holes.count, feature: feature) { hole in
                    let loop = hole.map { region.holes[$0] } ?? region.outer
                    return try pipe(loop, on: profile.plane, along: spine, feature: feature)
                }
            }
            return try fuse(pieces, feature: feature)
        }
    }

    /// Lofts a solid through the sections in order, each one region; holes are lofted through the holes in the
    /// same order. `ruled` joins neighbouring sections with straight lines, otherwise the surface runs smoothly
    /// through all of them. Faces are named `<feature>.start` (in the first section), `<feature>.end` (in the last)
    /// and `<feature>.side[<curve name>]` after the first section's curves.
    public static func loft(_ sections: [Profile], ruled: Bool, feature: String) throws -> Solid {
        guard sections.count >= 2 else { throw KernelError.invalidDimensions("a loft needs at least two sections") }
        guard sections.allSatisfy({ $0.regions.count == 1 }) else {
            throw KernelError.invalidDimensions("each loft section must be exactly one closed region")
        }
        let regions = sections.map { $0.regions[0] }
        let holes = regions[0].holes.count
        guard regions.allSatisfy({ $0.holes.count == holes }) else {
            throw KernelError.invalidDimensions("every loft section must have as many holes")
        }
        return try OCCTSerial.withLock {
            try regionSolid(holes: holes, feature: feature) { hole in
                let loops = regions.map { region in hole.map { region.holes[$0] } ?? region.outer }
                let wires = try zip(loops, sections).map { loop, section in try wire(loop, on: section.plane) }
                guard let shape = Shape.loft(profiles: wires, solid: true, ruled: ruled), shape.isValid,
                    let volume = shape.volume, volume > 0
                else {
                    throw KernelError.operationFailed("loft through the sections")
                }
                let names = ProfileNaming.chainNames(
                    of: shape, plane: sections[0].plane, curves: loops[0],
                    start: .section(sections[0].plane, loops[0]),
                    end: .section(sections[sections.count - 1].plane, loops[loops.count - 1]), feature: feature)
                return Solid(shape: shape, faceNames: names)
            }
        }
    }

    /// The outer loop's solid with each hole's solid cut away; `make(nil)` builds the outer one, `make(i)` hole i.
    /// Pipe shells and lofts take wires rather than faces with holes, so holes are swept on their own and cut.
    private static func regionSolid(holes: Int, feature: String, _ make: (Int?) throws -> Solid) throws -> Solid {
        var result = try make(nil)
        for hole in 0..<holes { result = try boolean(.subtract, result, try make(hole), feature: feature) }
        return result
    }

    private static func pipe(_ loop: [ProfileCurve], on plane: ProfilePlane, along spine: Shape, feature: String)
        throws -> Solid
    {
        guard let builder = PipeShellBuilder(spine: spine), let profile = Shape.fromWire(try wire(loop, on: plane))
        else {
            throw KernelError.operationFailed("set up the sweep")
        }
        builder.setFrenet(false)
        builder.setTransition(.right)
        builder.add(profile: profile)
        guard builder.build(), builder.makeSolid(), let shape = builder.shape, shape.isValid,
            let volume = shape.volume, volume > 0
        else {
            throw KernelError.operationFailed("sweep the profile along the path")
        }
        let names = ProfileNaming.chainNames(
            of: shape, plane: plane, curves: loop, start: builder.firstShape.map { .face($0) },
            end: builder.lastShape.map { .face($0) }, feature: feature)
        return Solid(shape: shape, faceNames: names)
    }

    private static func pathWire(_ path: [PathCurve]) throws -> Shape {
        let pieces = try path.map { curve -> Wire in
            let piece: Wire? =
                switch curve {
                case .line(let a, let b): simd_distance(a, b) > 1e-9 ? Wire.line(from: a, to: b) : nil
                case .arc(let start, let mid, let end): Wire.arc(start: start, midpoint: mid, end: end)
                case .circle(let center, let normal, let radius):
                    radius > 0 ? Wire.circle(origin: center, normal: normal, radius: radius) : nil
                }
            guard let piece else { throw KernelError.invalidDimensions("a path curve has no length") }
            return piece
        }
        guard let joined = pieces.count == 1 ? pieces[0] : Wire.join(pieces), let shape = Shape.fromWire(joined) else {
            throw KernelError.operationFailed("join the path curves into one wire")
        }
        return shape
    }
}
