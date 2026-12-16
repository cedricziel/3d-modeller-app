import CADModel
import Foundation
import Observation
import UniformTypeIdentifiers
import Testing
@testable import _D_Modeller

@Suite("CAD model document")
@MainActor
struct CADModelDocumentTests {
    private func undoManager() -> UndoManager {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        return undoManager
    }

    private let sphere = Feature(name: "Ball", kind: .primitive(PrimitiveFeature(.sphere(radius: 5))))

    @Test("A new document is empty with one part and reads/writes the cadmodel type")
    func newDocument() {
        let document = CADModelDocument()
        #expect(document.model.parts.map(\.name) == ["Part1"])
        #expect(document.model.parts[0].features.isEmpty)
        #expect(document.model.parameters.isEmpty)
        #expect(CADModelDocument.readableContentTypes == [.cadModel])
        #expect(UTType.cadModel.identifier == "com.example.3dmodeller.cadmodel")
        #expect(UTType.cadModel.preferredFilenameExtension == "cadmodel")
    }

    @Test("Edits register a named undo step that restores the previous value, and redo reapplies it")
    func undoRedo() {
        let undoManager = undoManager()
        let document = CADModelDocument()
        let sphere = sphere
        document.edit("Add Ball", undoManager: undoManager) { $0.parts[0].features.append(sphere) }
        #expect(document.model.parts[0].features == [sphere])
        #expect(undoManager.undoActionName == "Add Ball")

        undoManager.undo()
        #expect(document.model.parts[0].features.isEmpty)
        #expect(undoManager.redoActionName == "Add Ball")

        undoManager.redo()
        #expect(document.model.parts[0].features == [sphere])
        #expect(undoManager.canUndo)
    }

    @Test("Repeated edits with the same coalescing key make one undo step, until another edit comes between")
    func coalescing() {
        let undoManager = undoManager()
        let document = CADModelDocument()
        let colours = ["#111111", "#222222", "#333333"].compactMap(HexColor.init)
        for colour in colours {
            document.edit("Set appearance of Part1", coalescing: "part", undoManager: undoManager) {
                $0.parts[0].appearance = Appearance(color: colour)
            }
        }
        #expect(document.model.parts[0].appearance?.color.hex == "#333333")

        undoManager.undo()
        #expect(document.model.parts[0].appearance == nil)
        #expect(!undoManager.canUndo)

        undoManager.redo()
        #expect(document.model.parts[0].appearance?.color.hex == "#333333")
        let sphere = sphere
        document.edit("Add Ball", undoManager: undoManager) { $0.parts[0].features.append(sphere) }
        document.edit("Set appearance of Part1", coalescing: "part", undoManager: undoManager) {
            $0.parts[0].appearance = Appearance(color: colours[0])
        }

        undoManager.undo()
        #expect(document.model.parts[0].appearance?.color.hex == "#333333")
        #expect(document.model.parts[0].features == [sphere])
    }

    @Test("An edit that changes nothing registers nothing")
    func noOpEdit() {
        let undoManager = undoManager()
        let document = CADModelDocument()
        document.edit("Nothing", undoManager: undoManager) { _ in }
        #expect(!undoManager.canUndo)
    }

    @Test("Edits notify observers")
    func publishes() {
        let document = CADModelDocument()
        nonisolated(unsafe) var notified = 0
        withObservationTracking { _ = document.model } onChange: { notified += 1 }
        let sphere = sphere
        document.edit("Add Ball", undoManager: nil) { $0.parts[0].features.append(sphere) }
        #expect(notified == 1)
    }

    @Test("A file's contents round-trip through the snapshot written and read")
    func fileContents() async throws {
        let document = CADModelDocument()
        let sphere = sphere
        document.edit("Add Ball", undoManager: nil) { $0.parts[0].features.append(sphere) }
        let written = try CADModelDocument.fileWrapper(for: try await document.snapshot(contentType: .cadModel))
        let read = try CADModelDocument.model(from: written)
        #expect(read == document.model)
        #expect(throws: CocoaError.self) { try CADModelDocument.model(from: FileWrapper(directoryWithFileWrappers: [:])) }
    }

    @Test("Applying a snapshot from disk replaces the model and tells the session")
    func applySnapshot() async throws {
        let document = CADModelDocument()
        var changes: [CADDocument] = []
        document.onChange = { changes.append($0) }
        var loaded = CADDocument()
        loaded.parts[0].features.append(sphere)
        try await document.apply(snapshot: loaded, previous: nil)
        #expect(document.model == loaded)
        #expect(changes == [loaded])
    }

    @Test("Reverting to the file drops the undo steps made before it, so undo cannot bring them back")
    func revertClearsUndo() async throws {
        let undoManager = undoManager()
        let saved = CADDocument()
        let document = CADModelDocument(model: saved)
        let sphere = sphere
        document.edit("Add Ball", undoManager: undoManager) { $0.parts[0].features.append(sphere) }
        try await document.apply(snapshot: saved, previous: saved)
        #expect(document.model == saved)
        #expect(!undoManager.canUndo)
    }
}
