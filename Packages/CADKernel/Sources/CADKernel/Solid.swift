import OCCTSwift
import simd

public struct Solid: @unchecked Sendable {
    let shape: Shape
    /// The names of each face, in the order of `shape.subShapes(ofType: .face)`; the first name is the primary one.
    public let faceNames: [[String]]
    /// Colours (red, green, blue in 0…1) by face name. A face has the colour of its first name that has one, so
    /// colours follow a face through every operation that carries its names.
    let palette: [String: SIMD3<Double>]

    init(shape: Shape, faceNames: [[String]], palette: [String: SIMD3<Double>] = [:]) {
        self.shape = shape
        self.faceNames = faceNames
        if palette.isEmpty {
            self.palette = palette
        } else {
            let used = Set(faceNames.joined())
            self.palette = palette.filter { used.contains($0.key) }
        }
    }

    init(shape: Shape, feature: String, palette: [String: SIMD3<Double>] = [:]) {
        self.init(
            shape: shape, faceNames: Naming.fallback(shape.subShapes(ofType: .face).count, feature: feature),
            palette: palette)
    }

    /// The colour of each face in the order of `faceNames`, or nil where the face has none.
    public var faceColors: [SIMD3<Double>?] {
        guard !palette.isEmpty else { return [SIMD3<Double>?](repeating: nil, count: faceNames.count) }
        return faceNames.map { names in names.lazy.compactMap { palette[$0] }.first }
    }
}

public struct SolidMetrics: Sendable, Equatable {
    public let volume: Double?
    public let boundsMin: SIMD3<Double>
    public let boundsMax: SIMD3<Double>
    public let faceCount: Int
    public let edgeCount: Int
    public let solidCount: Int
    public let isValid: Bool
    public let isClosed: Bool
}

public enum KernelError: Error, Equatable, CustomStringConvertible {
    case invalidDimensions(String)
    case operationFailed(String)
    case noEdgesMatched
    case noFacesMatched
    case emptyResult

    public var description: String {
        switch self {
        case .invalidDimensions(let detail): "Invalid dimensions: \(detail)"
        case .operationFailed(let operation): "The geometry kernel could not \(operation)"
        case .noEdgesMatched: "No edges matched the selection"
        case .noFacesMatched: "No faces matched the selection"
        case .emptyResult: "The operation left no solid"
        }
    }
}
