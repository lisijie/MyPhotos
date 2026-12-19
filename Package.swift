// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MyPhotos",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MyPhotos", targets: ["MyPhotos"]),
        .library(name: "MyPhotosCore", targets: ["MyPhotosCore"]),
    ],
    targets: [
        .target(
            name: "MyPhotosCore",
            path: "Sources/MyPhotosCore",
            resources: [.copy("Resources/DemoPhotos")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "MyPhotos",
            dependencies: ["MyPhotosCore"],
            path: "Sources/MyPhotos",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MyPhotosCoreTests",
            dependencies: ["MyPhotosCore"],
            path: "Tests/MyPhotosCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MyPhotosAppTests",
            dependencies: ["MyPhotos"],
            path: "Tests/MyPhotosAppTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
