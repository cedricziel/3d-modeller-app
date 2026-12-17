@testable import CADModel
import Foundation
import simd
import Testing

@Suite("Sketch frames on faces")
struct SketchFrameTests {
    private func frame(tilt degrees: Double, toward direction: SIMD3<Double>) throws -> SketchFrame {
        let radians = degrees * .pi / 180
        let normal = cos(radians) * SIMD3<Double>(1, 0, 0) + sin(radians) * direction
        let face = FaceDescriptor(names: ["Wall.side"], surface: .plane, centroid: 10 * normal, area: 1, normal: normal)
        return try #require(SketchFrame.face(face, offset: 0))
    }

    @Test("A face facing +X sketches with x along +Y and y along +Z")
    func facingX() throws {
        let frame = try frame(tilt: 0, toward: SIMD3(0, 0, 1))

        #expect(simd_distance(frame.xAxis, SIMD3(0, 1, 0)) < 1e-12)
        #expect(simd_distance(frame.yAxis, SIMD3(0, 0, 1)) < 1e-12)
    }

    @Test(
        "Tilting a face a tenth of a degree further from +X barely turns its sketch axes",
        arguments: [SIMD3<Double>(0, 1, 0), SIMD3<Double>(0, 0, 1)])
    func axesContinuousNearX(direction: SIMD3<Double>) throws {
        for tilt in stride(from: 0.0, through: 30, by: 0.1) {
            let (a, b) = (try frame(tilt: tilt, toward: direction), try frame(tilt: tilt + 0.1, toward: direction))
            let turn = acos(min(1, simd_dot(a.xAxis, b.xAxis))) * 180 / .pi
            #expect(turn < 1, "x axis turns \(turn)° between tilts \(tilt)° and \(tilt + 0.1)°")
        }
    }
}
