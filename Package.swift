// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OptimizeGallery",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "OptimizeGallery", targets: ["OptimizeGallery"])
    ],
    targets: [
        .target(
            name: "OptimizeGalleryCore",
            path: "Sources/OptimizeGalleryCore"
        ),
        .executableTarget(
            name: "OptimizeGallery",
            dependencies: ["OptimizeGalleryCore"],
            path: "Sources/OptimizeGallery"
        ),
        .executableTarget(
            name: "OptimizeGalleryTestRunner",
            dependencies: ["OptimizeGalleryCore"],
            path: "Tests/OptimizeGalleryTests"
        )
    ]
)
