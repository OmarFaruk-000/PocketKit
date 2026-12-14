# PocketKit — Native, Zero-Dependency macOS Utility Suite

![macOS 15.6+](https://img.shields.io/badge/macOS-15.6%2B-blue)
![Xcode 27+](https://img.shields.io/badge/Xcode-27%2B-blue)
![Swift 5.0](https://img.shields.io/badge/Swift-5.0-orange)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-blue)
![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-green)
![100% Offline](https://img.shields.io/badge/Offline-100%25-brightgreen)

PocketKit is an active native macOS project built and run from source via Xcode. It is a collection of essential developer and productivity utilities built purely with native Apple frameworks (SwiftUI, AppKit, CoreImage), designed to be 100% offline with zero third-party dependencies.

## Overview & Design Philosophy

PocketKit prioritizes native performance and privacy. By avoiding third-party packages, we ensure maximum security and longevity for our tools. The interface is adaptive, featuring a custom sidebar navigation and a system accent-color adaptive design that respects macOS appearance settings.

## Project Structure

```text
PocketKit/
├── Models/                 # Data structures
│   ├── QRCodeModel.swift
│   ├── TextToolModel.swift
│   ├── ToolSection.swift
│   └── UnitConverterModel.swift
├── Services/               # Offline processing logic
│   ├── DeveloperToolService.swift
│   ├── HistoryStorageService.swift
│   ├── QRCodeService.swift
│   └── UnitConversionService.swift
├── ViewModels/             # Bridge between models and UI
│   ├── QRCodeViewModel.swift
│   ├── TextToolViewModel.swift
│   └── UnitConverterViewModel.swift
├── Views/                  # SwiftUI UI components
│   ├── LineNumberedJSONEditor.swift
│   ├── QRCodeStudioView.swift
│   ├── ReadOnlyCodeOutputView.swift
│   ├── TextToolView.swift
│   └── UnitConverterView.swift
├── Utils/                  # Reusable UI helpers
│   ├── AdaptiveStyles.swift
│   ├── LiquidGlassSegmentedControl.swift
│   ├── PasteboardHelper.swift
│   └── View+Extensions.swift
└── PocketKitApp.swift      # Application entry point
```

## Core Modules & Keyboard Shortcuts

| Module | Features | Shortcut |
| :--- | :--- | :--- |
| **QR Code Studio** | QR generation (URLs, Text, Wi-Fi, vCard), live contrast validation, center logos, export (PNG/SVG) | `⌘1` |
| **Smart Unit Converter** | Fast, offline conversion for practical categories, clipboard support, searchable history | `⌘2` |
| **Developer Tools** | JSON Formatter/Validator/Minifier, Base64/URL encoder/decoder | `⌘3` |
| **General** | Toggle sidebar visibility | `⌘\` |

## Privacy & Offline Guarantee

PocketKit is built with a strict 100% offline guarantee. All processing happens locally on-device. The application includes:
- **Zero** network requests.
- **Zero** analytics.
- **Zero** telemetry.

## Building & Running from Source

### Prerequisites
- macOS 15.6+
- Xcode 27+

### Steps
```bash
# Clone the repository
git clone https://github.com/OmarFaruk-000/PocketKit.git
cd PocketKit

# Open the project in Xcode
open PocketKit.xcodeproj
```
Then, build and run the application using `⌘R`.
