import CADModel
import Foundation

/// Bodies are named by the order of the features that create them, so adding, deleting or changing a creating
/// feature renames every later body. This keeps each reference pointing at the same creating feature, and refuses
/// the edit when a referenced body would stop existing.
enum BodyReferenceRepair {
    static func apply(from before: CADDocument, to after: inout CADDocument) throws(ToolError) -> [String] {
        var notes: [String] = []
        var conflicts: [String] = []
        for partIndex in after.parts.indices {
            guard let old = before.parts.first(where: { $0.id == after.parts[partIndex].id }) else { continue }
            let owners = old.createdBodies()
            let newNames = Dictionary(uniqueKeysWithValues: after.parts[partIndex].createdBodies().map { ($1, $0) })
            for featureIndex in after.parts[partIndex].features.indices {
                let feature = after.parts[partIndex].features[featureIndex]
                var renamed: [String] = []
                var kind = feature.kind
                kind.renameBodyReferences { name in
                    guard let owner = owners[name] else { return name }
                    guard let newName = newNames[owner] else {
                        let creator = old.features.first { $0.id == owner }?.name ?? "?"
                        conflicts.append("\(feature.name) uses \(name), which \(creator) creates")
                        return name
                    }
                    if newName != name { renamed.append("\(newName) (was \(name))") }
                    return newName
                }
                after.parts[partIndex].features[featureIndex].kind = kind
                if !renamed.isEmpty {
                    notes.append("\(feature.name) now refers to \(renamed.joined(separator: ", "))")
                }
            }
            /// The body `user` should name now, or nil when it is unchanged or no longer exists.
            func renamed(_ name: String?, usedBy user: String) -> String? {
                guard let name, let owner = owners[name] else { return nil }
                guard let newName = newNames[owner] else {
                    let creator = old.features.first { $0.id == owner }?.name ?? "?"
                    conflicts.append("\(user) uses \(name), which \(creator) creates")
                    return nil
                }
                guard newName != name else { return nil }
                notes.append("\(user) now refers to \(newName) (was \(name))")
                return newName
            }
            let placed = Set(after.instances.filter { $0.part == old.id }.map(\.id))
            for index in after.instances.indices where placed.contains(after.instances[index].id) {
                let instance = after.instances[index]
                if let newName = renamed(instance.body, usedBy: instance.name) {
                    after.assembly?.instances[index].body = newName
                }
            }
            for index in after.joints.indices {
                let joint = after.joints[index]
                if placed.contains(joint.a.instance), let newName = renamed(joint.a.body, usedBy: joint.name) {
                    after.assembly?.joints[index].a.body = newName
                }
                if placed.contains(joint.b.instance), let newName = renamed(joint.b.body, usedBy: joint.name) {
                    after.assembly?.joints[index].b.body = newName
                }
            }
        }
        guard conflicts.isEmpty else {
            throw ToolError(
                "Nothing changed, because bodies that other features, instances or joints use would no longer exist: "
                    + conflicts.joined(separator: "; ")
                    + ". Change or delete those features first, or suppress the creating feature instead.")
        }
        return notes
    }
}
