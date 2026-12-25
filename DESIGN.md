---
name: Pica
description: Calm, local-only macOS editorial finance ledger with split-decimal currency, adaptive ink/paper canvas, and warm terracotta/emerald accents.
colors:
  terracotta-primary: "#c85a32"
  terracotta-bright: "#e87d54"
  terracotta-deep: "#9e4021"
  emerald-income: "#2d8a68"
  emerald-bright: "#4dc294"
  emerald-deep: "#1f664c"
  slate-neutral: "#3d5a80"
  slate-bright: "#8aaddb"
  canvas-dark: "#111312"
  canvas-light: "#f6f5f1"
  sidebar-dark: "#0e0f0f"
  sidebar-light: "#eeece8"
  elevated-dark: "#1d201f"
  elevated-light: "#ffffff"
  muted-dark: "#bdbdbd"
  muted-light: "#575757"
  uncategorized-dark: "#9e9ea6"
  uncategorized-light: "#6b6b73"
typography:
  hero:
    fontFamily: "SF Pro Rounded, system-ui, sans-serif"
    fontSize: "52px"
    fontWeight: 600
    letterSpacing: "-1.8px"
  hero-fraction:
    fontFamily: "SF Pro Rounded, system-ui, sans-serif"
    fontSize: "28px"
    fontWeight: 500
    letterSpacing: "-0.72px"
  wordmark:
    fontFamily: "SF Pro Rounded, system-ui, sans-serif"
    fontSize: "22px"
    fontWeight: 900
    letterSpacing: "-0.5px"
  section-title:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "16.5px"
    fontWeight: 600
  row-title:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "14.5px"
    fontWeight: 500
  body:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "13.5px"
    fontWeight: 400
  control:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "12.5px"
    fontWeight: 600
  meta:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 400
  mono:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "12px"
    fontWeight: 400
rounded:
  bar: "6px"
  row: "12px"
  tile: "11px"
  card: "16px"
  pill: "9999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "20px"
  xl: "28px"
  canvas-x: "36px"
  max-measure: "1120px"
components:
  pill-action:
    backgroundColor: "{colors.elevated-dark}"
    textColor: "#f0f0f0"
    typography: "{typography.control}"
    rounded: "{rounded.pill}"
    padding: "6.5px 13px"
  pill-menu:
    backgroundColor: "{colors.elevated-dark}"
    textColor: "#f0f0f0"
    typography: "{typography.control}"
    rounded: "{rounded.pill}"
    padding: "6.5px 12px"
  filter-chip:
    backgroundColor: "{colors.terracotta-primary}"
    textColor: "{colors.terracotta-bright}"
    typography: "{typography.meta}"
    rounded: "{rounded.pill}"
    padding: "4px 10px"
  editorial-card:
    backgroundColor: "{colors.elevated-dark}"
    rounded: "{rounded.card}"
    padding: "26px"
---

# Design System: Pica

## Overview

**Creative North Star: "The Private Editorial Ledger"**

Pica is a calm, local-only macOS 26+ finance studio built on an open ambient canvas instead of boxed spreadsheet chrome. Deep velvety ink in dark mode (`#111312`) and warm archival paper in light mode (`#F6F5F1`) replace stark system gray panels; warm terracotta and forest emerald echo the bundled chibi magpie + terracotta coin Dock icon.

Hierarchy comes from monumental split-decimal typography, hairline rules (`0.75pt`), generous breathing room centered around a `1120pt` reading measure, and tactile pill controls that keep every flow responsive and readable across `960×620` minimum windows and wide desktop displays.

**Key Characteristics:**
- Open ambient canvas with subtle radial terracotta/emerald/slate glows — never a grid of boxed KPI cards.
- One mascot (`Resources/AppIcon.icns` in the Dock) and one lowercase wordmark (`pica •` in `SF Pro Rounded` black inside the sidebar).
- Split-decimal tabular currency (`$49,223` + softer `.27`) everywhere primary figures appear.
- Minimum `12pt` text floor for all metadata, badges, axis labels, and drawer details.
- Native macOS privacy and zero-dependency craft (SwiftUI + Swift Charts + SF Symbols).

## Colors

Dynamic `NSColor(name:dynamicProvider:)` tokens live in `Sources/Pica/Theme.swift` (`EditorialPalette`) and adapt cleanly between dark ink and warm paper.

