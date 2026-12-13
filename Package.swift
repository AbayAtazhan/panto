// swift-tools-version:6.0
import PackageDescription
import Foundation

// Local builds stay dependency-free. Distribution can opt into signed Sparkle feeds.
let signedUpdates = ProcessInfo.processInfo.environment["PANTO_UPDATES"] == "1"

let package = Package(
    name: "Panto",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Panto", targets: ["Panto"])
    ],
    dependencies: signedUpdates ? [
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.10.1")
    ] : [],
    targets: [
        .executableTarget(
            name: "Panto",
            dependencies: signedUpdates ? [.product(name: "Sparkle", package: "Sparkle")] : [],
            path: "Sources/Panto",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: signedUpdates ? [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ] : []
        ),
        .testTarget(
            name: "PantoTests",
            dependencies: ["Panto"],
            path: "Tests/PantoTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
