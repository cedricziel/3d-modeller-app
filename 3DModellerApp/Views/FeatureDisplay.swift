import CADModel
import SwiftUI

struct FeatureProperty: Hashable {
    let label: String
    let value: String
}

extension FeatureKind {
    var title: String {
        switch self {
        case .primitive(let primitive):
            switch primitive.shape {
            case .box: "Box"
            case .cylinder: "Cylinder"
            case .sphere: "Sphere"
            case .cone: "Cone"
            case .torus: "Torus"
            }
        case .boolean: "Boolean"
        case .transform: "Transform"
        case .fillet: "Fillet"
        case .chamfer: "Chamfer"
        case .shell: "Shell"
        case .sketch: "Sketch"
        case .extrude: "Extrude"
        case .revolve: "Revolve"
        case .sweep: "Sweep"
        case .loft: "Loft"
        case .pattern: "Pattern"
        case .mirror: "Mirror"
        case .hole: "Hole"
        case .stepImport: "STEP Import"
        }
    }

    var symbolName: String {
        switch self {
        case .primitive(let primitive):
            switch primitive.shape {
            case .box: "cube"
            case .cylinder: "cylinder"
            case .sphere: "circle"
            case .cone: "cone"
            case .torus: "circle.circle"
            }
        case .boolean: "square.on.square.intersection.dashed"
        case .transform: "move.3d"
        case .fillet: "rectangle.roundedtop"
        case .chamfer: "octagon"
        case .shell: "cube.transparent"
        case .sketch: "pencil.and.outline"
        case .extrude: "arrow.up.square"
        case .revolve: "arrow.triangle.2.circlepath"
        case .sweep: "point.topleft.down.to.point.bottomright.curvepath"
        case .loft: "square.stack.3d.up"
        case .pattern: "square.grid.3x1.below.line.grid.1x2"
        case .mirror: "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .hole: "circle.dotted"
        case .stepImport: "square.and.arrow.down"
        }
    }

