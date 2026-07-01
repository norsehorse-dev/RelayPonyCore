// swift-tools-version:6.0
// RelayPonyCore — the open-source, platform-independent core of RelayPony.
// Wire protocol and framing, the pairing handshake (QR payload + short authentication string),
// the trust model, device identity, and the send/receive session state machine. It sits on top of
// the age crypto core from AgePony and carries no UI, no networking, and no platform APIs, so the
// same protocol can be audited and mirrored across platforms (the Android app is open source too).
//
// AgePony is referenced by relative path, mirroring how the Android app consumes agepony-core through
// a Gradle composite build. With the standard layout this package lives at ~/Apps/RelayPonyCore and
// AgePony at ~/Apps/AgePony, so the path is ../AgePony. The product is referenced with package
// "AgePony" (the directory name, which is the package identity for a path dependency) since that
// differs from the manifest name AgePonyCore.

import PackageDescription

let package = Package(
    name: "RelayPonyCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "RelayPonyCore",
            targets: ["RelayPonyCore"]
        ),
    ],
    dependencies: [
        .package(path: "../AgePony")
    ],
    targets: [
        .target(
            name: "RelayPonyCore",
            dependencies: [
                .product(name: "AgePonyCore", package: "AgePony")
            ],
            path: "Sources/RelayPonyCore"
        ),
        .testTarget(
            name: "RelayPonyCoreTests",
            dependencies: [
                "RelayPonyCore",
                .product(name: "AgePonyCore", package: "AgePony")
            ],
            path: "Tests/RelayPonyCoreTests"
        ),
    ]
)
