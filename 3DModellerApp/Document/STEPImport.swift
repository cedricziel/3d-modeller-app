import AppKit
import CADModel
import Foundation
import UniformTypeIdentifiers

/// File ▸ Import STEP…: a STEP file becomes a stepImport feature that keeps the file's bytes in the document.
enum STEPImport {
    /// Adds the file at the end of the selected feature's part, or of a new part named after the file when no
    /// feature is selected. Returns the new feature's id.
    @discardableResult
    static func add(fileName: String, data: Data, selection: UUID?, to document: inout CADDocument) -> UUID {
        let partIndex =
            document.parts.firstIndex { $0.features.contains { $0.id == selection } }
            ?? {
                let base = (fileName as NSString).deletingPathExtension
                let names = Set(document.parts.map(\.name))
                document.parts.append(Part(name: names.contains(base) ? free("\(base) ", 2, names) : base))
                return document.parts.count - 1
            }()
        let feature = Feature(
            name: free("Import", 1, Set(document.parts[partIndex].features.map(\.name))),
            kind: .stepImport(STEPImportFeature(fileName: fileName, data: data)))
        document.parts[partIndex].features.append(feature)
        return feature.id
    }

    /// `base` followed by the lowest number from `first` on that is not taken.
    private static func free(_ base: String, _ first: Int, _ taken: Set<String>) -> String {
        (first...).lazy.map { "\(base)\($0)" }.first { !taken.contains($0) }!
    }

    /// Asks for a STEP file and reads it; nil when the user cancels. Throws a message for a file it cannot take.
    @MainActor
    static func chooseFile() async throws(STEPImportError) -> (name: String, data: Data)? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["step", "stp"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard await panel.begin() == .OK, let url = panel.url else { return nil }
        return try await read(url)
    }

    /// Reads off the main actor, since a file may be megabytes.
    @concurrent
    private static func read(_ url: URL) async throws(STEPImportError) -> (name: String, data: Data) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if let problem = STEPImportFeature.sizeProblem(size, file: url.lastPathComponent) {
            throw STEPImportError(message: problem)
        }
        do {
            return (url.lastPathComponent, try Data(contentsOf: url))
        } catch {
            throw STEPImportError(message: "\(url.lastPathComponent) could not be read: \(error.localizedDescription)")
        }
    }
}

struct STEPImportError: Error {
    let message: String
}
