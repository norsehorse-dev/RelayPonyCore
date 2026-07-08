# Security Policy

## Supported

The tip of `main` is the supported version. The wire protocol is frozen at `WIRE_VERSION 1`; security-relevant fixes land here and ship in the next App Store build of RelayPony.

## Reporting a vulnerability

Please report vulnerabilities privately to **NorseHorse@norsehor.se**. If you prefer to encrypt, a PGP key is published at <https://relaypony.app/pgp-key.php>.

Include what you can: the affected file or protocol section, reproduction steps or a proof of concept, and your assessment of impact. You will get a human reply from the developer — RelayPony is built by one person, and reports are read personally.

Please do not open a public issue for an undisclosed vulnerability. Coordinated disclosure is appreciated; there is no bug bounty, but reporters are credited if they wish.

## Scope notes

- This package deliberately contains no cipher code. Vulnerabilities in the age implementation belong to [AgePonyiOS](https://github.com/norsehorse-dev/AgePonyiOS); vulnerabilities in how this package uses it (session logic, framing, trust, identity storage) belong here.
- Trust-on-first-use is a documented design decision: the security of a brand-new pairing rests on scanning the right device's code. See the threat model at <https://relaypony.app/security.php>.
- The closed-source app shell is out of scope for this repository, but reports about the shipping app are welcome at the same address.
