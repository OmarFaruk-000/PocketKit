# PocketKit

**Everyday Mac Utilities — Built 100% Native for macOS**

PocketKit is an **offline-first**, zero-dependency macOS utility suite built with **Swift**, **SwiftUI**, and **Swift 6 strict concurrency**. Designed around Apple Human Interface Guidelines (HIG), it brings three core daily utilities—**QR Code Studio**, **Unit Converter**, and **Developer Tools**—together in one fast, lightweight native Mac app with **Menu Bar Quick Access**.

![macOS](https://img.shields.io/badge/macOS-15.6%2B-000000?logo=apple&logoColor=white)
![Hardware](https://img.shields.io/badge/Hardware-Apple%20Silicon-1D1D1F?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6%20Strict%20Concurrency-F05138?logo=swift&logoColor=white)
![Architecture](https://img.shields.io/badge/Architecture-Offline--First-2E7D32)
![Dependencies](https://img.shields.io/badge/Third--Party%20Dependencies-Zero-0A66C2)
![Milestone](https://img.shields.io/badge/Milestone-v0.2--qr--studio--complete-6A1B9A)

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

### 2. Menu Bar Quick Access

A lightweight, always-ready macOS menu bar companion (`MenuBarQuickAccessView`, `wrench.and.screwdriver`) built for fast everyday workflows without leaving your active workspace.

a. **Instant Utility Access:** Open quick actions directly from the macOS menu bar popover from any Space or full-screen app.

b. **Fast Copy & Clipboard Workflows:** Trigger quick conversions, QR actions, and clipboard utilities without switching windows.

c. **Seamless Studio Handoff:** Jump straight from the menu bar popover into the full PocketKit desktop window whenever deeper editing or export is needed.

d. **Native macOS Behavior:** Respects Light/Dark Mode, stays lightweight in memory, and works offline.

### 3. Smart Unit Converter — Implemented (Polish Planned)

a. Fast offline unit conversions across everyday and technical measurement categories, including length, weight, temperature, volume, and digital storage modes.

### 4. Developer Tools — Implemented (Expansion Planned)

a. Offline developer text & data utilities featuring a custom line-numbered JSON editor (`LineNumberedJSONEditor`), read-only formatted code output view (`ReadOnlyCodeOutputView`), and large-file handling (`LargeFileManager`).

---

## Menu Bar Commands & Keyboard Shortcuts

| Menu | Command | Shortcut | Action |
| :--- | :--- | :--- | :--- |
| **Tools** | QR Code Studio | `⌘1` | Switch to QR Code Studio |
| **Tools** | Smart Unit Converter | `⌘2` | Switch to Smart Unit Converter |
| **Tools** | Developer Tools | `⌘3` | Switch to Developer Tools |
| **File** | Save QR as PNG... | `⌘S` | Export active QR code as PNG |
| **File** | Save QR Style Preset... | `⌥⌘S` | Save current QR style as a reusable preset |
| **File** | Batch Export QR Codes... | `⇧⌘B` | Open Batch QR Export sheet |
| **File** | Print QR Code... | `⌘P` | Print active QR code |
| **Edit** | Copy QR Image | `⇧⌘C` | Copy rendered QR image to clipboard |
| **Edit** | Paste & Decode QR Image | `⇧⌘V` | Decode a QR image from clipboard into Studio |
| **Edit** | Reset QR Style | — | Reset QR visual styling to defaults |
| **Edit** | Undo / Redo | `⌘Z` / `⇧⌘Z` | Undo or redo style mutations |
| **View** | Show QR History | `⌘Y` | Toggle the QR History popover |

---

## Project Structure

~~~text
PocketKit/
├── Package.swift
├── PocketKit/
│   ├── PocketKitApp.swift
│   ├── ContentView.swift
│   ├── Models/
│   │   ├── AddressRegionCatalog.swift
│   │   ├── QRBatchModels.swift
│   │   ├── QRCodeModel.swift
│   │   ├── QRDesignSnapshot.swift
│   │   ├── QRHistoryEntry.swift
│   │   ├── QRStylePreset.swift
│   │   ├── ToolSection.swift
│   │   └── UnitConverterModel.swift
│   ├── Services/
│   │   ├── DeveloperToolService.swift
│   │   ├── LargeFileManager.swift
│   │   ├── QRBatchExporter.swift
│   │   ├── QRBatchParser.swift
│   │   ├── QRCodeService.swift
│   │   ├── QRCodeService+Parser.swift
│   │   ├── QRCodeService+PDF.swift
│   │   ├── QRCodeService+Rendering.swift
│   │   ├── QRCodeService+SVG.swift
│   │   ├── QRHistoryStore.swift          # History & Saved QR Folder persistence
│   │   └── QRStylePresetStore.swift
│   ├── ViewModels/
│   │   ├── QRCodeViewModel*.swift        # Core, Batch, Export, Generation, History, Presets, Snapshot, Templates, Undo
│   │   ├── TextToolViewModel*.swift      # Core, LargeFile, Operations
│   │   └── UnitConverterViewModel.swift
│   ├── Views/
│   │   ├── AboutPocketKitView.swift
│   │   ├── CountryPickerView.swift
│   │   ├── LineNumberedJSONEditor.swift
│   │   ├── MenuBarQuickAccessView.swift
│   │   ├── QRBatchExportSheet.swift
│   │   ├── QRCodeStudioView*.swift       # Bento Studio, Forms, Preview, Inspector, Popovers, Folder Gallery
│   │   ├── QREventDateTimePickerSheet.swift
│   │   ├── QRLocationMapPreview.swift
│   │   ├── ReadOnlyCodeOutputView.swift
│   │   ├── TextToolView.swift
│   │   └── UnitConverterView.swift
│   └── Utils/
│       ├── AdaptiveStyles.swift
│       ├── ClickOutsideFocusDismissal.swift
│       ├── LiquidGlassSegmentedControl.swift
│       ├── PasteboardHelper.swift
│       ├── QRLocationSupport.swift
│       └── View+Extensions.swift         # Centralized PocketTypography scale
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
    └── UnitConverterTests.swift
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

PocketKit maintains a comprehensive `PocketKitCore` SwiftPM test suite covering QR generation, reverse parsing, undo, history/folder persistence, menu bar routing, developer tools, and unit conversions:

~~~bash
swift test
~~~

---

## Roadmap

- [x] **v0.1** — Core macOS architecture, Menu Bar Quick Access, Unit Converter foundation, Developer Tools foundation
- [x] **v0.2 (`v0.2-qr-studio-complete`)** — Complete Offline-First QR Code Studio (9 templates, Quick Brand Kit, Saved QR Folders, Batch Export, App-Wide Typography Polish)
- [ ] **v0.3** — Smart Unit Converter UX & category refinements
- [ ] **v0.4** — Expanded Developer Tools suite
- [ ] **v1.0** — Final App Icon, release hardening, and Mac App Store submission
