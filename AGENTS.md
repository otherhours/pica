# Repository Guide (`Pica`)

Pica is a local-only macOS 26+ (Apple Silicon) personal finance CSV visualizer built with SwiftUI, Swift Charts, and system `sqlite3`.

## Layout

- `Package.swift` — Swift 6.2 tools manifest using `.swiftLanguageMode(.v5)`; exports `PicaCore` (library) and `Pica` (executable) with **zero third-party dependencies**.
- `Sources/PicaCore/` — headless domain logic and persistence:
  - `Models.swift` — core types, `MoneyFormatter`, exact `Int64` cent parsing/formatting.
  - `CSVParser.swift` — RFC-4180 parser, delimiter detection, BOM/encoding fallback, SHA-256 helper, header fingerprinting, profile suggestion.
  - `LedgerEngine.swift` — normalization, merchant cleaning, occurrence-indexed deduplication, rule application, transfer matching, recurring series detection, cash-flow and merchant aggregations.
  - `AmazonHistory.swift` — auto-detection and parsing for legacy Amazon transaction-history exports and Amazon Privacy Central `Order History.csv` exports, order grouping, spend/place aggregations.
  - `SQLiteStore.swift` — direct `sqlite3` persistence (`~/Library/Application Support/Pica/ledger.sqlite` by default, `:memory:` when `url` is `nil`), JSON rule export/import, batch undo, wipe all data.
  - `SampleData.swift` — six months of fictional bank transactions for empty-state demos.
- `Sources/Pica/` — SwiftUI desktop app (`PicaApp.swift`, `AppState.swift`, `ContentView.swift`, `OverviewView.swift`, `SpendingView.swift`, `RecurringAndTriageViews.swift`, `LedgerView.swift`, `AmazonView.swift`, `ImportSheet.swift`, `AmazonImportSheet.swift`, `RulesAndImportsView.swift`, `Theme.swift`, `TypeAliases.swift`).
- `Tests/PicaCoreTests/` — XCTest suite (`PicaCoreTests.swift`) and CSV fixtures in `Fixtures/`.
- `Resources/` — `Pica.entitlements`, `Info.plist`, app icon assets.
- `scripts/` — `build.sh`, `create-dmg.sh`, `bump-version.sh`, `dmg/How to Install.txt`.
- `.github/workflows/` — `ci.yaml` (test + arm64 release build on `macos-26`) and `release.yaml` (manual `workflow_dispatch` version bump, DMG, SHA-256, GitHub Release).

## Hard Invariants

Do not violate these without explicit user approval:

1. **Zero third-party dependencies** in `Package.swift`.
2. **Offline-enforced App Sandbox** — `Resources/Pica.entitlements` must keep `com.apple.security.app-sandbox` enabled and must **not** add `com.apple.security.network.client`.
3. **Exact integer cents (`Int64`)** for all monetary amounts — never floating-point arithmetic.
4. **Timezone-independent `YYYY-MM-DD` calendar dates** for transaction and purchase dates.
5. **Immutable source text** — preserve raw bank descriptions and full Amazon product titles.
6. **No sensitive logging** — never log transaction descriptions, titles, addresses, or dollar amounts.
7. **Isolated retailer history** — keep `amazon_items` / `amazon_import_batches` separate from bank `transactions` so totals never double-count.

## Commands

```bash
swift test
./scripts/build.sh
codesign -d --entitlements - dist/Pica.app
./scripts/create-dmg.sh
```

## Related Docs

- `PRODUCT.md` — scope, positioning, brand commitments, and principles.
- `DESIGN.md` — visual system, color/type tokens, and layout guidelines.
- `SECURITY.md` — vulnerability reporting policy and offline guarantees.
- `CHANGELOG.md` — release notes history.
