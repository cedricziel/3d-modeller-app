import CADModel
import SwiftUIAssistant

extension FeatureSpec {
    static let sweepLoftKeys = ["path", "pathEntities", "sections", "ruled"]

    var sweepKeysGiven: [String] {
        [("path", path != nil), ("pathEntities", pathEntities != nil)].filter(\.1).map(\.0)
    }

    var loftKeysGiven: [String] {
        [("sections", sections != nil), ("ruled", ruled != nil)].filter(\.1).map(\.0)
    }

    mutating func readSweepLoftFields(_ arguments: Arguments) throws(ToolError) {
        path = try arguments.string("path")
        pathEntities = try arguments.strings("pathEntities", "entity names")
        ruled = try arguments.bool("ruled")
        guard let items = try arguments.array("sections") else { return }
        sections = try items.enumerated().map { (index, item) throws(ToolError) in
            if let name = item.stringValue?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                return LoftSection(sketch: name)
            }
            guard let object = item.objectValue else {
                throw ToolError("Each of 'sections' is a sketch name or {\"sketch\": …, \"regions\": […]}.")
            }
            let section = try Arguments(object, allowed: ["sketch", "regions"])
            guard let sketch = try section.string("sketch") else {
                throw ToolError("sections[\(index)] needs 'sketch', the name of a sketch feature.")
            }
            return LoftSection(sketch: sketch, regions: try section.strings("regions", "entity names") ?? [])
        }
    }

    mutating func setSweep(_ sweep: SweepFeature) {
        (type, sketch, regions) = ("sweep", sweep.sketch, sweep.regions)
        switch sweep.path {
        case .sketch(let name, let entities): (path, pathEntities) = (name, entities)
        case .edges(let body, let references): (edges, referenceBody) = (references, body)
        }
        setOperation(sweep.operation)
    }

    mutating func setLoft(_ loft: LoftFeature) {
        (type, sections, ruled) = ("loft", loft.sections, loft.ruled)
        setOperation(loft.operation)
    }

    func sweepKind(given: FeatureSpec) throws(ToolError) -> FeatureKind {
        try given.reject(dimensions: true, placement: true, tools: true, type: "sweep")
        try given.rejectKeys(["faces": given.faces != nil], type: "a sweep")
        guard let sketch else { throw ToolError("A sweep needs 'sketch', the sketch whose closed regions to sweep.") }
        let operation = try solidOperation(given: given)
        let sweepPath: SweepPath
        switch (path, edges) {
        case (let path?, nil):
            sweepPath = .sketch(path, entities: pathEntities ?? [])
        case (nil, let edges?):
            if pathEntities?.isEmpty == false {
                throw ToolError("A sweep along edges does not take 'pathEntities'.")
            }
            guard !edges.isEmpty else { throw ToolError("'edges' must name at least one edge of the path.") }
            let owner = try owningBody(operation, "A sweep along edges", of: "the edges belong")
            sweepPath = .edges(body: owner, edges: edges)
        case (nil, nil):
            throw ToolError(
                "A sweep needs 'path', a sketch whose lines and arcs form the path, or 'edges' of a body with "
                    + "'referenceBody'.")
        case (_?, _?):
            throw ToolError("A sweep follows 'path' or 'edges', not both.")
        }
        return .sweep(SweepFeature(sketch: sketch, regions: regions ?? [], path: sweepPath, operation: operation))
    }

    func loftKind(given: FeatureSpec) throws(ToolError) -> FeatureKind {
        try given.reject(dimensions: true, placement: true, tools: true, references: true, type: "loft")
        guard let sections, sections.count >= 2 else {
            throw ToolError("A loft needs 'sections', at least two sketch names in order, such as [\"Base\", \"Top\"].")
        }
        let operation = try solidOperation(given: given)
        return .loft(LoftFeature(sections: sections, ruled: ruled ?? false, operation: operation))
    }
}

extension ToolSchemas {
    static let sweepLoftParameters: [ToolParameter] = [
        .optionalString(
            "path",
            description: """
                sweep: the sketch whose lines and arcs, joined end to end, form the path (or one circle for a \
                closed ring). The sweep starts at the end nearest the profile; draw the profile across the path's \
                start. Or give 'edges' of a body with 'referenceBody' instead.
                """),
        .custom(
            "pathEntities",
            description: """
                sweep: only these curves of the 'path' sketch, such as ["line1", "arc1"]; they may be \
                construction curves. Leave out to use every non-construction curve.
                """,
            schema: ["type": "array", "items": ["type": "string"]]),
        .custom(
            "sections",
            description: """
                loft: two or more sketches in order, each a name or {"sketch": …, "regions": [entity]} to pick \
                one closed region; each section must give exactly one region (holes go through holes).
                """,
            schema: [
                "type": "array",
                "items": [
                    "anyOf": [
                        ["type": "string"],
                        [
                            "type": "object",
                            "properties": [
                                "sketch": ["type": "string"],
                                "regions": ["type": "array", "items": ["type": "string"]],
                            ],
                            "required": ["sketch"],
                        ],
                    ]
                ],
            ]),
        ToolParameter(
            name: "ruled", type: .boolean,
            description: "loft: straight lines between neighbouring sections; false (default) is smooth.",
            required: false),
    ]
}
