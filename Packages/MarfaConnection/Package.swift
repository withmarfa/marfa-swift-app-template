// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MarfaConnection",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "MarfaConnection", targets: ["MarfaConnection"])
    ],
    dependencies: [
        .package(url: "https://github.com/withmarfa/marfa-swift", exact: "0.0.125")
    ],
    targets: [
        .target(
            name: "MarfaConnection",
            dependencies: [.product(name: "Marfa", package: "marfa-swift")],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(
            name: "MarfaConnectionTests",
            dependencies: [
                "MarfaConnection",
                .product(name: "Marfa", package: "marfa-swift"),
                .product(name: "MarfaTesting", package: "marfa-swift"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
    ]
)
