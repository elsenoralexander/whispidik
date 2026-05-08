// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Whispidik",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "WhispidikCore",
            targets: ["WhispidikCore"]
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/argmaxinc/WhisperKit",
            from: "0.9.0"
        )
    ],
    targets: [
        .target(
            name: "WhispidikCore",
            dependencies: [
                .product(name: "WhisperKit", package: "WhisperKit")
            ],
            path: "src",
            exclude: [
                "app",
                "keyboard-extension",
                "core/vocabulary/PersistedVocabularyEntry.swift",
                "core/vocabulary/VocabularyStore.swift",
                "core/vocabulary/VocabularyLearner.swift"
            ],
            swiftSettings: [
                .enableUpcomingFeature("BareSlashRegexLiterals"),
                .enableUpcomingFeature("ConciseMagicFile"),
                .enableUpcomingFeature("DisableOutwardActorInference")
            ]
        ),
        .testTarget(
            name: "WhispidikCoreTests",
            dependencies: ["WhispidikCore"],
            path: "tests"
        )
    ]
)