    var properties: [FeatureProperty] {
        switch self {
        case .primitive(let primitive):
            return primitive.shape.properties + primitive.placement.properties
                + [FeatureProperty(label: "Operation", value: primitive.operation.label)]
        case .boolean(let boolean):
            return [
                FeatureProperty(label: "Operation", value: boolean.operation.rawValue.capitalized),
                FeatureProperty(label: "Target", value: boolean.target),
                FeatureProperty(label: "Tools", value: boolean.tools.joined(separator: ", ")),
            ]
        case .transform(let transform):
            return [FeatureProperty(label: "Body", value: transform.body)] + transform.placement.properties
        case .fillet(let fillet):
            return [
                FeatureProperty(label: "Body", value: fillet.body),
                FeatureProperty(label: "Edges", value: fillet.edges.label),
                FeatureProperty(label: "Radius", value: fillet.radius.description),
            ]
        case .chamfer(let chamfer):
            return [
                FeatureProperty(label: "Body", value: chamfer.body),
                FeatureProperty(label: "Edges", value: chamfer.edges.label),
                FeatureProperty(label: "Distance", value: chamfer.distance.description),
            ]
        case .shell(let shell):
            return [
                FeatureProperty(label: "Body", value: shell.body),
                FeatureProperty(label: "Open faces", value: shell.faces.label),
                FeatureProperty(label: "Thickness", value: shell.thickness.description),
            ]
        case .sketch(let sketch):
            return [
                FeatureProperty(label: "Plane", value: sketch.plane.label),
                FeatureProperty(label: "Entities", value: sketch.entities.countLabel),
                FeatureProperty(label: "Constraints", value: "\(sketch.constraints.count)"),
            ]
        case .extrude(let extrude):
            return [
                FeatureProperty(label: "Sketch", value: extrude.sketch),
                FeatureProperty(label: "Regions", value: extrude.regions.regionsLabel),
                FeatureProperty(label: "Extent", value: extrude.extentLabel),
                FeatureProperty(label: "Operation", value: extrude.operation.label),
            ]
        case .revolve(let revolve):
            return [
                FeatureProperty(label: "Sketch", value: revolve.sketch),
                FeatureProperty(label: "Regions", value: revolve.regions.regionsLabel),
                FeatureProperty(label: "Axis", value: revolve.axis.label),
                FeatureProperty(label: "Angle", value: "\(revolve.angle)°"),
                FeatureProperty(label: "Operation", value: revolve.operation.label),
            ]
        case .sweep(let sweep):
            let path =
                switch sweep.path {
                case .sketch(let sketch, let entities):
                    entities.isEmpty ? sketch : "\(sketch): \(entities.joined(separator: ", "))"
                case .edges(let body, let edges): "\(edges.label) of \(body)"
                }
            return [
                FeatureProperty(label: "Sketch", value: sweep.sketch),
                FeatureProperty(label: "Regions", value: sweep.regions.regionsLabel),
                FeatureProperty(label: "Path", value: path),
                FeatureProperty(label: "Operation", value: sweep.operation.label),
            ]
        case .loft(let loft):
            let sections = loft.sections.map { section in
                section.regions.isEmpty ? section.sketch : "\(section.sketch) (\(section.regions.regionsLabel))"
            }
            return [
                FeatureProperty(label: "Sections", value: sections.joined(separator: " → ")),
                FeatureProperty(label: "Surface", value: loft.ruled ? "Ruled" : "Smooth"),
                FeatureProperty(label: "Operation", value: loft.operation.label),
            ]
        case .pattern(let pattern):
            let layout: [FeatureProperty] =
                switch pattern.layout {
                case .linear(let direction, let spacing):
                    [
                        FeatureProperty(label: "Direction", value: direction.label),
                        FeatureProperty(label: "Spacing", value: spacing.description),
                    ]
                case .circular(let origin, let axis, let angle):
                    [
                        FeatureProperty(label: "Axis", value: "\(axis.label) through \(origin.label)"),
                        FeatureProperty(label: "Angle", value: "\(angle)°"),
                    ]
                }
            return [
                FeatureProperty(label: "Body", value: pattern.body),
                FeatureProperty(label: "Count", value: pattern.count.description),
            ] + layout
        case .mirror(let mirror):
            return [
                FeatureProperty(label: "Body", value: mirror.body),
                FeatureProperty(label: "Plane", value: mirror.plane.label),
            ]
        case .hole(let hole):
            var properties = [
                FeatureProperty(label: "Body", value: hole.body),
                FeatureProperty(label: "Face", value: hole.face.description),
                FeatureProperty(
                    label: "Positions", value: hole.positions.map { "(\($0.x), \($0.y))" }.joined(separator: ", ")),
                FeatureProperty(label: "Diameter", value: hole.diameter.description),
                FeatureProperty(label: "Depth", value: hole.depth?.description ?? "Through all"),
            ]
            switch hole.head {
            case .plain: break
            case .counterbore(let diameter, let depth):
                properties.append(FeatureProperty(label: "Counterbore", value: "⌀\(diameter), depth \(depth)"))
            case .countersink(let diameter, let angle):
                properties.append(FeatureProperty(label: "Countersink", value: "⌀\(diameter), \(angle)°"))
            }
            return properties
        case .stepImport(let stepImport):
            return [
                FeatureProperty(
                    label: "File",
                    value: "\(stepImport.fileName) (\(stepImport.data.count.formatted(.byteCount(style: .file))))")
            ] + stepImport.placement.properties
                + [FeatureProperty(label: "Operation", value: stepImport.operation.label)]
        }
    }
}

