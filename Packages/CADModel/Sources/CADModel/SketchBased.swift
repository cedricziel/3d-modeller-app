/// How far an extrude goes along its sketch plane's normal.
public enum ExtrudeExtent: Sendable, Hashable {
    case distance(Scalar)
    /// Half the distance to each side of the plane.
    case symmetric(Scalar)
    /// Through the whole target body, to both sides of the plane.
    case throughAll
    /// To a planar face parallel to the sketch plane.
    case upToFace(body: String, face: GeometryReference)
}

/// Sweeps closed regions of a sketch along its normal. `regions` names an entity of each loop to use; empty means
/// every region.
public struct ExtrudeFeature: Sendable, Hashable {
    public var sketch: String
    public var regions: [String]
    public var extent: ExtrudeExtent
    public var reversed: Bool
    public var operation: SolidOperation

    public init(
        sketch: String, regions: [String] = [], extent: ExtrudeExtent, reversed: Bool = false,
        operation: SolidOperation = .newBody
    ) {
        self.sketch = sketch
        self.regions = regions
        self.extent = extent
        self.reversed = reversed
        self.operation = operation
    }
}

public enum RevolveAxis: Sendable, Hashable {
    /// A line of the same sketch, from its start to its end.
    case sketchLine(String)
    case x, y, z
    /// A straight edge of a body.
    case edge(body: String, edge: GeometryReference)
}

/// Turns closed regions of a sketch about an axis by `angle` degrees, counter-clockwise about the axis direction.
public struct RevolveFeature: Sendable, Hashable {
    public var sketch: String
    public var regions: [String]
    public var axis: RevolveAxis
    public var angle: Scalar
    public var operation: SolidOperation

    public init(
        sketch: String, regions: [String] = [], axis: RevolveAxis, angle: Scalar = 360,
        operation: SolidOperation = .newBody
    ) {
        self.sketch = sketch
        self.regions = regions
        self.axis = axis
        self.angle = angle
        self.operation = operation
    }
}

public enum SweepPath: Sendable, Hashable {
    /// Lines, arcs or a circle of a sketch, chained end to end. Named entities may be construction curves; no names
    /// means every solid (non-construction) curve of the sketch.
    case sketch(String, entities: [String])
    /// Edges of a body, lines or circular arcs, chained end to end.
    case edges(body: String, edges: [GeometryReference])

    /// The sketch the path lies in.
    public var sketch: String? {
        if case .sketch(let sketch, _) = self { sketch } else { nil }
    }

    /// The body whose edges the path follows.
    public var referenceBody: String? {
        if case .edges(let body, _) = self { body } else { nil }
    }
}

/// Sweeps closed regions of a sketch along a path. The path starts at its end nearest the profile; the profile keeps
/// its angle to the path and corners are mitred.
public struct SweepFeature: Sendable, Hashable {
    public var sketch: String
    public var regions: [String]
    public var path: SweepPath
    public var operation: SolidOperation

    public init(sketch: String, regions: [String] = [], path: SweepPath, operation: SolidOperation = .newBody) {
        self.sketch = sketch
        self.regions = regions
        self.path = path
        self.operation = operation
    }
}

/// One profile of a loft: a sketch and the entity names that pick its region; empty when it has only one.
public struct LoftSection: Codable, Sendable, Hashable {
    public var sketch: String
    public var regions: [String]

    public init(sketch: String, regions: [String] = []) {
        self.sketch = sketch
        self.regions = regions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sketch = try container.decode(String.self, forKey: .sketch)
        regions = try container.decodeIfPresent([String].self, forKey: .regions) ?? []
    }
}

/// A solid through two or more sections in order, one region each; holes run through holes. `ruled` joins
/// neighbouring sections with straight lines, otherwise the surface passes smoothly through them all.
public struct LoftFeature: Sendable, Hashable {
    public var sections: [LoftSection]
    public var ruled: Bool
    public var operation: SolidOperation

    public init(sections: [LoftSection], ruled: Bool = false, operation: SolidOperation = .newBody) {
        self.sections = sections
        self.ruled = ruled
        self.operation = operation
    }
}
