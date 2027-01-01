// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DayDot",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DayDotCore"),
        .executableTarget(name: "DayDot", dependencies: ["DayDotCore"]),
        .testTarget(name: "DayDotCoreTests", dependencies: ["DayDotCore"]),
    ]
)