### Primary
- **Terracotta Coin** (`#c85a32` base / `#e87d54` bright dark-mode highlight / `#9e4021` deep): Expense bars, Amazon spend series, active year/destination filters, partial-year `YTD` cues, triage badge, and the `pica •` coin dot.

### Secondary
- **Forest Emerald** (`#2d8a68` base / `#4dc294` bright dark-mode highlight / `#1f664c` deep): Income bars, net cash-flow surplus, refunds, saved-rule checkmarks, local-only status indicator, and primary import/commit pills.

### Tertiary
- **Slate Ledger** (`#3d5a80` base / `#8aaddb` bright dark-mode text): Secondary `Orders` chart series, internal transfer badges, `Summary` row chips, and Ledger filter accents.

### Neutral
- **Velvety Ink / Archival Paper** (`#111312` dark / `#f6f5f1` light): Main window canvas base.
- **Quiet Sidebar** (`#0e0f0f` dark / `#eeece8` light): Slightly recessed navigation rail.
- **Elevated Surface** (`#1d201f` dark / `#ffffff` light): Focused review card (`Triage`), popovers, sliding tab thumb, toast pill, and sheet previews.
- **Muted Ink** (`#bdbdbd` dark / `#575757` light): Secondary labels, timestamps, axis ticks, and inactive controls (high readability in both themes).
- **Hairline Rule** (`9%` white in dark / `9%` black in light, `0.75pt`): Separates sections, rows, and month chapters without visual noise.

### Named Rules
**The Contrast-Safe Tint Rule.** Never render raw `category.colorHex` strings directly as foreground text on dark `#111312` or light `#F6F5F1`. Pass every category color used for text or icons through `EditorialPalette.accessibleText(for:)`, which lifts dark hues (`brightness >= 0.80`) in dark mode and deepens bright hues (`brightness <= 0.46`) in light mode.

## Typography

**Display & Hero Money Font:** `SF Pro Rounded` (with tabular digits / `.monospacedDigit()`)
**UI & Body Font:** `SF Pro` (system default)
**Data & Identifiers Font:** `SF Mono` (bank descriptions, Amazon order/line IDs, rule patterns, SQLite path)

**Character:** Rounded warmth on hero figures and the lowercase `pica •` wordmark balances crisp, calm `SF Pro` labels and monospaced source text.

### Hierarchy
- **Hero Money** (`52pt` rounded semibold, `-1.8pt` tracking; fraction `28pt` medium at `72%` opacity): Primary cash flow, spending, recurring run-rate, and Amazon totals.
- **Wordmark** (`22pt` rounded black, `-0.5pt` tracking + `5.5pt` terracotta dot): Sidebar brand header only.
- **Section Title** (`16.5pt` semibold): `Monthly Cash Flow`, `Top Categories`, `Merchant Rules`, `Accounts`, `Import History`, `Shipping Destinations`.
- **Row Title** (`14.5pt` medium): Ledger merchants, Amazon item titles, recurring series, accounts, import filenames.
- **Body** (`13.5pt` regular): Descriptions, search input, rule inputs, expanded drawer titles, empty states.
- **Control** (`12.5pt` semibold/medium): `EditorialActionPill`, `EditorialMenuPill`, `EditorialSlidingTabs`, `EditorialSortPill`.
- **Meta & Badge** (`12pt` regular/medium; monospaced for IDs/paths): Dates, counts, axis labels, chips, tooltips, helper text.

### Named Rules
**The 12pt Legibility Floor Rule.** Do not use `.caption2`, `.caption`, or sub-`12pt` point sizes for readable text, badges, or axis labels. Reference `EditorialType` tokens in `Theme.swift`.

**The No-Kicker Rule.** Hero totals and expanded drawers lead directly with the primary value or title — never place uppercase micro-eyebrows above them.

## Layout

