// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SynoPhotos",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SynoPhotos", targets: ["SynoPhotos"]),
        .library(name: "SynoPhotosCore", targets: ["SynoPhotosCore"]),
    ],
    targets: [
        .target(
            name: "SynoPhotosCore",
            path: "Sources/SynoPhotosCore",
            resources: [.copy("Resources/DemoPhotos")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SynoPhotos",
            dependencies: ["SynoPhotosCore"],
            path: "Sources/SynoPhotos",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SynoPhotosCoreTests",
            dependencies: ["SynoPhotosCore"],
            path: "Tests/SynoPhotosCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
