# PocketKit

**Everyday Mac Utilities — Built 100% Native for macOS**

PocketKit is an **offline-first**, zero-dependency macOS utility suite built with **Swift**, **SwiftUI**, and **Swift 6 strict concurrency**. Designed around Apple Human Interface Guidelines (HIG), it brings three core daily utilities—**QR Code Studio**, **Smart Unit Converter**, and **Developer Tools**—together in one fast, lightweight native Mac app with **Menu Bar Quick Access**.

![macOS](https://img.shields.io/badge/macOS-15.6%2B-000000?logo=apple&logoColor=white)
![Hardware](https://img.shields.io/badge/Hardware-Apple%20Silicon-1D1D1F?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6%20Strict%20Concurrency-F05138?logo=swift&logoColor=white)
![Architecture](https://img.shields.io/badge/Architecture-Offline--First-2E7D32)
![Dependencies](https://img.shields.io/badge/Third--Party%20Dependencies-Zero-0A66C2)
![Milestone](https://img.shields.io/badge/Milestone-v0.3--unit--converter-6A1B9A)

---

## Core Design Principles

a. **Offline-First Architecture:** All core QR generation, reverse parsing, unit conversion, developer text formatting, styling, export, and local storage run 100% offline on-device with zero telemetry or cloud accounts. Optional network conveniences—such as live `MapKit` previews in Location QR codes (with automatic offline fallback) and 1-click browser link verification in Social QR codes—never block offline workflows.

b. **Zero Third-Party Dependencies:** Built exclusively on native Apple frameworks (`SwiftUI`, `AppKit`, `CoreImage`, `Vision`, `MapKit`, `UniformTypeIdentifiers`).

c. **Native macOS Craft:** Clean `NavigationSplitView` layout, unified `PocketTypography` desktop scale (`11.5pt–15pt`), Light & Dark Mode contrast polish, native Liquid Glass controls, full macOS menu bar commands, and `1040 × 730` minimum window safety.

---

## Features & Current Progress

### 1. QR Code Studio — Complete (`v0.2-qr-studio-complete`)

A studio-grade, offline-first QR generator, designer, organizer, and batch exporter organized in a balanced **55% / 45% Bento workspace**.

#### 9 Offline-First Templates

a. **URL / Text** — Links and arbitrary UTF-8 text.

b. **Wi-Fi** — WPA/WPA2, WEP, and Open network credentials with hidden SSID support.

c. **Contact (vCard)** — Structured contact cards with country/region catalog support.

d. **Email** — Recipient, subject, and body encoding.

e. **Phone / SMS** — Unified template with native Liquid Glass `Call | SMS` segmented switch (`tel:` and `SMSTO:` with full UTF-8 support).

f. **Event** — Calendar event payloads with a custom macOS date/time picker sheet.

g. **Location** — Coordinate-based location QR codes with live `MapKit` preview and graceful offline fallback.

h. **WhatsApp** — Click-to-chat (`wa.me`) links with RFC 3986 percent-encoding and full UTF-8 message support.

i. **Social** — 9 platforms (**LinkedIn, GitHub, Instagram, X, Threads, Reddit, YouTube, Facebook, Telegram**) featuring a 3×3 offline vector brand logo grid, smart URL/handle normalization, live generated link card (`Copy Link` & `Open`), and a 1-click undoable **Quick Brand Kit** (`Brand Color`, `Center Logo`, `Quick Caption`).

#### Preview, Inspector, Library & Export

a. **Live Scan-Verified Preview:** Real-time contrast verification (`Scan-Verified`), error correction & byte metadata pills, and 1-click `Copy Image`, `Export`, and `Share`.

b. **Styling Inspector & Presets:** Full `Style`, `Center`, and `Caption` Inspector with reusable presets (`Save Style`), gradients, transparent background, module/eye shapes, quiet zone control, and full Undo/Redo (`⌘Z` / `⇧⌘Z`).

c. **Saved QR Folders & Library:** Collapsible `FOLDERS` sidebar section, 1-click `Save` / `New Folder & Save` from Preview with duplicate-name protection, and `QRFolderGalleryView` with in-memory redacted thumbnails, multi-select (`⌘+Click`, drag marquee, `⌘+A`), `Open in Studio`, `Copy PNG`, rename, move, and confirmed delete—persisted atomically on disk.

d. **History, Reverse Import & High-Res / Batch Export:** Local History with backward-compatible decoding, reverse payload parser (`Import`) supporting all 9 template types, crisp **PNG** (`512 px`, `1,024 px`, `2,048 px`, `4,096 px`), vector **SVG**, **PDF**, and **Batch QR Export** from CSV/TXT or multi-line input.

### 2. Smart Unit Converter — Complete (`v0.3`)

A fast, offline-first measurement workspace with natural-language query parsing, inline math evaluation, atomic local persistence, and a standalone-ready Swift 6 module architecture.

#### 15 Offline Categories in 3 Collapsible Sidebar Groups

a. **Everyday (7):** Length, Weight, Temperature (including Rankine `°R` & absolute-zero guard), Area, Volume (including Imperial Pint `imp pt` & Imperial Gallon `imp gal`), Time, and Speed (including `Mach` & knots `kn`).

b. **Science & Engineering (5):** Pressure, Energy, Power, Angle, and Frequency.

c. **Computing & Design (3):** Digital Storage (`SI 1000` vs `IEC 1024`), Data Rate, and CSS & Print (`px`, `pt`, `pc`, `rem`, `in`, `mm`, `cm` with configurable `rem` base).

#### Pure-Swift Engine, Smart Bar & Persistence

a. **Pure-Swift Offline Engine:** Typed unit scaling (`UnitScale`), inline math expression evaluator (`+ - * / ^ ( )`, scientific notation, and feet-and-inches `5'11"`), live conversion formulas, and compound readouts (`ft + in`, `lb + oz`, `d h m s`).

b. **Natural Query Parser (`⌘K`) & Cross-Category Search:** Instant parsing of everyday and technical queries—such as `180 cm to ft`, `250 mbps -> mb/s`, `5' 11" to cm`, and `1 gib to gb`—with alias resolution across all 15 categories.

c. **Offline Atomic Persistence:** Disk-backed JSON store (`Application Support/PocketKit/UnitConverter/`) for searchable History (with native Edit-mode multi-select), Pinned Favorite Pairs, per-category last-used units, and a 50-step Undo/Redo stack (`⌘Z` / `⇧⌘Z`).

d. **Native macOS UX & Menu Bar:** Bidirectional Hero Card, Compare-All Matrix, centered Guide sheet, upgraded Menu Bar Quick Convert, and conflict-free keyboard shortcuts (`⌘K`, `⇧⌘S`, `⌘S`, `⇧⌘C`, `⌥⌘C`, `⌘D`, `⌘Y`, `⌘Z`/`⇧⌘Z`).

e. **Standalone Module Architecture:** Zero third-party dependencies, 100% offline, Swift 6 strict concurrency, and cleanly decoupled Unit Converter models, services, view models, and views ready for independent extraction.

### 3. Menu Bar Quick Access

A lightweight, always-ready macOS menu bar companion (`MenuBarQuickAccessView`, `wrench.and.screwdriver`) built for fast everyday workflows without leaving your active workspace.

a. **Instant Utility Access:** Open quick actions directly from the macOS menu bar popover from any Space or full-screen app.

b. **Upgraded Quick Convert & Clipboard Workflows:** Trigger instant unit conversions, QR actions, and clipboard utilities without switching windows.

c. **Seamless Studio Handoff:** Jump straight from the menu bar popover into the full PocketKit desktop window whenever deeper editing or export is needed.

d. **Native macOS Behavior:** Respects Light/Dark Mode, stays lightweight in memory, and works offline.

### 4. Developer Tools — Implemented (Expansion Planned)

a. Offline developer text & data utilities featuring a custom line-numbered JSON editor (`LineNumberedJSONEditor`), read-only formatted code output view (`ReadOnlyCodeOutputView`), and large-file handling (`LargeFileManager`).

---

## Menu Bar Commands & Keyboard Shortcuts

| Menu | Command | Shortcut | Scope / Action |
| :--- | :--- | :--- | :--- |
| **Tools** | QR Code Studio | `⌘1` | Switch to QR Code Studio |
| **Tools** | Smart Unit Converter | `⌘2` | Switch to Smart Unit Converter |
| **Tools** | Developer Tools | `⌘3` | Switch to Developer Tools |
| **File** | Save QR as PNG... | `⌘S` | QR Studio: Export active QR code as PNG |
| **File** | Save Conversion to History | `⌘S` | Unit Converter: Save active conversion to History |
| **File** | Save QR Style Preset... | `⌥⌘S` | QR Studio: Save current QR style as a reusable preset |
| **File** | Batch Export QR Codes... | `⇧⌘B` | QR Studio: Open Batch QR Export sheet |
| **File** | Print QR Code... | `⌘P` | QR Studio: Print active QR code |
| **Edit** | Smart Query Bar | `⌘K` | Unit Converter: Focus natural-language Smart Query Bar |
| **Edit** | Swap Units | `⇧⌘S` | Unit Converter: Swap source and target units |
| **Edit** | Copy QR Image / Copy Result | `⇧⌘C` | QR Studio: Copy rendered PNG / Unit Converter: Copy result |
| **Edit** | Copy Full Equation | `⌥⌘C` | Unit Converter: Copy formatted conversion equation |
| **Edit** | Pin / Unpin Favorite Pair | `⌘D` | Unit Converter: Toggle current unit pair in Favorites |
| **Edit** | Paste & Decode QR Image | `⇧⌘V` | QR Studio: Decode a QR image from clipboard into Studio |
| **Edit** | Reset QR Style | — | QR Studio: Reset QR visual styling to defaults |
| **Edit** | Undo / Redo | `⌘Z` / `⇧⌘Z` | Undo or redo mutations (QR styles & 50-step Unit Converter stack) |
| **View** | Show History | `⌘Y` | Toggle History popover (QR Code Studio & Unit Converter) |

---

## Project Structure

~~~text
PocketKit/
├── Package.swift
├── CHANGELOG.md
├── PocketKit/
│   ├── PocketKitApp.swift
│   ├── ContentView.swift
│   ├── Models/
│   │   ├── AddressRegionCatalog.swift
│   │   ├── DeveloperTool.swift
│   │   ├── QRBatchModels.swift
│   │   ├── QRCodeModel.swift
│   │   ├── QRDesignSnapshot.swift
│   │   ├── QRHistoryEntry.swift
│   │   ├── QRStylePreset.swift
│   │   ├── TextToolModel.swift
│   │   ├── ToolSection.swift
│   │   └── UnitConverterModel.swift             # 15 categories, typed scales, persistence & snapshot models
│   ├── Services/
│   │   ├── DeveloperToolService.swift
│   │   ├── HistoryStorageService.swift          # Atomic JSON persistence (Application Support/PocketKit/UnitConverter/)
│   │   ├── LargeFileManager.swift
│   │   ├── QRBatchExporter.swift
│   │   ├── QRBatchParser.swift
│   │   ├── QRCodeService.swift
│   │   ├── QRCodeService+Parser.swift
│   │   ├── QRCodeService+PDF.swift
│   │   ├── QRCodeService+Rendering.swift
│   │   ├── QRCodeService+SVG.swift
│   │   ├── QRHistoryStore.swift                 # History & Saved QR Folder persistence
│   │   ├── QRStylePresetStore.swift
│   │   ├── UnitConversionService.swift          # Pure-Swift offline conversion & absolute-zero guard
│   │   ├── UnitExpressionParser.swift           # Inline math & feet-and-inches evaluator
│   │   ├── UnitFormulaAndCompoundService.swift  # Live formulas & compound readouts
│   │   └── UnitQueryParser.swift                # Natural query parser & cross-category unit search
│   ├── ViewModels/
│   │   ├── QRCodeViewModel*.swift               # Core, Batch, Export, Generation, History, Presets, Snapshot, Templates, Undo
│   │   ├── TextToolViewModel*.swift             # Core, LargeFile, Operations
│   │   └── UnitConverterViewModel*.swift        # Core, Favorites, History
│   ├── Views/
│   │   ├── AboutPocketKitView.swift
│   │   ├── CountryPickerView.swift
│   │   ├── LineNumberedJSONEditor.swift
│   │   ├── MenuBarQuickAccessView.swift
│   │   ├── QRBatchExportSheet.swift
│   │   ├── QRCodeStudioView*.swift              # Bento Studio, Forms, Preview, Inspector, Popovers, Folder Gallery
│   │   ├── QREventDateTimePickerSheet.swift
│   │   ├── QRLocationMapPreview.swift
│   │   ├── ReadOnlyCodeOutputView.swift
│   │   ├── TextToolView.swift
│   │   └── UnitConverterView*.swift             # Core, SmartBar, HeroCard, CompareMatrix, History, Favorites, Guide
│   └── Utils/
│       ├── AdaptiveStyles.swift
│       ├── ClickOutsideFocusDismissal.swift
│       ├── LiquidGlassSegmentedControl.swift
│       ├── PasteboardHelper.swift
│       ├── QRLocationSupport.swift
│       └── View+Extensions.swift                # Centralized PocketTypography scale
└── PocketKitTests/
    ├── DeveloperToolsTests.swift
    ├── MenuBarAndRoutingTests.swift
    ├── QRBatchExportTests.swift
    ├── QRCodeCoreAndParserTests.swift
    ├── QRCodeQuickActionsTests.swift
    ├── QRCodeStudioTests.swift
    ├── QRCodeUndoTests.swift
    ├── QRDesignSnapshotTests.swift
    ├── QRHistoryTests.swift
    ├── QRStylePresetTests.swift
    ├── UnitConverterShortcutsAndMenuBarTests.swift
    ├── UnitConverterTests.swift
    ├── UnitQueryParserTests.swift
    └── UnitStorageAndFavoritesTests.swift
~~~

---

## Requirements & Building

### System Requirements

a. **macOS 15.6 (Sequoia)** or later

b. **Mac with Apple Silicon**

c. **Xcode** with Swift 6 toolchain (for building from source)

### Run the App (Xcode)

1. Open `PocketKit.xcodeproj` in Xcode.
2. Select the `PocketKit` scheme (`My Mac`) and press **`⌘R`** to build and run.

### Run the Unit Test Suite (Terminal)

PocketKit maintains a comprehensive `PocketKitCore` SwiftPM test suite covering QR generation, reverse parsing, undo, history/folder persistence, Smart Unit Converter engine/queries/persistence/shortcuts, menu bar routing, and developer tools:

~~~bash
swift test
~~~

---

## Roadmap

- [x] **v0.1** — Core macOS architecture, Menu Bar Quick Access, Unit Converter foundation, Developer Tools foundation
- [x] **v0.2 (`v0.2-qr-studio-complete`)** — Complete Offline-First QR Code Studio (9 templates, Quick Brand Kit, Saved QR Folders, Batch Export, App-Wide Typography Polish)
- [x] **v0.3 (`v0.3-unit-converter`)** — Complete Offline-First Smart Unit Converter (15 categories, inline math & natural query parser, atomic persistence, Compare-All Matrix, upgraded Menu Bar Quick Convert)
- [ ] **v0.4** — Expanded Developer Tools suite
- [ ] **v1.0** — Final App Icon, release hardening, and Mac App Store submission
