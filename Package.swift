// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Quackline",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Quackline"),
        .testTarget(name: "QuacklineTests", dependencies: ["Quackline"], resources: [.copy("fake-gh.sh")]),
    ]
)
