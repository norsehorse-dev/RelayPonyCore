# The RelayPony wire protocol

This is the authoritative specification of the RelayPony transfer protocol, referenced from the source comments on both platforms. The Swift implementation in this repository and the Kotlin implementation in [RelayPonyAndroid](https://github.com/norsehorse-dev/RelayPonyAndroid) are byte-identical ports of the same design.

**The format is frozen at `WIRE_VERSION 1`.** Any change to the layouts below is a breaking change and must bump the version, so that old and new builds can detect a mismatch instead of misreading each other.

All multi-byte integers are big-endian. All strings are UTF-8.

## 1. Frames

Every message on the wire is a frame:

```
[1 byte type] [4 byte u32 payload length] [payload]
```

| Type | Value | Payload |
| --- | --- | --- |
| HELLO | `0x01` | Structured binary, section 2 |
| MANIFEST | `0x02` | age ciphertext of the manifest JSON, section 3 |
| FILE_BEGIN | `0x03` | Empty |
| FILE_CHUNK | `0x04` | A slice of one file's age ciphertext, section 4 |
| FILE_END | `0x05` | Empty |
| ACK | `0x06` | Reserved for a future bidirectional flow; never sent |
| DONE | `0x07` | Empty |

A frame whose payload is shorter than its declared length is a protocol error. A reader at clean end-of-stream (no type byte available) reports EOF rather than an error.

## 2. Session

A session is one transfer in one direction, sender to receiver, over any reliable byte stream (in practice a TCP connection established via discovery, section 6):

```
HELLO, MANIFEST, ( FILE_BEGIN, FILE_CHUNK*, FILE_END ) per file, DONE
```

Frames arriving out of this order are a protocol error and abort the session.

### HELLO

HELLO is the only structured frame. Its payload is an explicit binary layout, not JSON:

```
[1 byte wireVersion]
[1 byte schemeId]
[2 byte u16 nameLen]   [nameLen bytes deviceName, UTF-8]
[2 byte u16 handleLen] [handleLen bytes recipientHandle, UTF-8]
```

- `wireVersion` — currently `1`.
- `schemeId` — the encryption scheme for this session. `0x01` = age. The transport is cipher-agnostic by construction; a receiver that does not support the advertised scheme rejects the session before reading further.
- `deviceName` — the sender's display name. Informational only; it carries no trust (section 5).
- `recipientHandle` — the sender's own age recipient handle (`age1...`), so the receiver knows who sent the transfer.

## 3. Manifest

The MANIFEST payload is age ciphertext, encrypted to the receiver's recipient handle. The plaintext is UTF-8 JSON:

```json
{ "files": [ { "name": "photo.jpg", "size": 1048576, "mime": "image/jpeg" }, ... ] }
```

Field names and shapes are fixed (they must match the Android `kotlinx.serialization` types field for field). `size` is the plaintext byte count and is signed 64-bit. Because the manifest is encrypted, filenames never appear in plaintext to a network observer; the observer sees only frame types and sizes.

Receivers must treat `name` as untrusted input and reduce it to a single safe path segment before writing to disk (see `FileNames.swift`); a hostile manifest may carry names like `../../secret`.

## 4. File bodies

Each file body is the age ciphertext of that file, produced with the streaming age API (byte-identical to whole-buffer encryption, so either end may buffer or stream as it pleases). The ciphertext is carried as consecutive FILE_CHUNK frames between one FILE_BEGIN / FILE_END pair:

- A sender may split the ciphertext into FILE_CHUNK frames of any sizes. The reference implementations emit chunks of at most 64 KiB.
- A receiver concatenates FILE_CHUNK payloads in order until FILE_END, then decrypts the result.
- An empty FILE_CHUNK is legal and carries no bytes.

Files appear in the same order as the manifest's `files` array, one FILE_BEGIN / FILE_END pair per entry.

## 5. Pairing and trust

Trust is on first use and is keyed on the **recipient handle** — the public key — never on the display name. A network party can spoof a name freely; it cannot produce a handle whose private key it does not hold. A discovered peer is one-tap sendable only if the exact handle it advertises is already pinned.

### QR payload

Pairing carries identity out of band so a peer can be pinned without trusting the network. The QR code contains one line:

```
RP<version>|<schemeId as 2 lowercase hex digits>|<recipientHandle>|<encoded deviceName>
```

Example: `RP1|01|age1realhandle|Alices+Phone`

- `version` — decimal, currently `1`, at most two digits.
- `deviceName` is encoded as `application/x-www-form-urlencoded` exactly as Java's `URLEncoder.encode(name, "UTF-8")` produces it: space becomes `+`; the set `A-Za-z0-9.-*_` stays literal; every other byte of the UTF-8 encoding becomes `%XX` with uppercase hex. Decoding reverses both `+` and `%XX`.
- The QR carries no host or port. Peers are still found via discovery; the QR's only job is key pinning.

### Short authentication string

The no-camera fallback. Both devices compute the same code from the pair of handles and the users compare it aloud:

```
code = SHA-256( sorted[0] UTF-8 || 0x00 || sorted[1] UTF-8 )
```

Sort the two handles lexicographically first (so the code is symmetric), hash, take the first 4 bytes as a big-endian u32, reduce modulo 10^digits, and zero-pad to `digits` (default 6).

## 6. Discovery

On a shared network, peers find each other with mDNS / DNS-SD:

- Service type: `_relaypony._tcp`
- The receiver advertises on an ephemeral port with two TXT records: `name` (display name) and `rcpt` (its recipient handle).
- The sender browses, reads both TXT records, and classifies the peer by whether `rcpt` is already pinned.

The iOS implementation additionally enables Apple peer-to-peer Wi-Fi on the same service, which is purely additive: two iPhones can connect with no shared router while infrastructure Wi-Fi (including Android peers on the same service type) keeps working. The Android implementation offers Wi-Fi Direct as its no-shared-network path.

TXT records are advisory. The `rcpt` value gates the one-tap-send decision against the pinned trust store, and the transfer itself is protected end to end by the age encryption to that handle — a spoofed TXT record yields ciphertext the spoofer cannot read.

## 7. Versioning rules

- `WIRE_VERSION` covers everything in sections 1 through 4.
- The QR payload carries its own version prefix (`RP1`).
- New frame types, new HELLO fields, or any layout change require a version bump. Unknown scheme IDs are rejected at HELLO. ACK (`0x06`) is reserved and must not be sent at version 1.
