# Changelog

All notable changes to **PocketKit** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) conventions.

---

## [v0.3.0] - 2026-12-22 — Smart Unit Converter

Completed the offline-first, zero-dependency **Smart Unit Converter** module across Phases 3.1–3.5 with Swift 6 strict concurrency and a standalone-ready architecture.

### Added

- **Phase 3.1 — 15 Offline Categories & Pure-Swift Conversion Engine:**
  - Expanded measurement coverage to **15 offline categories** organized into **3 collapsible sidebar groups**:
    - **Everyday:** Length, Weight, Temperature (with Rankine `°R` & absolute-zero guard), Area, Volume (with Imperial Pint `imp pt` & Imperial Gallon `imp gal`), Time, Speed (with `Mach` & knots `kn`).
    - **Science & Engineering:** Pressure, Energy, Power, Angle, Frequency.
    - **Computing & Design:** Digital Storage (`SI 1000` vs `IEC 1024`), Data Rate, CSS & Print (`px`/`pt`/`pc`/`rem`/`in`/`mm`/`cm` with configurable `rem` base).
  - Introduced typed scaling (`UnitScale` / `UnitConversionService`), inline math expression evaluator (`UnitExpressionParser` supporting `+ - * / ^ ( )`, scientific notation, and feet-and-inches `5'11"`), live conversion formulas, and compound readouts (`ft + in`, `lb + oz`, `d h m s`) via `UnitFormulaAndCompoundService`.
- **Phase 3.2 — Natural Query Parser & Cross-Category Search:**
  - Added `UnitQueryParser` and Smart Bar (`⌘K`) supporting natural-language queries (e.g., `180 cm to ft`, `250 mbps -> mb/s`, `5' 11" to cm`, `1 gib to gb`) and cross-category alias search.
- **Phase 3.3 — Offline Atomic Persistence, Favorites & Undo/Redo:**
  - Added disk-backed atomic JSON storage under `Application Support/PocketKit/UnitConverter/` (`HistoryStorageService`) for searchable conversion History (with native Edit-mode multi-select), Pinned Favorite Pairs, per-category last-used unit preferences, and a 50-step Undo/Redo stack (`UnitConverterSnapshot`).
- **Phase 3.4 — Native macOS Workspace UX & Standalone Module Architecture:**
  - Built modular SwiftUI workspace views (`UnitConverterView+SmartBar`, `+HeroCard`, `+CompareMatrix`, `+HistoryPopover`, `+FavoritesPopover`, `+GuidePopover`) and split ViewModels (`UnitConverterViewModel+Favorites`, `+History`) featuring a Bidirectional Hero Card, Compare-All Matrix, and centered Guide sheet.
  - Decoupled Unit Converter models, services, view models, and views for clean standalone module extraction with zero third-party dependencies.
- **Phase 3.5 — Menu Bar Quick Convert, Keyboard Shortcuts & Test Suite:**
  - Upgraded **Menu Bar Quick Access** (`MenuBarQuickAccessView`) with fast Quick Convert workflows.
  - Added conflict-free macOS keyboard shortcuts (`⌘K`, `⇧⌘S`, `⌘S`, `⇧⌘C`, `⌥⌘C`, `⌘D`, `⌘Y`, `⌘Z`/`⇧⌘Z`).
  - Expanded SwiftPM test coverage with `UnitQueryParserTests`, `UnitStorageAndFavoritesTests`, `UnitConverterShortcutsAndMenuBarTests`, and updated `UnitConverterTests`.

### Fixed

- **v0.2 QR Code Studio Hotfix (`ShareableQRPNG`):** Fixed `ShareLink` PNG sharing reliability for generated QR codes via `ShareableQRPNG`.

---

## [v0.2.0] — QR Code Studio (`v0.2-qr-studio-complete`)

### Added

- Completed the offline-first **QR Code Studio** in a 55% / 45% Bento workspace with 9 templates (URL/Text, Wi-Fi, Contact vCard, Email, Phone/SMS, Event, Location with `MapKit` preview + offline fallback, WhatsApp, and Social with 9 platforms & 1-click Quick Brand Kit).
- Live scan-verified preview, `Style` / `Center` / `Caption` Inspector, reusable style presets, and Undo/Redo (`⌘Z` / `⇧⌘Z`).
- Saved QR Folders & Library (`QRFolderGalleryView`) with atomic local persistence, reverse payload import, high-resolution PNG/SVG/PDF export, and Batch QR Export.
- App-wide `PocketTypography` desktop scale polish and SwiftPM unit test coverage.

---

## [v0.1.0] — Core Foundation

### Added

- Initial native macOS SwiftUI `NavigationSplitView` architecture with Swift 6 strict concurrency and zero third-party dependencies.
- **Menu Bar Quick Access** companion popover (`MenuBarQuickAccessView`).
- Foundational **Unit Converter** and **Developer Tools** (including `LineNumberedJSONEditor`, `ReadOnlyCodeOutputView`, and `LargeFileManager`).
