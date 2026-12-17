@testable import CADAssistantTools
import CADModel
import SwiftUIAssistant
import Testing

@MainActor
@Suite("CAD skills")
struct CADSkillsTests {
    @Test("The bundled skills load")
    func bundled() {
        #expect(CADSkills.library.skills.map(\.name) == ["assemblies", "batch", "joints", "sketches"])
    }

    @Test("The batch skill teaches atomic, ordered writes and what cannot be batched")
    func batch() throws {
        let body = try #require(CADSkills.library.skill(named: "batch")).body
        #expect(body.hasPrefix("## Batching edits\n"))
        #expect(body.contains("one undo step"))
        #expect(body.contains("nothing is changed"))
    }

    @Test("The sketches skill teaches fully constraining, tangentAt joints and sketch face names")
    func sketches() throws {
        let body = try #require(CADSkills.library.skill(named: "sketches")).body
        #expect(body.hasPrefix("## Sketches\n"))
        #expect(body.contains("add_sketch"))
        #expect(body.contains("tangentAt"))
        #expect(body.contains("fully constrained"))
        #expect(body.contains("Extrude1.side[Sketch1.line3]"))
        #expect(body.contains("throughAll it is the cap behind the plane, against its normal"))
        #expect(!body.contains("Extrude1.start (on the sketch plane)"))
    }

    @Test("The sketches skill teaches sweeps and lofts with a worked example")
    func sweepsAndLofts() throws {
        let body = try #require(CADSkills.library.skill(named: "sketches")).body
        #expect(body.contains("## Sweeps and lofts\n"))
        #expect(body.contains(#""type": "sweep", "sketch": "Bend", "path": "BendPath""#))
        #expect(body.contains(#""type": "loft", "sections": ["Base", "Top"]"#))
        #expect(body.contains("Sweep1.end"))
        #expect(CADSkills.library.skill(named: "sketches")?.description.contains("sweep") == true)
        #expect(CADAssistantPrompt.system.contains("sweep (move a sketch's regions along a path)"))
    }

    @Test("The assemblies skill teaches instances")
    func assemblies() throws {
        let body = try #require(CADSkills.library.skill(named: "assemblies")).body
        #expect(body.hasPrefix("## Parts and assemblies\n"))
        #expect(body.contains("add_instance"))
    }

    @Test("The joints skill teaches mating, that aligned axes need flip, and motion")
    func joints() throws {
        let body = try #require(CADSkills.library.skill(named: "joints")).body
        #expect(body.hasPrefix("## Joints (mating)\n"))
        #expect(body.contains("however it was built") && body.contains("flip: true; leave it off only to turn the bolt over"))
        #expect(!body.contains("use flip if the axes point opposite ways"))
        #expect(body.contains("## Motion\n"))
        #expect(body.contains("move_joint(joint, value)"))
    }

    @Test("The CAD tools include the skill tools")
    func registered() {
        let session = CADSession(document: CADDocument(parts: [Part(name: "P")]), kernel: FakeKernel())
        let names = CADTools.all(session: session).map(\.name)
        #expect(names.contains("list_skills"))
        #expect(names.contains("get_skill"))
    }

    @Test("The prompt's skill index says when to use each skill, so the model can choose without loading it")
    func skillIndexSaysWhenToUse() {
        let prompt = CADAssistantPrompt.system
        #expect(prompt.contains("L or T sections"))
        #expect(prompt.contains("place it several times"))
        #expect(prompt.contains("instead of hand-computed placements"))
    }
}
