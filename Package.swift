// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Instead",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Instead", targets: ["InsteadApp"])
    ],
    targets: [
        .executableTarget(
            name: "InsteadApp",
            path: "Sources/InsteadApp"
        ),
        .testTarget(
            name: "InsteadAppTests",
            dependencies: ["InsteadApp"],
            path: "Tests/InsteadAppTests"
        )
    ]
)
