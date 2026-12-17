@testable import _D_Modeller
import CADModel
import CADModelKernel
import Foundation
import Testing

@Suite("Viewport statistics")
struct ViewportStatisticsTests {
    private let plate = Part(
        name: "Plate",
        features: [Feature(name: "Box", kind: .primitive(PrimitiveFeature(.box(width: 60, depth: 40, height: 5))))]
    )

    private var assembled: CADDocument {
        CADDocument(
            parts: [plate],
            assembly: Assembly(instances: [10, 20, 30].enumerated().map { index, height in
                Instance(
                    name: "Plate \(index + 1)", part: plate.id,
                    placement: Placement(translation: Vector3(0, 0, .number(height))))
            })
        )
    }

    @Test("The parts view counts the parts' own bodies and triangles")
    func parts() async throws {
        let result = try await RebuildEngine(kernel: OCCTGeometryKernel()).rebuild(assembled)
        let statistics = ViewportStatistics(result, content: .parts)

        #expect(statistics.instances == nil)
        #expect(statistics.bodies == 1)
        #expect(statistics.triangles == result.triangleCount)
    }

    @Test("The assembly view counts the placed instances, their bodies and the triangles drawn")
    func assembly() async throws {
        let result = try await RebuildEngine(kernel: OCCTGeometryKernel()).rebuild(assembled)
        let statistics = ViewportStatistics(result, content: .assembly)
        let drawn = result.displayBodies(.assembly)

        #expect(statistics.instances == 3)
        #expect(statistics.bodies == 3)
        #expect(statistics.triangles == drawn.reduce(0) { $0 + $1.mesh.triangleCount })
        #expect(statistics.triangles == 3 * result.triangleCount)
    }

    @Test("A failed instance draws nothing and is not counted")
    func failedInstance() async throws {
        var document = assembled
        document.assembly?.instances.append(Instance(name: "Ghost", part: UUID()))
        let result = try await RebuildEngine(kernel: OCCTGeometryKernel()).rebuild(document)

        #expect(ViewportStatistics(result, content: .assembly).instances == 3)
    }

    @Test("Labels singularise one and show instances only in the assembly")
    func labels() {
        let assembly = ViewportStatistics(instances: 15, bodies: 31, triangles: 100)
        #expect(assembly.instanceLabel == "15 instances")
        #expect(assembly.bodyLabel == "31 bodies")
        #expect(assembly.triangleLabel == "100 triangles")

        let single = ViewportStatistics(instances: nil, bodies: 1, triangles: 1)
        #expect(single.instanceLabel == nil)
        #expect(single.bodyLabel == "1 body")
        #expect(single.triangleLabel == "1 triangle")
    }
}
