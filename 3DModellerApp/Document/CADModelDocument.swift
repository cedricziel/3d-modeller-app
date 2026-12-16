import CADModel
import Observation
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var cadModel: UTType { UTType(exportedAs: "com.example.3dmodeller.cadmodel") }
}

/// The open `.cadmodel` file. Every change goes through `edit`, which records it on the window's undo manager:
/// SwiftUI tracks unsaved changes, and so autosave, through that undo stack.
@MainActor
@Observable
final class CADModelDocument: Document {
    private(set) var model: CADDocument

    /// Called on every change, including undo, redo and a revert from disk, before observers re-render.
    @ObservationIgnored var onChange: ((CADDocument) -> Void)?

    /// The key and result of the last coalescing edit, while it is still the latest change.
    @ObservationIgnored private var coalesced: (key: String, model: CADDocument)?

    /// The undo manager the last edit registered with.
    @ObservationIgnored private weak var undoManager: UndoManager?

    nonisolated static var readableContentTypes: [UTType] { [.cadModel] }

    init(model: CADDocument = CADDocument()) {
        self.model = model
    }

    nonisolated static func model(from file: FileWrapper) throws -> CADDocument {
        guard file.isRegularFile, let data = file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        return try CADDocument(json: data)
    }

    nonisolated static func fileWrapper(for model: CADDocument) throws -> FileWrapper {
        try FileWrapper(regularFileWithContents: model.jsonData())
    }

    nonisolated func reader(configuration: sending ReadConfiguration) -> sending FileWrapperDocumentReader<CADDocument> {
        FileWrapperDocumentReader(configuration) { try Self.model(from: $0) }
    }

    nonisolated func writer(configuration: sending WriteConfiguration) -> sending FileWrapperDocumentWriter<CADDocument> {
        FileWrapperDocumentWriter(configuration) { snapshot, _ in try Self.fileWrapper(for: snapshot) }
    }

    func snapshot(contentType _: UTType) async throws -> sending CADDocument { model }

    /// Takes the model read from disk, on opening the file or reverting it.
    func apply(snapshot: sending CADDocument, previous: sending CADDocument?) async throws {
        coalesced = nil
        // After a revert, undoing an edit made before it would bring back what the revert discarded
        if previous != nil { undoManager?.removeAllActions(withTarget: self) }
        set(snapshot)
    }

    /// Records the change as an undo step. Edits with the same `coalescing` key that follow each other directly,
    /// such as the ticks of a colour picker drag, share one undo step.
    func edit(
        _ actionName: String, coalescing key: String? = nil, undoManager: UndoManager?,
        _ change: (inout CADDocument) -> Void
    ) {
        var updated = model
        change(&updated)
        guard updated != model else { return }
        if let key, let coalesced, coalesced.key == key, coalesced.model == model,
           undoManager?.undoActionName == actionName
        {
            set(updated)
        } else {
            replace(with: updated, actionName: actionName, undoManager: undoManager)
        }
        coalesced = key.map { ($0, updated) }
    }

    private func set(_ new: CADDocument) {
        guard new != model else { return }
        model = new
        onChange?(new)
    }

    private func replace(with new: CADDocument, actionName: String, undoManager: UndoManager?) {
        let old = model
        guard new != old else { return }
        set(new)
        guard let undoManager else { return }
        self.undoManager = undoManager
        let opensGroup = !undoManager.isUndoing && !undoManager.isRedoing
        if opensGroup { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self) { document in
            MainActor.assumeIsolated {
                document.replace(with: old, actionName: actionName, undoManager: undoManager)
            }
        }
        undoManager.setActionName(actionName)
        if opensGroup { undoManager.endUndoGrouping() }
    }
}
