# PocketKit

**Everyday Mac Utilities — Built 100% Native for macOS**

PocketKit is an **offline-first**, zero-dependency macOS utility suite built with **Swift**, **SwiftUI**, and **Swift 6 strict concurrency**. Designed around Apple Human Interface Guidelines (HIG), it brings three core daily utilities—**QR Code Studio**, **Unit Converter**, and **Developer Tools**—together in one fast, lightweight native Mac app with **Menu Bar Quick Access**.

![macOS](https://img.shields.io/badge/macOS-15.6%2B-000000?logo=apple&logoColor=white)
![Architecture](https://img.shields.io/badge/Hardware-Apple%20Silicon-1D1D1F?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6%20Strict%20Concurrency-F05138?logo=swift&logoColor=white)
![Offline-First](https://img.shields.io/badge/Architecture-Offline--First-2E7D32)
![Dependencies](https://img.shields.io/badge/Third--Party%20Dependencies-Zero-0A66C2)
![Milestone](https://img.shields.io/badge/Milestone-v0.2--qr--studio--complete-6A1B9A)

---

## Core Design Principles

- **Offline-First Architecture:** All core QR generation, reverse parsing, unit conversion, developer text formatting, styling, export, and local storage run 100% offline on-device with zero telemetry or cloud accounts. Optional network conveniences—such as live `MapKit` previews in Location QR codes (with automatic offline fallback) and 1-click browser link verification in Social QR codes—never block offline workflows.
- **Zero Third-Party Dependencies:** Built exclusively on native Apple frameworks (`SwiftUI`, `AppKit`, `CoreImage`, `Vision`, `MapKit`, `UniformTypeIdentifiers`).
- **Native macOS Craft:** Clean `NavigationSplitView` layout, unified `PocketTypography` desktop scale (`11.5pt–15pt`), Light & Dark Mode contrast polish, native Liquid Glass controls, keyboard shortcuts, and `1040 × 730` minimum window safety.

---

## Features & Current Progress

### 1. QR Code Studio — *Complete (`v0.2-qr-studio-complete`)*

A studio-grade, offline-first QR generator, designer, organizer, and batch exporter organized in a balanced **55% / 45% Bento workspace**.

- **9 Offline-First Templates:**
  - **URL / Text** — Links and arbitrary UTF-8 text.
  - **Wi-Fi** — WPA/WPA2, WEP, and Open network credentials with hidden SSID support.
  - **Contact (vCard)** — Structured contact cards with country/region catalog support.
  - **Email** — Recipient, subject, and body encoding.
  - **Phone / SMS** — Unified template with native Liquid Glass `Call | SMS` segmented switch (`tel:` and `SMSTO:` with full UTF-8 support).
  - **Event** — Calendar event payloads with a custom macOS date/time picker sheet.
  - **Location** — Coordinate-based location QR codes with live `MapKit` preview and graceful offline fallback.
  - **WhatsApp** — Click-to-chat (`wa.me`) links with RFC 3986 percent-encoding and full UTF-8 message support.
  - **Social** — 9 platforms (**LinkedIn, GitHub, Instagram, X, Threads, Reddit, YouTube, Facebook, Telegram**) featuring a 3×3 offline vector brand logo grid, smart URL/handle normalization, live generated link card (`Copy Link` & `Open`), and a 1-click undoable **Quick Brand Kit** (`Brand Color`, `Center Logo`, `Quick Caption`).
- **Live Scan-Verified Preview & Styling Inspector:**
  - Real-time contrast verification (`Scan-Verified`), error correction & byte metadata pills, and 1-click `Copy Image`, `Export`, and `Share`.
  - Full `Style`, `Center`, and `Caption` Inspector with custom presets (`Save Style`), gradients, transparent background, module/eye shapes, quiet zone control, and full Undo/Redo (`⌘Z` / `⇧⌘Z`).
- **Saved QR Folders & Library:**
  - Native top-sidebar `New Folder` action (`folder.badge.plus`), collapsible `FOLDERS` section, 1-click `Save` from Preview, and `QRFolderGalleryView` with `Open in Studio`, `Copy PNG`, rename, move, and delete—persisted atomically on disk.
- **History, Reverse Import & High-Res / Batch Export:**
  - Local History with backward-compatible decoding and a reverse payload parser (`Import`) that detects and restores all 9 template types from existing QR codes.
  - Export crisp **PNG** (`512 px`, `1,024 px`, `2,048 px`, `4,096 px`), vector **SVG**, and **PDF**, plus **Batch QR Export** from CSV/TXT or multi-line input.

### 2. Menu Bar Quick Access

A lightweight, always-ready macOS menu bar companion (`MenuBarQuickAccessView`) built for fast everyday workflows without breaking focus:

- **Instant Utility Access:** Open quick actions directly from the macOS menu bar popover from any Space or full-screen app.
- **Fast Copy & Clipboard Workflows:** Trigger quick conversions, QR actions, and clipboard utilities without switching away from your active window.
- **Seamless Studio Handoff:** Jump straight from the menu bar popover into the full PocketKit desktop window whenever deeper editing or export is needed.
- **Native macOS Behavior:** Respects Light/Dark Mode, stays lightweight in memory, and works completely offline.

### 3. Smart Unit Converter — *Implemented (Polish Planned)*

- Fast offline unit conversions across everyday and technical measurement categories, including length, weight, temperature, volume, and digital storage modes.

### 4. Developer Tools — *Implemented (Expansion Planned)*

- Offline developer text & data utilities featuring a custom line-numbered JSON editor (`LineNumberedJSONEditor`), read-only formatted code output view (`ReadOnlyCodeOutputView`), and large-file handling (`LargeFileManager`).

---

## Project Structure

~~~text
PocketKit/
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
    ├── QRCodeCoreAndParserTests.swift
    └── UnitConverterTests.swift
~~~

---

## Requirements & Building

### System Requirements
- **macOS 15.6 (Sequoia)** or later
- **Mac with Apple Silicon**
- **Xcode** with Swift 6 toolchain (for building from source)

### Run the App (Xcode)
1. Open `PocketKit.xcodeproj` in Xcode.
2. Select the `PocketKit` scheme (`My Mac`) and press **`⌘R`** to build and run.

### Run the Unit Test Suite (Terminal)
PocketKit maintains a comprehensive `PocketKitCore` SwiftPM test suite covering QR generation, reverse parsing, history/folder persistence, and unit conversions:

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
