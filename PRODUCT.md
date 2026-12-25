# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

*(Note: `impeccable:product-schema 1` lists `web`, `ios`, `android`, and `adaptive`; Pica is strictly a native macOS 26+ Apple Silicon SwiftUI app, not web or mobile.)*

## Users

- **Primary:** The author (personal finance tracking on macOS) and privacy-conscious Mac users who discover Pica via open-source GitHub releases.
- **Situation & job:** Importing exported bank CSVs and retailer transaction histories (such as Amazon) into a local desktop app to understand cash flow, top merchants, recurring bills, and purchase history — without connecting bank logins or sending financial data to third-party services.

## Product Purpose

Pica turns raw, inconsistent financial CSV exports into an understandable, trustworthy personal ledger strictly on one Mac. Success means effortless local import, zero double-counting (across overlapping bank exports, internal transfers, and retailer histories), clear visibility into cash flow and recurring commitments, and fast lookup of original immutable records.

## Positioning

A local-only personal finance visualizer whose privacy claims are enforced structurally rather than by policy:
- App Sandbox enabled with `com.apple.security.network.client` intentionally omitted (`Resources/Pica.entitlements`).
- Zero third-party packages (`Package.swift`).
- Single local SQLite database (`Application Support/Pica/ledger.sqlite`).
- Exact `Int64` integer cents (never floating-point) and timezone-independent `YYYY-MM-DD` calendar dates.

## Operating Context

- **Environment:** macOS 26+ on Apple Silicon; minimum window `960×620`, default `1200×780`, also used on wide desktop displays, in both dark and light system appearances.
- **Real materials & workflows:**
  - Bank CSV exports (RFC-4180, single signed Amount or split Debit/Credit columns, leading skip rows, overlapping multi-month windows, header-fingerprinted saved bank profiles).
  - Amazon Transactions CSV exports (itemized lines vs. order-level summaries automatically collapsed, `$0` promotional rows hidden by default, shipping addresses, stored isolated from bank totals).
  - JSON export/import of merchant rules, undoable import batches, filtered CSV export from the Amazon view, and Wipe All Data.
  - Screen-sharing / screenshot workflow supported by Privacy Mode (`⌘P`), which redacts dollar amounts everywhere.
  - Core keyboard shortcuts: `⌘I` (Import CSV), `⌘P` (Privacy Mode), `⌘R` (Refresh Ledger), `⇧⌘D` (Reveal Data Folder), `⌘F` (Search), `Esc` (Dismiss/Clear).

## Capabilities and Constraints

- **In scope today:** Bank CSV import and column mapping, occurrence-indexed deduplication, internal transfer matching and review, reusable merchant rules (`contains`, `startsWith`, `regex`), monthly cash flow overview, spending by merchant, recurring bill detection, full bank ledger with inline type editing, isolated Amazon transaction history explorer (items & grouped orders, annual/monthly charts, address/city breakdown, CSV export), and local rules/accounts/import management.
- **Explicitly out of scope:** Budgeting goals, cloud sync, bank aggregator logins, and third-party dependencies.
- **Planned future direction:** Additional isolated retailer histories (e.g., Target, Costco) and more local-only exports (investments, net worth, tax/receipt summaries).
- **Hard invariants:**
  - Zero network entitlement and zero third-party dependencies.
  - Exact `Int64` integer cents and `YYYY-MM-DD` calendar dates.
  - Immutable raw bank descriptions and full Amazon item titles preserved for inspection.
  - No sensitive transaction text or amounts written to logs.
  - Retailer histories remain isolated from bank account totals to prevent double-counting.

## Brand Commitments

- **Name:** **Pica** — named after *Pica pica* (the Eurasian magpie, collector of shiny things) and the classic typographic unit of measure.
- **Mascot & wordmark:** The bundled chibi magpie + terracotta coin icon (`Resources/AppIcon.icns`, `Resources/app-icon-256.png`, `Resources/app-icon-1024.png`) owns the Dock/app identity. Inside the app sidebar, Pica uses the lowercase `SF Pro Rounded` wordmark (`pica •`, paired with a terracotta dot echoing the coin) rather than a second competing bird silhouette.
- **Voice:** Calm, direct, factual, privacy-first; avoids cloud/growth jargon.

## Evidence on Hand

- App icon assets: `Resources/AppIcon.icns`, `Resources/app-icon-256.png`, `Resources/app-icon-1024.png`.
- Sample data: `Sources/PicaCore/SampleData.swift` (6 months of fictional bank data).
- Test CSV fixtures: `Tests/PicaCoreTests/Fixtures/checking.csv`, `credit_inverted.csv`, `split_debit_credit.csv`.
- Project docs & security proof: `README.md`, `SECURITY.md`, `Resources/Pica.entitlements`, `Package.swift`.
- **Absences (do not fabricate):** No customer testimonials, user metrics, pricing/licensing commitments, press quotes, or external benchmarks.

## Product Principles

1. **Provably local, never "trust us."** Privacy lives in sandbox entitlements, zero dependencies, and an inspectable SQLite file.
2. **Never double-count, never lose the source.** Overlapping exports, internal transfers, and retailer histories reconcile cleanly while raw source text stays immutable.
3. **Clear observation over budgeting guilt.** Surface cash flow, top merchants, recurring bills, and purchase history without imposing budget goals or manual tagging chores.
4. **Comfortable desktop legibility.** Favor readable macOS text sizes, strong dark/light contrast, and keyboard shortcuts over dense micro-type.
5. **One mascot, zero identity drift.** Let the magpie Dock icon stand alone; keep in-app branding to the `pica •` wordmark.

## Accessibility & Inclusion

- Comfortable, larger macOS text sizes and strong contrast across both dark and light appearances are confirmed baseline expectations.
- Keyboard shortcuts support core navigation and privacy workflows (`⌘I`, `⌘P`, `⌘R`, `⇧⌘D`, `⌘F`, `Esc`).
- *Undecided:* Full VoiceOver / screen-reader certification was not specified as a formal requirement yet.
