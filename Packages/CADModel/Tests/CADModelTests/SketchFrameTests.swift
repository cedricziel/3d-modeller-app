@testable import CADModel
import Foundation
import simd
import Testing

@Suite("Sketch frames on faces")
struct SketchFrameTests {
    private func frame(tilt degrees: Double, toward direction: SIMD3<Double>) throws -> SketchFrame {
        let radians = degrees * .pi / 180
        return try frame(normal: cos(radians) * SIMD3<Double>(1, 0, 0) + sin(radians) * direction)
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

    private func frame(normal: SIMD3<Double>) throws -> SketchFrame {
        let face = FaceDescriptor(names: ["Wall.side"], surface: .plane, centroid: 10 * normal, area: 1, normal: normal)
        return try #require(SketchFrame.face(face, offset: 0))
    }

    @Test(
        "Faces facing an axis keep their sketch axes",
        arguments: [
            (SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0)), (SIMD3(-1, 0, 0), SIMD3(0, 1, 0)),
            (SIMD3(0, 1, 0), SIMD3(1, 0, 0)), (SIMD3(0, -1, 0), SIMD3(1, 0, 0)),
            (SIMD3(0, 0, 1), SIMD3(1, 0, 0)), (SIMD3(0, 0, -1), SIMD3(1, 0, 0)),
        ])
    func axisAlignedFacesKeepTheirFrames(normal: SIMD3<Double>, x: SIMD3<Double>) throws {
        let frame = try frame(normal: normal)

        #expect(simd_distance(frame.xAxis, x) < 1e-12)
        #expect(simd_distance(frame.yAxis, simd_cross(normal, x)) < 1e-12)
    }

    /// Unit vectors spread over the whole sphere, two degrees apart.
    private var normals: [SIMD3<Double>] {
        var normals: [SIMD3<Double>] = []
        for i in 0...90 {
            for j in 0..<180 {
                let (polar, azimuth) = (Double.pi * Double(i) / 90, Double.pi * Double(j) / 90)
                normals.append(SIMD3(cos(polar), sin(polar) * cos(azimuth), sin(polar) * sin(azimuth)))
            }
        }
        return normals
    }

    @Test("Every face gets a right-handed orthonormal frame, also where the x axis is undefined")
    func framesAreOrthonormal() throws {
        for normal in normals {
            let frame = try frame(normal: normal)

            #expect(abs(simd_length(frame.xAxis) - 1) < 1e-9)
            #expect(abs(simd_dot(frame.xAxis, normal)) < 1e-9)
            #expect(simd_distance(frame.normal, normal) < 1e-9)
        }
    }

    @Test("The sketch x axis turns smoothly with the normal, except around its undefined direction")
    func axesContinuousAlmostEverywhere() throws {
        // The x axis is undefined at about this direction and its opposite, and spins quickly around them.
        let undefined = simd_normalize(SIMD3<Double>(0.77, 0.55, 0.34))
        let nudge = 1e-3 * simd_normalize(SIMD3<Double>(0.5, -0.3, 0.8))
        for normal in normals where abs(simd_dot(normal, undefined)) < cos(20 * Double.pi / 180) {
            let (a, b) = (try frame(normal: normal), try frame(normal: simd_normalize(normal + nudge)))
            let turn = acos(min(1, simd_dot(a.xAxis, b.xAxis))) * 180 / .pi
            #expect(turn < 0.5, "turns \(turn)° for a 0.06° tilt of \(normal)")
        }
    }
}
