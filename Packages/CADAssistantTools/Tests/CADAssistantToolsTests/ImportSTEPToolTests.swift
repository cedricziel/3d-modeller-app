@testable import CADAssistantTools
import CADModel
import Foundation
import SwiftUIAssistant
import Testing

@MainActor
@Suite("import_step")
struct ImportSTEPToolTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "cadtools-import-\(UUID().uuidString)")

    private func harness(granted: Bool = true) throws -> Harness {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let harness = Harness(CADDocument(parts: [Part(name: "Plate", features: [Fixtures.box("Base", 40, 40, 5)])]))
        if granted { harness.session.importDirectory = folder }
        return harness
    }

    private func place(_ text: String, at path: String) throws {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test("import_step stores the file in a new feature and reports the new body")
    func imports() async throws {
        let harness = try harness()
        try place("cube 10", at: "parts/cube.step")

        let result = try await harness.call(
            "import_step", ["path": "parts/cube.step", "placement": ["translation": ["z": 5]]])

        #expect(result.success, "\(result.message)")
        #expect(harness.commits == ["Import cube.step"])
        #expect(harness.features() == ["Base", "Import1"])
        #expect(
            harness.document.parts[0].features[1].kind
                == .stepImport(
                    STEPImportFeature(
                        fileName: "cube.step", data: Data("cube 10".utf8),
                        placement: Placement(translation: Vector3(0, 0, 5)))))
        #expect(result.message.contains("Import1: ok"))
        #expect(result.message.contains(#"+ Import1  STEP import "cube.step" at (0, 0, 5) → Body2"#))
    }

    @Test("import_step joins into a body under the given name")
    func joins() async throws {
        let harness = try harness()
        try place("cube 10", at: "cube.STP")

        let result = try await harness.call(
            "import_step", ["path": "cube.STP", "name": "Bracket", "operation": "join", "body": "Body1"])

        #expect(result.success, "\(result.message)")
        #expect(harness.features() == ["Base", "Bracket"])
        #expect(result.message.contains(#"+ Bracket  STEP import "cube.STP" at origin, join Body1 → Body1"#))
    }

    @Test("Unreadable data is committed as a failed feature, like any other failing feature")
    func unreadable() async throws {
        let harness = try harness()
        try place("junk", at: "junk.step")

        let result = try await harness.call("import_step", ["path": "junk.step"])

        #expect(result.message.contains("Import1: failed: not STEP data"), "\(result.message)")
    }

    @Test("Without an import folder the tool refuses")
    func noFolder() async throws {
        let refusal = try await harness(granted: false).refused("import_step", ["path": "cube.step"])

        #expect(refusal?.hasPrefix("This host grants no import folder") == true)
    }

    @Test(
        "Paths outside the import folder, hidden or not STEP are refused",
        arguments: [
            ("  ", "'path' must be a non-empty string."),
            ("/etc/passwd.step", "'/etc/passwd.step' is not relative; give a path inside the import folder."),
            ("~/a.step", "'~/a.step' is not relative; give a path inside the import folder."),
            ("../a.step", "'../a.step' leaves the import folder; '..' is not allowed."),
            ("a/../../a.step", "'a/../../a.step' leaves the import folder; '..' is not allowed."),
            (".hidden/a.step", "'.hidden/a.step' names a hidden file or folder."),
            ("a.txt", "'a.txt' is not a STEP file; give a .step or .stp file."),
            ("missing.step", "'missing.step' does not exist in the import folder."),
            ("a\u{7}.step", "'path' contains a control character; give a plain relative path."),
        ])
    func refusesPaths(path: String, message: String) async throws {
        let refusal = try await harness().refused("import_step", ["path": .string(path)])

        #expect(refusal == message)
    }

    @Test("A symbolic link is never followed, to a file or through a folder")
    func refusesLinks() async throws {
        let harness = try harness()
        let outside = FileManager.default.temporaryDirectory.appending(path: "cadtools-outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("cube 1".utf8).write(to: outside.appending(path: "secret.step"))
        try FileManager.default.createSymbolicLink(
            at: folder.appending(path: "link.step"), withDestinationURL: outside.appending(path: "secret.step"))
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "dir"), withDestinationURL: outside)

        let file = try await harness.refused("import_step", ["path": "link.step"])
        let directory = try await harness.refused("import_step", ["path": "dir/secret.step"])

        #expect(file == "'link.step' is a symbolic link; only plain files are imported.")
        #expect(directory == "'dir/secret.step' goes through dir, which is not a folder.")
    }

    @Test("A folder named like a STEP file, or a file over the size limit, is refused")
    func refusesFoldersAndLargeFiles() async throws {
        let harness = try harness()
        try FileManager.default.createDirectory(
            at: folder.appending(path: "folder.step"), withIntermediateDirectories: true)
        try Data(count: STEPImportFeature.maximumSize + 1).write(to: folder.appending(path: "large.step"))

        let directory = try await harness.refused("import_step", ["path": "folder.step"])
        let large = try await harness.refused("import_step", ["path": "large.step"])

        #expect(directory == "'folder.step' is not a file.")
        #expect(large?.hasPrefix("'large.step' is larger than the import limit of ") == true)
    }

    @Test("The label names the file")
    func label() {
        let tool = ImportSTEPTool(session: CADSession(document: CADDocument(), kernel: FakeKernel()))

        #expect(tool.summary(arguments: ["path": "parts/cube.step"]) == "Import cube.step")
        #expect(tool.summary(arguments: [:]) == "Import STEP file")
    }
}
