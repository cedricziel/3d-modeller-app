import Foundation
import Testing

@testable import CADKernel

@Suite("Patterns and mirrors")
struct PatternTests {
    private let cube = { try! Kernel.box(width: 10, depth: 10, height: 10, feature: "B") }()

    @Test("A linear pattern joins a copy at each placement and names the copies' faces")
    func linearPattern() throws {
        let row = try Kernel.pattern(
            cube, copies: [Placement(translation: SIMD3(20, 0, 0)), Placement(translation: SIMD3(40, 0, 0))],
            feature: "P")
        let metrics = try Kernel.metrics(of: row)

        #expect(approx(metrics.volume, 3000))
        #expect(metrics.solidCount == 3)
        #expect(approx(metrics.boundsMax, SIMD3(50, 10, 10)))
        #expect(approx(try face("P.copy3[B.top]", in: row).centroid, SIMD3(45, 5, 10)))
        #expect(approx(try face("B.top", in: row).centroid, SIMD3(5, 5, 10)))
    }

    @Test("A circular pattern turns the copies about the axis")
    func circularPattern() throws {
        let block = try Kernel.box(
            width: 10, depth: 10, height: 10, placement: Placement(translation: SIMD3(20, -5, 0)), feature: "B")
        let ring = try Kernel.pattern(
            block,
            copies: (1..<4).map { Placement(axis: SIMD3(0, 0, 1), angle: Double($0) * .pi / 2) },
            feature: "P")
        let metrics = try Kernel.metrics(of: ring)

        #expect(approx(metrics.volume, 4000))
        #expect(approx(metrics.boundsMin, SIMD3(-30, -30, 0)))
        #expect(approx(try face("P.copy2[B.right]", in: ring).centroid, SIMD3(0, 30, 5)))
    }

    @Test("A mirror joins the solid's image across the plane and names the image's faces")
    func mirror() throws {
        let box = try Kernel.box(width: 10, depth: 20, height: 30, feature: "B")
        let both = try Kernel.mirror(box, planeOrigin: .zero, normal: SIMD3(1, 0, 0), feature: "M")
        let metrics = try Kernel.metrics(of: both)

        #expect(approx(metrics.volume, 12000))
        #expect(metrics.solidCount == 1)
        #expect(approx(metrics.boundsMin, SIMD3(-10, 0, 0)))
        #expect(approx(try face("M.image[B.right]", in: both).centroid, SIMD3(-10, 10, 15)))
        #expect(approx(try face("M.image[B.right]", in: both).normal ?? .zero, SIMD3(-1, 0, 0)))
    }

    @Test("A mirror plane needs a direction")
    func zeroNormal() {
        #expect(throws: KernelError.self) {
            try Kernel.mirror(cube, planeOrigin: .zero, normal: .zero, feature: "M")
        }
    }
}
