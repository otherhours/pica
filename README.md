<p align="center">
  <img src="Resources/app-icon-256.png" width="128" height="128" alt="Pica macOS app icon — Eurasian magpie holding a terracotta coin" />
</p>

<h1 align="center">Pica</h1>

<p align="center">
  A local-only macOS 26+ (Apple Silicon) personal finance CSV visualizer built with SwiftUI, Swift Charts, and SQLite — <strong>zero third-party dependencies</strong>, <strong>zero bank logins</strong>, and <strong>kernel-enforced offline execution</strong>.
</p>

Named after *Pica pica* (the Eurasian magpie — collector of shiny things) and the classic typographic unit of measure. Drop bank CSV exports or Amazon history CSVs into the window, link internal transfers in seconds, and explore cash flow, spending by merchant, recurring bills, and purchase history strictly on your Mac.

## Download & Install

Requires **macOS 26+** on Apple Silicon.

### Homebrew (recommended for updates)

```bash
brew tap otherhours/tap
brew install --cask otherhours/tap/pica
```

Check for and install updates as part of your regular `brew update` routine (no in-app updater or background daemon):

```bash
brew update && brew outdated --cask pica
brew upgrade --cask pica
```

Releases are **ad-hoc signed**; see the first-launch steps below if Gatekeeper blocks opening.

### Manual DMG download

