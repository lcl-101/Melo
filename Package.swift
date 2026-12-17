// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Melo",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "MeloCore", targets: ["MeloCore"]),
        .executable(name: "Melo", targets: ["Melo"])
    ],
    targets: [
        .target(
            name: "MeloCore",
            path: "Sources/MeloCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "Melo",
            dependencies: ["MeloCore"],
            path: "Sources/Melo",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Translation")
            ]
        ),
        .testTarget(
            name: "MeloTests",
            dependencies: ["MeloCore"],
            path: "Tests/MeloTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