extension PrimitiveShape {
    var properties: [FeatureProperty] {
        switch self {
        case .box(let width, let depth, let height):
            [
                .init(label: "Width (X)", value: width.description),
                .init(label: "Depth (Y)", value: depth.description),
                .init(label: "Height (Z)", value: height.description),
            ]
        case .cylinder(let radius, let height):
            [.init(label: "Radius", value: radius.description), .init(label: "Height (Z)", value: height.description)]
        case .sphere(let radius):
            [.init(label: "Radius", value: radius.description)]
        case .cone(let bottomRadius, let topRadius, let height):
            [
                .init(label: "Bottom radius", value: bottomRadius.description),
                .init(label: "Top radius", value: topRadius.description),
                .init(label: "Height (Z)", value: height.description),
            ]
        case .torus(let majorRadius, let minorRadius):
            [
                .init(label: "Major radius", value: majorRadius.description),
                .init(label: "Minor radius", value: minorRadius.description),
            ]
        }
    }
}

extension Placement {
    var properties: [FeatureProperty] {
        [
            FeatureProperty(label: "Position", value: translation.label),
            FeatureProperty(label: "Rotation", value: "\(rotationDegrees)° about \(rotationAxis.label)"),
        ]
    }
}

extension SketchPlane {
    var label: String {
        let offset = self.offset == .number(0) ? "" : ", offset \(self.offset)"
        return switch self {
        case .base(let base, _): base.rawValue + offset
        case .face(let body, let face, _): "\(face) of \(body)" + offset
        }
    }
}

extension [SketchEntity] {
    var countLabel: String {
        let counts = Dictionary(grouping: self, by: \.geometry.typeName).mapValues(\.count)
        let parts = ["line", "arc", "circle", "point"].compactMap { kind in
            counts[kind].map { "\($0) \(kind)\($0 == 1 ? "" : "s")" }
        }
        return parts.isEmpty ? "none" : parts.joined(separator: ", ")
    }
}

extension SketchEntity {
    var label: String {
        func point(_ p: SketchPoint2) -> String { "(\(Scalar.number(p.x)), \(Scalar.number(p.y)))" }
        let text =
            switch geometry {
            case .point(let at): "point \(point(at))"
            case .line(let start, let end): "line \(point(start)) to \(point(end))"
            case .circle(let center, let radius): "circle centre \(point(center)) r \(Scalar.number(radius))"
            case .arc(let center, let radius, let start, let end):
                "arc centre \(point(center)) r \(Scalar.number(radius)), \(Scalar.number(start))° to \(Scalar.number(end))°"
            }
        return construction ? text + ", construction" : text
    }
}

extension SketchConstraint {
    var label: String {
        var text = "\(kind.rawValue) " + (points + entities).joined(separator: ", ")
        if let value { text += " = \(value)\(kind == .angle ? "°" : "")" }
        if let at, at.count == 2 { text += " at (\(at[0]), \(at[1]))" }
        return text
    }
}

extension [String] {
    var regionsLabel: String { isEmpty ? "All" : joined(separator: ", ") }
}

extension ExtrudeFeature {
    var extentLabel: String {
        let text =
            switch extent {
            case .distance(let value): "\(value)"
            case .symmetric(let value): "\(value) symmetric"
            case .throughAll: "Through all"
            case .upToFace(let body, let face): "Up to \(face) of \(body)"
            }
        return reversed ? text + ", reversed" : text
    }
}

extension RevolveAxis {
    var label: String {
        switch self {
        case .sketchLine(let line): line
        case .x: "X"
        case .y: "Y"
        case .z: "Z"
        case .edge(let body, let edge): "\(edge) of \(body)"
        }
    }
}

extension [GeometryReference] {
    var label: String { map(\.description).joined(separator: "; ") }
}

extension Vector3 {
    var label: String { "\(x), \(y), \(z)" }
}

extension SolidOperation {
    var label: String {
        switch self {
        case .newBody: "New body"
        case .join(let body): "Join \(body)"
        case .cut(let body): "Cut \(body)"
        case .intersect(let body): "Intersect \(body)"
        }
    }
}

extension FeatureStatus {
    var symbolName: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .skipped: "arrow.uturn.down.circle"
        case .suppressed: "pause.circle"
        }
    }

    var tint: Color {
        switch self {
        case .ok: .green
        case .failed: .red
        case .skipped: .orange
        case .suppressed: .secondary
        }
    }
}
