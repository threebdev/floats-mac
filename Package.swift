// swift-tools-version:5.9
// Only for the tests (./test.sh). The app itself is built by build.sh.
import PackageDescription

let package = Package(
    name: "Floats",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Floats", path: "Sources"),
        .testTarget(name: "FloatsTests", dependencies: ["Floats"], path: "Tests"),
    ]
)
