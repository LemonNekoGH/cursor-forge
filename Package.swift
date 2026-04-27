// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CursorForge",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CursorForge", targets: ["CursorForge"])
    ],
    targets: [
        .executableTarget(
            name: "CursorForge",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AppKit")
            ]
        )
    ]
)
