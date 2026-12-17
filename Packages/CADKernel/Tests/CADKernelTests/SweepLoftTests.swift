@testable import CADKernel
import Foundation
import Testing

private let xy = ProfilePlane(origin: .zero, xAxis: SIMD3(1, 0, 0), yAxis: SIMD3(0, 1, 0))

private func plane(z: Double) -> ProfilePlane {
    ProfilePlane(origin: SIMD3(0, 0, z), xAxis: SIMD3(1, 0, 0), yAxis: SIMD3(0, 1, 0))
}

private func square(_ half: Double, prefix: String) -> [ProfileCurve] {
    let corners = [SIMD2(-half, -half), SIMD2(half, -half), SIMD2(half, half), SIMD2(-half, half)]
    return corners.indices.map { index in
        ProfileCurve(name: "\(prefix)\(index + 1)", geometry: .line(corners[index], corners[(index + 1) % 4]))
    }
}

private func circle(_ radius: Double, name: String) -> [ProfileCurve] {
    [ProfileCurve(name: name, geometry: .circle(center: .zero, radius: radius))]
}

private func single(_ outer: [ProfileCurve], holes: [[ProfileCurve]] = [], on plane: ProfilePlane = xy) -> Profile {
    Profile(plane: plane, regions: [ProfileRegion(outer: outer, holes: holes)])
}

private func volume(_ solid: Solid) throws -> Double {
    try #require(try Kernel.metrics(of: solid).volume)
}

private func faceCount(_ name: String, in solid: Solid) -> Int {
    solid.faceNames.filter { $0.contains(name) }.count
}

@Suite("Sweeps and lofts")
struct SweepLoftTests {
    @Test("A circle swept along a straight line is a cylinder with a start, an end and one side")
    func circleAlongLine() throws {
        let solid = try Kernel.sweep(
            single(circle(5, name: "S.circle1")), along: [.line(.zero, SIMD3(0, 0, 30))], feature: "W"
        )

        #expect(try approx(volume(solid), Double.pi * 25 * 30))
        #expect(try approx(face("W.start", in: solid).centroid.z, 0))
        #expect(try approx(face("W.end", in: solid).centroid.z, 30))
        #expect(try face("W.side[S.circle1]", in: solid).surface == .cylinder)
        #expect(!names(solid).contains { $0.contains(".face[") })
    }

    @Test("A square swept round a corner mitres it and names each side after its line on both legs")
    func squareAroundCorner() throws {
        let solid = try Kernel.sweep(
            single(square(5, prefix: "S.line")),
            along: [.line(.zero, SIMD3(0, 0, 20)), .line(SIMD3(0, 0, 20), SIMD3(20, 0, 20))], feature: "W"
        )

        #expect(try approx(volume(solid), 4000))
        #expect(try approx(face("W.end", in: solid).centroid.x, 20))
        for index in 1...4 {
            #expect(faceCount("W.side[S.line\(index)]", in: solid) == 2, "S.line\(index)")
        }
        #expect(!names(solid).contains { $0.contains(".face[") })
    }

    @Test("A plate with a hole swept along a line and an arc keeps its hole")
    func holeAlongLineAndArc() throws {
        let profile = single(square(5, prefix: "S.line"), holes: [circle(2, name: "S.circle1")])
        let r = 20.0
        let arc = PathCurve.arc(
            start: SIMD3(0, 0, 20), mid: SIMD3(r - r * cos(.pi / 4), 0, 20 + r * sin(.pi / 4)),
            end: SIMD3(r, 0, 40)
        )
        let solid = try Kernel.sweep(profile, along: [.line(.zero, SIMD3(0, 0, 20)), arc], feature: "W")

        let area = 100 - Double.pi * 4
        #expect(try approx(volume(solid), area * (20 + Double.pi * r / 2), tolerance: 1e-4))
        #expect(faceCount("W.side[S.circle1]", in: solid) == 2)
        #expect(try approx(face("W.end", in: solid).centroid.x, r, tolerance: 1e-4))
    }

