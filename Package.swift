// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DriveBridge",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DriveBridge", targets: ["DriveBridge"])
    ],
    targets: [
        .executableTarget(
            name: "DriveBridge",
            path: "Sources/DriveBridge"
        )
    ]
)
