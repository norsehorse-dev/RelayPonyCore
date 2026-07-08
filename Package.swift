// swift-tools-version:6.0
// RelayPonyCore — the open, platform-independent core of RelayPony for iPhone.
//
// Everything that matters for trust lives in this package: the frozen wire protocol,
// the session orchestration that ties the age crypto to the wire framing, QR pairing
// with trust-on-first-use, the Keychain-backed device identity, and the Bonjour /
// Network.framework transports. The app's SwiftUI shell is closed-source; this core
// is open so the cryptography and the protocol can be read rather than taken on trust.
//
// The Swift module is named RelayPonyKit (its name inside the shipping app); the
// repository carries the family Core name alongside PGPonyCore and AgePonyCore.
//
// The age implementation comes from AgePonyCore, the open-source core of the AgePony
// iOS app (the sibling that RelayPony shares its crypto with, mirroring how the
// Android app consumes agepony-core from AgePonyAndroid). It is pulled straight from
// its public repository below. For a reproducible build, replace `branch: "main"`
// with an exact revision or tag.

import PackageDescription

let package = Package(
    name: "RelayPonyCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14)  // so `swift test` runs from the terminal
    ],
    products: [
        .library(
            name: "RelayPonyKit",
            targets: ["RelayPonyKit"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/norsehorse-dev/AgePonyiOS", branch: "main")
    ],
    targets: [
        .target(
            name: "RelayPonyKit",
            dependencies: [
                .product(name: "AgePonyCore", package: "AgePonyiOS")
            ],
            path: "Sources/RelayPonyKit"
        ),
        .testTarget(
            name: "RelayPonyKitTests",
            dependencies: [
                "RelayPonyKit",
                .product(name: "AgePonyCore", package: "AgePonyiOS")
            ],
            path: "Tests/RelayPonyKitTests"
        ),
    ]
)
