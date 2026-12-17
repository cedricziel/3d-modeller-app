import SwiftUIAssistant
import Testing

@testable import CADAssistantTools

@MainActor
@Suite("Tool call labels")
struct ToolSummaryTests {
    private func label(_ tool: String, _ arguments: [String: JSONValue]) -> String? {
        CADTools.all(session: Harness().session).first { $0.name == tool }?.summary(arguments: arguments)
    }

    @Test("add_feature names the feature and its type")
    func addFeature() {
        #expect(label("add_feature", ["type": "hole", "name": "Mount"]) == "Add feature Mount (hole)")
        #expect(label("add_feature", ["name": "Mount"]) == "Add feature Mount")
        #expect(label("add_feature", ["type": "box"]) == "Add box feature")
        #expect(label("add_feature", [:]) == "Add feature")
    }

    @Test("edit_feature and delete_feature name the feature")
    func editAndDelete() {
        #expect(label("edit_feature", ["feature": "Mount", "depth": 4]) == "Edit feature Mount")
        #expect(label("edit_feature", [:]) == "Edit feature")
        #expect(label("delete_feature", ["feature": "Mount"]) == "Delete feature Mount")
    }

    @Test("add_sketch names the sketch and its plane")
    func addSketch() {
        #expect(label("add_sketch", ["name": "Base", "plane": "XY", "entities": []]) == "Add sketch Base on XY")
        #expect(label("add_sketch", ["plane": "XZ"]) == "Add sketch on XZ")
        #expect(label("add_sketch", [:]) == "Add sketch")
    }

    @Test("set_parameter shows the value, a removal or the number of parameters")
    func setParameter() {
        #expect(label("set_parameter", ["name": "width", "expression": 60]) == "Set parameter width = 60")
        #expect(label("set_parameter", ["name": "gap", "expression": "width / 2"]) == "Set parameter gap = width / 2")
        #expect(label("set_parameter", ["name": "width", "remove": true]) == "Remove parameter width")
        #expect(
            label("set_parameter", ["parameters": [["name": "a", "expression": 1], ["name": "b", "expression": 2]]])
                == "Set 2 parameters")
    }

    @Test("batch counts its edits")
    func batch() {
        let operation: JSONValue = ["tool": "set_parameter", "arguments": [:]]
        #expect(label("batch", ["operations": .array(Array(repeating: operation, count: 5))]) == "Batch · 5 edits")
        #expect(label("batch", ["operations": [operation]]) == "Batch · 1 edit")
        #expect(label("batch", [:]) == "Batch")
    }

    @Test("measure, find_geometry and export say what they look at")
    func reads() {
        #expect(label("measure", [:]) == "Measure")
        #expect(label("measure", ["kind": "distance", "a": [:]]) == "Measure distance")
        #expect(label("find_geometry", ["kind": "faces", "body": "Body1"]) == "Find faces of Body1")
        #expect(label("find_geometry", ["kind": "edges", "instance": "Lid"]) == "Find edges of Lid")
        #expect(label("find_geometry", [:]) == "Find geometry")
        #expect(label("export", ["format": "step"]) == "Export model as STEP")
        #expect(label("export", ["format": "stl", "instance": "Lid"]) == "Export Lid as STL")
        #expect(label("export", ["format": "3mf", "part": "Plate", "body": "Body2"]) == "Export Plate Body2 as 3MF")
    }

    @Test("Tools without a label fall back to their name")
    func others() {
        #expect(label("get_listing", [:]) == nil)
    }

    @Test("Odd argument types never break a label")
    func oddArguments() {
        #expect(label("add_feature", ["type": 3, "name": .null]) == "Add feature")
        #expect(label("batch", ["operations": "many"]) == "Batch")
    }
}
