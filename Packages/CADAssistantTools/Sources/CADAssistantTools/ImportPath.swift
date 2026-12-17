import CADModel
import Darwin
import Foundation

/// What the `import_step` tool may read: a plain STEP file at a relative path inside the folder the host grants,
/// reached without following any symbolic link.
enum ImportPath {
    static let extensions = ["step", "stp"]

    /// Reads off the caller's actor, since a file may be megabytes.
    @concurrent
    static func load(_ path: String, in directory: URL) async throws(ToolError) -> (name: String, data: Data) {
        try read(path, in: directory)
    }

    /// The file's name and bytes.
    static func read(_ path: String, in directory: URL) throws(ToolError) -> (name: String, data: Data) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
            throw ToolError("'path' contains a control character; give a plain relative path.")
        }
        guard !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~") else {
            throw ToolError("'\(trimmed)' is not relative; give a path inside the import folder.")
        }
        var folders = trimmed.split(separator: "/").map(String.init).filter { $0 != "." }
        guard !folders.contains("..") else {
            throw ToolError("'\(trimmed)' leaves the import folder; '..' is not allowed.")
        }
        guard let file = folders.popLast() else { throw ToolError("'\(trimmed)' names no file.") }
        guard !(folders + [file]).contains(where: { $0.hasPrefix(".") }) else {
            throw ToolError("'\(trimmed)' names a hidden file or folder.")
        }
        guard extensions.contains((file as NSString).pathExtension.lowercased()) else {
            throw ToolError("'\(trimmed)' is not a STEP file; give a .step or .stp file.")
        }

        var opened: [Int32] = []
        defer { opened.forEach { _ = Darwin.close($0) } }
        let root = Darwin.open(directory.resolvingSymlinksInPath().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard root >= 0 else { throw ToolError("The import folder \(directory.path) does not exist yet.") }
        opened.append(root)
        var parent = root
        for name in folders {
            let next = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else {
                throw errno == ENOENT
                    ? ToolError("'\(trimmed)' does not exist in the import folder.")
                    : ToolError("'\(trimmed)' goes through \(name), which is not a folder.")
            }
            opened.append(next)
            parent = next
        }
        let descriptor = openat(parent, file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw switch errno {
            case ENOENT: ToolError("'\(trimmed)' does not exist in the import folder.")
            case ELOOP: ToolError("'\(trimmed)' is a symbolic link; only plain files are imported.")
            default: ToolError("Could not open '\(trimmed)': \(String(cString: strerror(errno))).")
            }
        }
        opened.append(descriptor)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw ToolError("'\(trimmed)' is not a file.")
        }
        if let problem = STEPImportFeature.sizeProblem(Int(info.st_size), file: "'\(trimmed)'") {
            throw ToolError(problem)
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        guard let data = try? handle.readToEnd() ?? Data() else { throw ToolError("Could not read '\(trimmed)'.") }
        return (file, data)
    }
}
