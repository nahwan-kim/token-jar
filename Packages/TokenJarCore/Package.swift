// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TokenJarCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TokenJarDomain", targets: ["TokenJarDomain"]),
        .library(name: "TokenJarCore", targets: ["TokenJarCore"]),
        .library(name: "CodexProvider", targets: ["CodexProvider"]),
        .library(name: "ClaudeProvider", targets: ["ClaudeProvider"]),
        .library(name: "GrokProvider", targets: ["GrokProvider"]),
        .library(name: "CursorProvider", targets: ["CursorProvider"]),
        .library(name: "DoubaoProvider", targets: ["DoubaoProvider"]),
        .library(name: "AntigravityProvider", targets: ["AntigravityProvider"]),
        .library(name: "TokenJarProviders", targets: ["TokenJarProviders"]),
    ],
    targets: [
        .target(name: "TokenJarDomain"),
        .target(
            name: "TokenJarCore",
            dependencies: ["TokenJarDomain"],
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedLibrary("sqlite3"),
            ]
        ),
        .target(name: "CodexProvider", dependencies: ["TokenJarDomain", "TokenJarCore"]),
        .target(name: "ClaudeProvider", dependencies: ["TokenJarDomain", "TokenJarCore"]),
        .target(name: "GrokProvider", dependencies: ["TokenJarDomain", "TokenJarCore"]),
        .target(name: "CursorProvider", dependencies: ["TokenJarDomain", "TokenJarCore"]),
        .target(name: "DoubaoProvider", dependencies: ["TokenJarDomain", "TokenJarCore"]),
        .target(name: "AntigravityProvider", dependencies: ["TokenJarDomain", "TokenJarCore"]),
        .target(
            name: "TokenJarProviders",
            dependencies: [
                "TokenJarDomain",
                "TokenJarCore",
                "CodexProvider",
                "ClaudeProvider",
                "GrokProvider",
                "CursorProvider",
                "DoubaoProvider",
                "AntigravityProvider",
            ]
        ),
        .target(
            name: "TokenJarTestSupport",
            dependencies: ["TokenJarCore", "TokenJarDomain"],
            path: "Tests/Support"
        ),
        .testTarget(name: "TokenJarDomainTests", dependencies: ["TokenJarDomain"]),
        .testTarget(name: "TokenJarCoreTests", dependencies: ["TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
        .testTarget(name: "CodexProviderTests", dependencies: ["CodexProvider", "TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
        .testTarget(name: "ClaudeProviderTests", dependencies: ["ClaudeProvider", "TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
        .testTarget(name: "GrokProviderTests", dependencies: ["GrokProvider", "TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
        .testTarget(name: "CursorProviderTests", dependencies: ["CursorProvider", "TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
        .testTarget(name: "DoubaoProviderTests", dependencies: ["DoubaoProvider", "TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
        .testTarget(name: "AntigravityProviderTests", dependencies: ["AntigravityProvider", "TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
        .testTarget(name: "TokenJarProvidersTests", dependencies: ["TokenJarProviders", "TokenJarCore", "TokenJarDomain", "TokenJarTestSupport"]),
    ],
    swiftLanguageModes: [.v6]
)
