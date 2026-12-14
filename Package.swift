// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BionicMetal",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "BionicMetal",
            path: "Sources/BionicMetal",
            swiftSettings: [
                // Maximum release speed for a local app: no bounds/overflow
                // checks in optimized builds (validated by --selftest).
                .unsafeFlags(["-Ounchecked"], .when(configuration: .release)),
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-dead_strip"], .when(configuration: .release)),
            ]
        )
    ]
)
