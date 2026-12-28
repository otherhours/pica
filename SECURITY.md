# Security Policy

## Supported Versions

Only the latest release on `main` receives security fixes and updates.

| Version | Supported |
| ------- | --------- |
| Latest (`main`) | Yes |
| Older releases | No |

## Reporting a Vulnerability

Please **do not** open a public issue for security vulnerabilities.

Instead, report vulnerabilities privately through GitHub's Private Vulnerability Reporting:
https://github.com/otherhours/pica/security/advisories/new

Include as much detail as possible (steps to reproduce, macOS version, Pica version, and impact). We aim to acknowledge reports within 3 business days and coordinate a fix before public disclosure.

## Privacy & Local Processing

Pica processes all CSV files, rules, and SQLite storage strictly locally on your Mac. The app is built with zero third-party dependencies, enables App Sandbox, and intentionally omits `com.apple.security.network.client` so macOS enforces offline-only execution.

### Updates & Zero Phone-Home Policy

- **Zero outbound network requests:** Pica makes no network calls of any kind — no telemetry, analytics, crash reports, or in-app GitHub update checks.
- **External updates only:** Updates stay outside the app via the [`otherhours/tap`](https://github.com/otherhours/homebrew-tap) Homebrew Cask or [GitHub Releases](https://github.com/otherhours/pica/releases), keeping App Sandbox strictly offline without `com.apple.security.network.client`.
- **Signed & checksummed releases:** Release assets are ad-hoc signed and published with SHA-256 checksums (`pica-<version>.dmg.sha256`).

### Encryption at Rest

- **Field-level authenticated encryption:** All sensitive ledger columns (transactions, amounts, dates, raw bank descriptions, merchant names, notes, account names/institutions, bank profiles, rules, Amazon order IDs/titles/amounts/dates, import filenames, and balance snapshots) are encrypted with `AES-256-GCM` via Apple `CryptoKit` before writing to SQLite.
- **Blind indexes:** SQL uniqueness and lookup columns (`transactions.dedupe_hash`, `amazon_items.id`, `amazon_items.order_id_hash`, `account_snapshots.snapshot_key`) use domain-separated keyed `HMAC-SHA256` tokens so deduplication and upserts work without storing plaintext values or unsalted hashes on disk.
- **Local-only key management:** A random 256-bit master key is stored in the macOS Keychain with `kSecAttrSynchronizable = false` and `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` so the key never leaves your Mac. Subkeys for encryption and blind indexing are derived via `HKDF-SHA256`.
- **File hygiene & legacy migration:** Pica sets POSIX permissions `0700` on its data directory and `0600` on the SQLite database/WAL/SHM files, enables `PRAGMA secure_delete = ON`, and automatically migrates existing plaintext databases on open followed by `VACUUM` and WAL truncation. Internal foreign keys remain random UUIDs.
- **Defense in depth:** FileVault full-disk encryption is still recommended on your Mac to protect the filesystem and any user-initiated CSV/JSON exports.
