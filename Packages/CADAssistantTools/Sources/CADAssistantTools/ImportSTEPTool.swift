import CADModel
import Foundation
import SwiftUIAssistant

public struct ImportSTEPTool: AssistantTool {
    let session: CADSession

    public init(session: CADSession) {
        self.session = session
    }

    public let name = "import_step"

    public let description = """
        Imports a STEP file (.step or .stp) from the import folder into a part as one fixed body: every solid in \
        the file, scaled to mm from the file's unit. The document keeps a copy of the file, so changing the file \
        later changes nothing. placement moves the body; operation newBody (the default) makes a new body, join, \
        cut or intersect combine it into 'body'. Its faces are named <feature>.face[<n>] in file order. path is \
        relative to the import folder. Returns the feature's status, every body's validity, volume and bounds, and \
        the changed listing lines.
        """

    public var parameters: [ToolParameter] {
        [
            .string("path", description: "The STEP file inside the import folder, e.g. \"bracket.step\"."),
            ToolSchemas.part,
            .optionalString(
                "name", description: "Unique feature name in the part. Defaults to Import and a number, e.g. Import2."),
            .custom(
                "placement",
                description: """
                    Where the body sits: rotated by rotationDegrees (degrees) about rotationAxis through the origin, \
                    then moved by translation (mm). Default: where the file puts it.
                    """,
                schema: ToolSchemas.placement),
            .enumParameter(
                "operation",
                description: "newBody (default) makes a new body; join, cut and intersect combine it into 'body'.",
                values: FeatureSpec.solidOperations, required: false),
            .optionalString("body", description: "The body to join, cut or intersect, such as Body1."),
        ]
    }

    public func summary(arguments: [String: JSONValue]) -> String? {
        guard let path = ToolLabel.text(arguments, "path") else { return "Import STEP file" }
        return "Import \((path as NSString).lastPathComponent)"
    }

    public func execute(arguments: [String: JSONValue]) async throws -> ToolExecutionResult {
        await session.importSTEP(arguments)
    }
}

extension CADSession {
    func importSTEP(_ raw: [String: JSONValue]) async -> ToolExecutionResult {
        let arguments: Arguments
        let file: (name: String, data: Data)
        do throws(ToolError) {
            arguments = try Arguments(raw, allowed: ["path", "part", "name", "placement", "operation", "body"])
            let path = try arguments.requiredString("path")
            guard let importDirectory else {
                throw ToolError("This host grants no import folder, so import_step cannot read files here.")
            }
            file = try await ImportPath.load(path, in: importDirectory)
        } catch {
            return .failure(error.description)
        }
        return await write { (document) throws(ToolError) in
            let partIndex = try document.partIndex(named: try arguments.string("part"))
            var given = try FeatureSpec(arguments)
            given.type = "stepImport"
            given.path = nil  // here 'path' names the file, not a sweep path
            given.importedFile = STEPImportFeature(fileName: file.name, data: file.data)
            let kind = try given.kind(given: given)
            let name = try arguments.string("name") ?? Naming.nextFeature("Import", in: document, part: partIndex)
            try Naming.checkFeatureName(name, in: document.parts[partIndex])
            let feature = Feature(name: name, kind: kind)
            document.parts[partIndex].features.append(feature)
            return WriteFocus(
                actionName: "Import \(file.name)",
                summary: "Imported \(file.name) as \(name) into part \(document.parts[partIndex].name)",
                feature: feature.id)
        }
    }
}
