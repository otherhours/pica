# Changelog

All notable changes to Pica are documented in this file.
Releases are published with SHA-256-verified DMGs on [GitHub Releases](https://github.com/otherhours/pica/releases).

## [Unreleased]

### Added
- Support for Amazon Privacy Central `Order History.csv` exports alongside legacy transaction-history CSV exports (`#4`).

## [0.1.2] - 2026-12-25

### Changed
- Editorial redesign across Pica with improved accessibility, performance, and `PRODUCT.md` / `DESIGN.md` documentation (`#3`).

## [0.1.1] - 2026-12-25

### Added
- Local-only Amazon transaction history CSV import and explorer view, stored separately from bank totals (`#1`).

### Changed
- Updated app icon to the chibi magpie and terracotta coin artwork (`#2`).

## [0.1.0] - 2026-12-24

### Added
- Initial local-only macOS 26+ (Apple Silicon) SwiftUI CSV personal finance visualizer with zero third-party dependencies and App Sandbox offline enforcement.
- RFC-4180 bank CSV importer with header-fingerprinted profiles, occurrence-indexed deduplication, internal transfer matching, triage queue with categorization rules, recurring bill detection, Swift Charts overview/spending views, Privacy Mode (`⌘P`), and local SQLite storage.
- GitHub Actions release workflow and DMG packaging scripts.
