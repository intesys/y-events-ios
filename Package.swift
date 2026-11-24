// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "yEvents",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "yEvents", targets: ["yEvents"])
    ],
    targets: [
        .target(
            name: "yEvents",
            resources: [.copy("PrivacyInfo.xcprivacy")],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),
        .testTarget(
            name: "yEventsTests",
            dependencies: ["yEvents"]
        )
    ]
)
