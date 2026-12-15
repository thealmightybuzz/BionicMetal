// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BionicMetal",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "BionicMetal",
            // The dispatcher's Python core is copied into the app bundle by
            // scripts/make_app.sh (SwiftPM cannot reference resources outside
            // the target directory), so the shipped app is self-contained.
            path: "Sources/BionicMetal",
            swiftSettings: [
                // Optimized release, but keep bounds/overflow checks on so a
                // latent index or overflow bug fails loudly rather than corrupting
                // memory. The Metal renderer is the hot path and remains O(1)
                // per frame; `-O` is sufficient.
                .unsafeFlags(["-O"], .when(configuration: .release)),
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-dead_strip"], .when(configuration: .release)),
            ]
        )
    ]
)
