# RelayPonyCore

The open core of [RelayPony](https://relaypony.app) for iPhone — encrypted device-to-device file transfer with no servers, no account, and no cloud.

This package exists for one reason: so you can read and verify the parts that matter. The iOS app's SwiftUI shell is closed-source, but everything trust rests on — the wire protocol, the session that ties the crypto to the framing, pairing and the trust store, device identity, discovery, and the network transport — is open here. No marketing, no app chrome, just the core.

Website: <https://relaypony.app> · App Store: <https://apps.apple.com/us/app/relaypony-file-transfer/id6785085525>

## Two platforms, one protocol

RelayPony speaks a single frozen, versioned, cipher-agnostic wire protocol, byte-identical across platforms, so an iPhone and an Android phone can trade files over shared Wi-Fi.

- **Android** — the entire app is open source at [RelayPonyAndroid](https://github.com/norsehorse-dev/RelayPonyAndroid) (Kotlin, Jetpack Compose).
- **iOS** — this repository is the Swift core; the app consumes it as the local package `RelayPonyKit`, which is also the module name you `import`.

The authoritative wire specification lives in [PROTOCOL.md](PROTOCOL.md). The format is frozen at `WIRE_VERSION 1`; any change is breaking and must bump the version.

## What's inside

| Area | Files | What it does |
| --- | --- | --- |
| Wire protocol | `WireProtocol.swift`, `FrameChunk.swift`, `ByteIO.swift`, `StreamIO.swift` | Length-prefixed, scheme-tagged frames; FILE_CHUNK bridging between byte streams and frames; the I/O abstraction that lets the same code run over an in-memory loopback, a file, or a live connection. |
| Session | `Session.swift`, `Manifest.swift` | One transfer, sender to receiver: HELLO, age-encrypted MANIFEST, per-file bodies streamed through the age crypto with bounded memory, DONE. Filenames never appear in plaintext on the wire. |
| Identity | `Identity.swift`, `KeychainIdentityStore.swift` | This device's age identity, generated once and persisted in the system Keychain (device-only, encrypted at rest). |
| Pairing & trust | `Trust.swift`, `QrPayload.swift`, `Sas.swift` | Trust-on-first-use pinning keyed on the recipient handle (the public key), never the display name; the cross-platform QR payload; the short authentication string fallback. |
| Discovery & transport | `BonjourTransport.swift`, `NWConnectionTransport.swift`, `TransferRunner.swift` | mDNS / DNS-SD over `_relaypony._tcp` (with Apple peer-to-peer Wi-Fi enabled additively), the Network.framework byte transport, and the end-to-end send/receive runner with retry and cleanup. |
| Hygiene | `FileNames.swift` | Sanitises received filenames to a single safe path segment so a hostile manifest cannot escape the destination directory. |

## The crypto boundary

There is no cipher code in this repository, by design. Encryption is the [age](https://age-encryption.org) protocol (X25519 + ChaCha20-Poly1305), provided by [AgePonyCore](https://github.com/norsehorse-dev/AgePonyiOS) — the open-source core of RelayPony's sibling app AgePony, pinned to reference test vectors. The session layer is cipher-agnostic: HELLO carries a scheme byte (`0x01` = age), and a receiver rejects any scheme it does not support. This mirrors the Android app, which consumes the same-idea Kotlin core from [AgePonyAndroid](https://github.com/norsehorse-dev/AgePonyAndroid).

## Security model, briefly

- **End to end.** The manifest and every file body are age-encrypted to the receiver's recipient handle. A network observer sees frame types and sizes, not names or contents.
- **Trust is the handle.** Pairing pins the recipient handle scanned from the QR code. A network party can spoof a display name freely; it cannot produce a handle whose private key it does not hold.
- **Identity stays home.** The device's age secret lives in the Keychain, scoped to this device only, and is never transmitted.
- **Honest failure.** Truncated frames, out-of-order frames, unknown schemes, and hostile filenames are all rejected explicitly — see the tests.

The threat model in full: <https://relaypony.app/security.php>. Vulnerability reports: see [SECURITY.md](SECURITY.md).

## Building and testing

The package builds for iOS 18+ and, for convenience, macOS 14+ so the test suite runs from a terminal:

```
swift test
```

Tests cover the wire codec against Android-computed fixtures, session round-trips over an in-memory loopback, QR encode/decode byte-compatibility, SAS fixtures, trust-store semantics (including the spoofed-name case), and filename sanitisation.

## Relationship to the shipping app

The RelayPony app on the App Store consumes these exact sources as a local Swift package, the same composite layout the Android app uses for its modules. This repository is the published form: same code, with the dependency on AgePonyCore resolved from its public repository instead of a sibling checkout.

## License

Apache License 2.0 — see [LICENSE](LICENSE). Copyright 2026 NorseHorse.