    @Test("A sweep along a closed path has no caps")
    func ring() throws {
        let profile = Profile(
            plane: ProfilePlane(origin: SIMD3(20, 0, 0), xAxis: SIMD3(1, 0, 0), yAxis: SIMD3(0, 0, 1)),
            regions: [ProfileRegion(outer: circle(2, name: "S.circle1"), holes: [])]
        )
        let solid = try Kernel.sweep(
            profile, along: [.circle(center: .zero, normal: SIMD3(0, 0, 1), radius: 20)], feature: "W"
        )

        #expect(try approx(volume(solid), 2 * Double.pi * 20 * Double.pi * 4, tolerance: 1e-4))
        #expect(names(solid) == ["W.side[S.circle1]"])
    }

    @Test("A sweep without a path or with a profile along its path is refused")
    func invalidSweeps() {
        #expect(throws: KernelError.self) {
            try Kernel.sweep(single(circle(5, name: "c")), along: [], feature: "W")
        }
        let flat = Profile(
            plane: ProfilePlane(origin: .zero, xAxis: SIMD3(0, 1, 0), yAxis: SIMD3(0, 0, 1)),
            regions: [ProfileRegion(outer: circle(2, name: "c"), holes: [])]
        )
        #expect(throws: KernelError.self) {
            try Kernel.sweep(flat, along: [.line(.zero, SIMD3(0, 30, 0))], feature: "W")
        }
    }

    @Test("A loft between two equal squares is a box")
    func loftBox() throws {
        let solid = try Kernel.loft(
            [single(square(5, prefix: "A.line")), single(square(5, prefix: "B.line"), on: plane(z: 10))], ruled: false,
            feature: "L"
        )

        #expect(try approx(volume(solid), 1000))
        #expect(try approx(face("L.start", in: solid).centroid.z, 0))
        #expect(try approx(face("L.end", in: solid).centroid.z, 10))
        for index in 1...4 { _ = try face("L.side[A.line\(index)]", in: solid) }
        #expect(!names(solid).contains { $0.contains(".face[") })
    }

    @Test("A ruled loft from a square to a smaller one is a frustum")
    func loftFrustum() throws {
        let solid = try Kernel.loft(
            [single(square(5, prefix: "A.line")), single(square(2, prefix: "B.line"), on: plane(z: 10))], ruled: true,
            feature: "L"
        )

        #expect(try approx(volume(solid), 10.0 / 3 * (100 + 16 + 40)))
    }

    @Test("A ruled loft through three sections names every span after the first section")
    func loftThreeSections() throws {
        let solid = try Kernel.loft(
            [
                single(square(5, prefix: "A.line")), single(square(2, prefix: "B.line"), on: plane(z: 10)),
                single(circle(3, name: "C.circle1"), on: plane(z: 20)),
            ], ruled: true, feature: "L"
        )

        #expect(try Kernel.metrics(of: solid).isValid)
        // OCCT may split a curve so the sections have as many edges; each piece keeps the curve's name.
        for index in 1...4 { #expect(faceCount("L.side[A.line\(index)]", in: solid) >= 2, "A.line\(index)") }
        #expect(!names(solid).contains { $0.contains(".face[") })
    }

    @Test("A loft carries the sections' holes through")
    func loftWithHoles() throws {
        let solid = try Kernel.loft(
            [
                single(square(5, prefix: "A.line"), holes: [circle(2, name: "A.circle1")]),
                single(square(5, prefix: "B.line"), holes: [circle(2, name: "B.circle1")], on: plane(z: 10)),
            ], ruled: false, feature: "L"
        )

        #expect(try approx(volume(solid), (100 - Double.pi * 4) * 10, tolerance: 1e-4))
        #expect(try face("L.side[A.circle1]", in: solid).surface != .plane)
    }

    @Test("A loft needs two sections, one region each, with as many holes")
    func invalidLofts() {
        let a = single(square(5, prefix: "A.line"))
        #expect(throws: KernelError.self) { try Kernel.loft([a], ruled: false, feature: "L") }
        let two = Profile(
            plane: plane(z: 10),
            regions: [
                ProfileRegion(outer: square(1, prefix: "x"), holes: []),
                ProfileRegion(outer: circle(1, name: "y"), holes: []),
            ]
        )
        #expect(throws: KernelError.self) { try Kernel.loft([a, two], ruled: false, feature: "L") }
        let holed = single(square(5, prefix: "B.line"), holes: [circle(2, name: "B.c")], on: plane(z: 10))
        #expect(throws: KernelError.self) { try Kernel.loft([a, holed], ruled: false, feature: "L") }
    }
}
