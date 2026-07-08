# Contributing

Issues and pull requests are welcome. A few ground rules keep the core trustworthy:

- **The wire format is frozen.** `WIRE_VERSION 1` layouts in PROTOCOL.md must not change. A protocol change is a version bump and a cross-platform conversation first — open an issue before writing code.
- **Stay byte-compatible with Android.** The fixtures in the tests are computed from the Android implementation. If your change breaks one, the change is wrong (or it is a protocol change; see above).
- **No new dependencies.** The package depends on AgePonyCore and Apple system frameworks, nothing else.
- **Tests must pass.** `swift test` runs on macOS from the terminal. New behavior needs new tests.
- **No cipher code here.** Crypto improvements belong in AgePonyCore.

By contributing you agree that your contributions are licensed under Apache-2.0, the same license as the project (inbound = outbound).

Bug reports from real-world transfers, protocol review, and security analysis are especially appreciated. Contact: NorseHorse@norsehor.se
