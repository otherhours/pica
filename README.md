<p align="center">
  <img src="Resources/app-icon-256.png" width="128" height="128" alt="Pica app icon" />
</p>

<h1 align="center">Pica</h1>

A local-only macOS 26+ (Apple Silicon) SwiftUI personal finance CSV visualizer built with **zero third-party dependencies** and **zero network access**.

Named after *Pica pica* (the Eurasian magpie — collector of shiny things) and the classic typographic unit of measure. Drop bank CSV exports into the window, map each bank's columns once, review uncategorized rows and internal transfers in seconds, and explore your cash flow, category mix, and recurring bills strictly between you and your bank.

## Features

- **Bring your own bank CSV** — drag-and-drop import with RFC-4180 parsing (quoted commas, escaped quotes, CRLF, BOM stripping, UTF-8/Windows-1252/Latin-1 fallback), leading-row skipping, split Debit/Credit or single signed Amount columns, and live normalized preview.
- **Saved bank format profiles** — header-fingerprinted column mappings auto-match future exports from the same bank.
- **Occurrence-indexed deduplication** — safely drop overlapping 90-day exports without double-counting, while keeping legitimate identical same-day charges (like two `$5.00` coffees) intact.
- **Fast Triage & Transfer Matching** — single-card uncategorized review queue with one-click rule creation (`contains`, `startsWith`, `regex`), plus automatic detection of equal-and-opposite internal transfers across accounts.
- **Cash flow, spending mix & recurring bills** — built with native Swift Charts, sortable `Table` ledger with inline category pickers, and immutable raw bank descriptions.
- **Privacy Toggle (`⌘P`)** — mask every dollar figure across cards, charts, and tables for screenshots or screen-sharing.

## Trust & Privacy Design

- **Zero dependencies:** `Package.swift` declares no external packages.
- **Kernel-enforced offline:** `Resources/Pica.entitlements` enables App Sandbox (`com.apple.security.app-sandbox`) and intentionally omits `com.apple.security.network.client`.
- **Single local SQLite database:** stored in `Application Support/Pica/ledger.sqlite`, with built-in **Reveal Data Folder**, **Undo Import**, **Export/Import Rules (JSON)**, and **Wipe All Data**.
- **Exact integer cents:** money is stored as `Int64` cents (never floating-point), and posting dates are timezone-independent `YYYY-MM-DD` calendar dates.
- **No sensitive logging:** transaction text and amounts are never printed to logs.

## Build & Test

Requires **macOS 26+** on Apple Silicon.

```bash
swift test
./scripts/build.sh
```

Verify the offline entitlements on the built bundle:

```bash
codesign -d --entitlements - dist/Pica.app
```

## Shortcuts

- `⌘I` Import CSV
- `⌘P` Toggle Privacy Mode (hide/show dollar amounts)
- `⌘R` Refresh Ledger
- `⇧⌘D` Reveal Data Folder in Finder