Prebuilt DMGs (with SHA-256 checksums) are published on [GitHub Releases](https://github.com/otherhours/pica/releases/latest).

Verify the checksum after downloading `pica-<version>.dmg` and `pica-<version>.dmg.sha256`:

```bash
shasum -a 256 -c pica-<version>.dmg.sha256
```

Releases are **ad-hoc signed** rather than notarized by Apple, so macOS Gatekeeper blocks the first launch until you clear the quarantine attribute:

- **Terminal:** drag `Pica.app` into `/Applications`, then run:
  ```bash
  xattr -cr /Applications/Pica.app && open /Applications/Pica.app
  ```
- **System Settings:** drag `Pica.app` into `/Applications`, try opening it once, then go to **System Settings → Privacy & Security → Open Anyway**.

## Features

### Bank CSV Visualizer
- **Bring your own bank CSV** — drag-and-drop import with RFC-4180 parsing (quoted commas, escaped quotes, CRLF, BOM stripping, UTF-8/Windows-1252/Latin-1 fallback), leading-row skipping, split Debit/Credit or single signed Amount columns, and live normalized preview.
- **Saved bank format profiles** — header-fingerprinted column mappings auto-match future exports from the same bank.
- **Occurrence-indexed deduplication** — safely drop overlapping exports without double-counting (plus a SHA-256 exact-file guard), while keeping legitimate identical same-day charges (like two `$5.00` coffees) intact.
- **Merchant Rules & Transfer Matching** — clean up noisy bank text or mark transaction types with reusable rules (`contains`, `startsWith`, `regex`), plus automatic detection of equal-and-opposite internal transfers across accounts.
- **Cash flow, spending by merchant & recurring bills** — native Swift Charts, sortable ledger with inline type pickers, and immutable raw bank descriptions.
- **Try without real data** — built-in **Load Sample Data** loads six months of fictional bank transactions.

### Amazon History Explorer
- **Auto-detected CSV import** — supports legacy Amazon transaction-history exports (`Transaction`, `Amount`, `Date`, `Transaction ID`) and, on `main` (unreleased), Amazon Privacy Central `Order History.csv` exports (`Order ID`, `Order Date`, `Product Name`, `Total Amount`, `ASIN`, etc.).
- **Isolated from bank totals** — stored in separate SQLite tables so Amazon spend never double-counts against credit card or checking rows.
- **Items & grouped orders** — collapse itemized lines under orders, toggle `$0` promotional/replacement rows, inspect annual/monthly spend or order-count charts, break down spending by city or shipping address, and export filtered rows back to a local CSV.

### Everyday Controls
- **Privacy Mode (`⌘P`)** — masks every dollar figure across cards, charts, and tables for screenshots or screen-sharing.
- **Undo & portability** — undo individual import batches, export/import merchant rules as JSON, reveal the data folder in Finder, or wipe all local data.

## Trust & Privacy Design

Privacy is enforced structurally rather than by policy:

- **Zero dependencies:** [`Package.swift`](Package.swift) declares no external packages.
- **Kernel-enforced offline:** [`Resources/Pica.entitlements`](Resources/Pica.entitlements) enables App Sandbox (`com.apple.security.app-sandbox`) and intentionally omits `com.apple.security.network.client`.
- **No update pings / zero phone-home:** Pica never contacts GitHub or any remote server to check for updates; updates are handled externally through Homebrew (`otherhours/tap`) or GitHub Releases.
- **Single local SQLite database:** stored in `~/Library/Application Support/Pica/ledger.sqlite` using the system `sqlite3` library.
- **Exact integer cents:** money is stored as `Int64` cents (never floating-point), and posting/purchase dates are timezone-independent `YYYY-MM-DD` calendar dates.
- **No sensitive logging:** transaction text and amounts are never printed to logs.

Verify the offline entitlements on any built app bundle:

```bash
codesign -d --entitlements - dist/Pica.app
```

## Architecture

Pica is a Swift Package Manager project with two products declared in [`Package.swift`](Package.swift):

- **`PicaCore` (library)** — headless parsing, normalization, deduplication, rule matching, transfer/recurring detection, Amazon history analysis, and SQLite persistence (`Sources/PicaCore/`).
- **`Pica` (macOS executable)** — SwiftUI & Swift Charts desktop interface (`Sources/Pica/`).

Core tables in `ledger.sqlite`: `schema_meta`, `bank_profiles`, `accounts`, `import_batches`, `transactions`, `rules`, `amazon_import_batches`, `amazon_items`, and `account_snapshots`.

## Build & Test

Requires **macOS 26+** on Apple Silicon (Swift 6.2 toolchain).

```bash
swift test
./scripts/build.sh
./scripts/create-dmg.sh   # optional: packages dist/pica-<version>.dmg
```

## Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘I` | Import CSV |
| `⌘P` | Toggle Privacy Mode (hide/show dollar amounts) |
| `⌃⌘S` | Show/hide sidebar |
| `⌘R` | Refresh Ledger |
| `⇧⌘D` | Reveal Data Folder in Finder |
| `⌘F` | Focus search (Ledger & Amazon views) |
| `Esc` | Dismiss / clear search |
| `⌘/` | Keyboard Shortcuts sheet |

## FAQ

**Does Pica connect to my bank, use Plaid, or sync to the cloud?**
No. There are no bank logins, no cloud accounts, and no network entitlement in the app sandbox. All data enters via local CSV files you select or drop onto the window.

**Where is my data stored?**
In a single local SQLite file at `~/Library/Application Support/Pica/ledger.sqlite`. Press `⇧⌘D` inside the app to open its folder in Finder.

**How does Pica avoid double-counting?**
Bank imports use both a SHA-256 exact-file check and occurrence-indexed row deduplication, so overlapping date ranges deduplicate cleanly while identical legitimate charges on the same day are preserved. Equal-and-opposite rows across accounts are surfaced as internal transfers, and Amazon history is stored separately from bank totals.

**What is Pica *not* built for?**
Pica intentionally omits budgeting goals, bank aggregator sync, multi-device cloud sync, and cross-platform/mobile builds. It is focused on calm, fast, local inspection of exported CSVs on macOS.

## Documentation

- [`PRODUCT.md`](PRODUCT.md) — product positioning, scope, and principles
- [`DESIGN.md`](DESIGN.md) — editorial design system, colors, typography, and layout tokens
- [`SECURITY.md`](SECURITY.md) — supported versions and private vulnerability reporting
- [`CHANGELOG.md`](CHANGELOG.md) — release history
- [`AGENTS.md`](AGENTS.md) — repository map and invariants for contributors and coding agents

## License

[MIT](LICENSE) © 2026 otherhours
