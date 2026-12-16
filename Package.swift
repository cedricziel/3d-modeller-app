// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "3DModellerApp",
    platforms: [
        .macOS("27.0"),
        .iOS("27.0"),
        .visionOS("27.0"),
    ],
    products: [
        .executable(
            name: "3DModellerApp",
            targets: ["3DModellerApp"]
        )
    ],
    dependencies: [
        .package(path: "Packages/SwiftUIAssistant"),
        .package(path: "Packages/CADModel"),
        .package(path: "Packages/CADAssistantTools"),
    ],
    targets: [
        .executableTarget(
            name: "3DModellerApp",
            dependencies: [
                "SwiftUIAssistant",
                .product(name: "CADModel", package: "CADModel"),
                .product(name: "CADModelKernel", package: "CADModel"),
                .product(name: "CADModelSolvers", package: "CADModel"),
                .product(name: "CADAssistantTools", package: "CADAssistantTools"),
            ],
            path: "3DModellerApp"
        )
    ]
)
