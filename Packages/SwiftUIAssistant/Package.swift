// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftUIAssistant",
    platforms: [
        .macOS("27.0"),
        .iOS("27.0"),
        .visionOS("27.0")
    ],
    products: [
        .library(name: "SwiftUIAssistant", targets: ["SwiftUIAssistant"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "SwiftUIAssistant",
            dependencies: [],
            path: "Sources/SwiftUIAssistant"
        ),
        .testTarget(
            name: "SwiftUIAssistantTests",
            dependencies: ["SwiftUIAssistant"],
            path: "Tests/SwiftUIAssistantTests"
        ),
    ]
)
