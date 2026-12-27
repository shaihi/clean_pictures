// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CleanPictures",
    platforms: [.macOS("15.0")],
    targets: [
        // Grouping, scoring and best-shot ranking, copied from shaihi/anotherPhotoCleanerApp.
        .target(name: "PhotoCullCore"),
        // Everything specific to this tool that does not need a window.
        .target(name: "CleanKit", dependencies: ["PhotoCullCore"], resources: [.copy("Web")]),
        .executableTarget(name: "CleanPictures", dependencies: ["CleanKit"]),
        .testTarget(name: "PhotoCullCoreTests", dependencies: ["PhotoCullCore"]),
        .testTarget(name: "CleanKitTests", dependencies: ["CleanKit"]),
    ]
)
