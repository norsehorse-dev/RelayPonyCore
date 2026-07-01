# RelayPonyCore

The platform-independent core of [RelayPony](https://relaypony.app), an encrypted peer-to-peer file
transfer app. This package is what actually defines how two devices talk: the wire format, the pairing
handshake, the trust model, device identity, and the send/receive session. It has no UI, no
networking, and no platform APIs, so the protocol can be read, audited, and reused on its own.

RelayPony sends files straight between devices on the local network or directly phone-to-phone,
end-to-end encrypted, with no servers and no account. Publishing the core is how those claims stay
checkable rather than taken on faith.

## What's in here

- **Wire protocol and framing** — `WireProtocol`, `FrameChunk`, `Manifest`, and the `ByteReader` /
  `ByteWriter` stream abstractions (`ByteIO`, `StreamIO`). This is the on-the-wire format both the iOS
  and Android apps implement, so they interoperate.
- **Pairing** — `QrPayload` (what a pairing QR encodes) and `Sas` (the short authentication string two
  devices compare to confirm they paired with each other and not a machine in the middle).
- **Trust** — `Trust`, `PinnedDevice`, and a `TrustStore` protocol with a file-backed reference
  implementation, so a device only accepts transfers from peers it has pinned.
- **Identity** — `DeviceIdentity` and an `IdentityStore` protocol. Key material is handled through the
  age crypto core; how it is stored is left to the platform (iOS uses the Keychain in the app layer).
- **Session** — `Session.send` and `Session.receive`, the state machine that runs a transfer over any
  `ByteReader` / `ByteWriter` pair, independent of how the bytes are moved.

## What's not in here

Transports (Bonjour discovery, `NWConnection`, peer-to-peer Wi-Fi), the Keychain-backed identity
store, and everything above them live in the app. On iOS those sit in `RelayPonyKit`, which depends on
this package.

## Crypto

The actual encryption is [AgePony](https://agepony.com)'s `AgePonyCore`, an implementation of the age
protocol, consumed as a dependency. RelayPonyCore adds the transfer protocol around it; it does not
roll its own cryptography.

## Building and testing

```
swift build
swift test
```

The package expects AgePony checked out alongside it (`../AgePony`), the same layout the app uses.

## License

Apache License 2.0. See `LICENSE`.
