// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TokenScope",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TokenScope", targets: ["TokenScope"]),
        .library(name: "UsageDomain", targets: ["UsageDomain"]),
        .library(name: "UsageApplication", targets: ["UsageApplication"]),
        .library(name: "UsageInfrastructure", targets: ["UsageInfrastructure"])
    ],
    targets: [
        .target(name: "UsageDomain"),
        .target(
            name: "UsageApplication",
            dependencies: ["UsageDomain"]
        ),
        .target(
            name: "UsageInfrastructure",
            dependencies: ["UsageApplication", "UsageDomain"]
        ),
        .executableTarget(
            name: "TokenScope",
            dependencies: ["UsageApplication", "UsageDomain", "UsageInfrastructure"]
        ),
        .executableTarget(
            name: "UsageTests",
            dependencies: ["UsageApplication", "UsageDomain", "UsageInfrastructure"],
            path: "Tests/UsageTests"
        )
    ]
)