- **Shell:** `.windowStyle(.hiddenTitleBar)` with a custom collapsible, drag-resizable sidebar (`190–280pt`, default `214pt`, toggled via button or `⌃⌘S`) and a minimal integrated top bar (`Account`, `Month`, shortcuts `⌘/`, privacy `⌘P`, `Import` `⌘I`).
- **Reading measure:** Open scrollable content centered at `maxWidth: 1120pt` (`940–1000pt` on focused single-column views like `Triage`, `Recurring`, and `Rules & Imports`), with `36pt` horizontal padding.
- **Section rhythm:** `26–32pt` vertical spacing between major hairline-separated bands; `10–12pt` internal vertical padding on tactile rows.
- **Adaptivity (`960×620` min / `1200×780` default):** `ViewThatFits` stacks `SpendingView` (donut over list), `AmazonView` hero controls, and `RulesAndImportsView` rule builder cleanly when detail width narrows. Import sheets stay `<= 590pt` tall to fit minimum laptop heights.
- **Sticky chapters:** `AmazonView` and `LedgerView` pin `EditorialMonthHeader` rows (`pinnedViews: [.sectionHeaders]`) during `Date`-sorted scrolling.

## Elevation & Depth

Surfaces are **flat by default** using tonal steps and crisp `0.75pt` hairline borders (`EditorialPalette.hairline`) rather than heavy card shadows. Ambient radial gradients behind the hero region establish warmth without floating rectangles.

Only transient overlays carry soft elevation: the sliding tab thumb (`radius: 4, y: 1`), toast pill (`radius: 14, y: 6`), and drag-and-drop CSV overlay (`radius: 28, y: 12`).

## Shapes

- **Pills (`9999pt` capsule):** All interactive controls — `EditorialActionPill`, `EditorialMenuPill`, `EditorialSlidingTabs`, `EditorialSearchField`, `EditorialFilterChip`, status badges, and toast.
- **Cards & Drawers (`12–16pt` continuous):** `16pt` for the focused `Triage` card and import preview tables; `12pt` for expanded inline row drawers and hover states.
- **Icon Tiles (`30%` of size, continuous):** Soft `12%`-tinted rounded squares (`30–40pt`) wrapping SF Symbols.
- **Bars (`6pt` top corners, `1pt` bottom corners):** Sculptural top-rounded `UnevenRoundedRectangle` bar marks sitting straight on the open baseline.

## Components

- **`SplitMoneyText`:** Rounded dollars + softer fraction (`0.72` opacity) with `.monospacedDigit()`, `.contentTransition(.numericText())`, privacy redaction (`$•••`), and combined VoiceOver label.
- **`EditorialMenuPill`:** Capsule styling wraps `Menu` *outside* the control (with `.menuStyle(.button)` + `.buttonStyle(.plain)` + `.menuIndicator(.hidden)`) so macOS never strips the pill background or moves the chevron left.
- **`EditorialSlidingTabs`:** Segmented capsule switcher animated with `matchedGeometryEffect`, honoring `accessibilityReduceMotion` and reporting `.isSelected`.
- **`EditorialActionPill`:** Primary (tinted emerald/terracotta) and neutral capsule buttons; disabled state uses calm muted fill with readable `mutedText` rather than washed-out white-on-dim tint.
- **`EditorialSearchField`:** Pill search input with magnifying glass, accent focus border, and one-click clear button (`⌘F` / `Esc`).
- **`EditorialMonthHeader`:** Translucent pinned section header showing month label, row count, and subtotal/net total over a hairline rule.
- **`KeyboardShortcutsSheet`:** Clean local cheat sheet (`⌘/` or top-bar `⌘` button).

## Do's and Don'ts

### Do:
- **Do** use `EditorialType`, `EditorialPalette`, and `editorialMotion(_:reduceMotion:)` from `Theme.swift`.
- **Do** apply `EditorialMenuPill` with its capsule outside `Menu` for every dropdown.
- **Do** isolate rapid pointer hover state from collection filtering/sorting (`AmazonDerivedData`, `LedgerCacheKey`).
- **Do** pair every icon-only button with `.accessibilityLabel` and `.help`, and guard destructive deletes/undos with confirmation or an Undo toast.
- **Do** preserve `PRODUCT.md`'s hard invariants: zero network entitlement, zero dependencies, exact `Int64` cents, immutable source text, and isolated Amazon storage.

### Don't:
- **Don't** bring back stock `Table`, `Form(.grouped)`, `.menuStyle(.borderlessButton)` pills, or boxed 4-card KPI grids.
- **Don't** use raw `category.colorHex` as foreground text without `EditorialPalette.accessibleText(for:)`.
- **Don't** add a second competing bird icon beside `pica •` in the sidebar.
- **Don't** drop text below `12pt` or animate state transitions without checking `accessibilityReduceMotion`.
- **Don't** silently skip zero-spend years or label partial current-year totals without `YTD`.
