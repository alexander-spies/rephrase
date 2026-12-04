// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Rephrase",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "RephraseCore"),
        .executableTarget(
            name: "Rephrase",
            dependencies: ["RephraseCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "RephraseCoreTests", dependencies: ["RephraseCore"]),
    ]
)
