// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Carrete",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Carrete", path: "Sources/Carrete"),
        .testTarget(name: "CarreteTests", dependencies: ["Carrete"])
    ]
)
