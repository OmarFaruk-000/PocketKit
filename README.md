# PocketKit — Native, Zero-Dependency macOS Utility Suite

PocketKit is an active native macOS project built and run from source via Xcode, targeting macOS 14.0+ using Swift and SwiftUI. It is designed to be 100% offline and relies on zero third-party dependencies.

## Overview & Design Philosophy

PocketKit is a collection of essential developer and productivity utilities built purely with native Apple frameworks (SwiftUI, AppKit, CoreImage).

Our design philosophy prioritizes:
- **Native Performance:** Built using SwiftUI and AppKit to ensure a fluid, responsive experience.
- **Zero Dependencies:** No third-party packages are used, ensuring maximum privacy, security, and project longevity.
- **Adaptive UI:** Features a custom sidebar navigation and a system accent-color adaptive interface that respects macOS appearance settings.

## Core Modules

PocketKit currently implements the following core utilities:

- **QR Code Studio:** Generate QR codes for URLs, text, Wi-Fi networks, and contacts (vCard). Customize foreground and background colors with live WCAG contrast validation, add custom center logos, adjust quiet zones, and export in high-resolution PNG or SVG formats.
- **Smart Unit Converter:** Fast, offline conversion across practical measurement categories with quick copy-to-clipboard functionality and a searchable conversion history.
- **Developer Tools:** A suite of utilities including a line-numbered, syntax-highlighted JSON Formatter, Validator, and Minifier, alongside Base64 and URL encoder/decoder tools.

## Keyboard Shortcuts & Navigation

- **Switch Modules:** `⌘1` (QR Code), `⌘2` (Unit Converter), `⌘3` (Developer Tools)
- **Toggle Sidebar:** `⌘\`

## Project Architecture

PocketKit follows a modular architecture to separate UI logic from business functionality:

- `Models/`: Data structures representing tool-specific models.
- `Services/`: Offline processing services (e.g., QR generation, unit conversion logic, developer tool processing).
- `ViewModels/`: Bridge between the data models and the UI components.
- `Views/`: SwiftUI views defining the user interface.
- `Components/`: Reusable UI elements.

## Privacy & Offline Guarantee

PocketKit is built with a strict 100% offline guarantee. All processing happens locally on-device. The application includes:
- Zero network requests.
- Zero analytics.
- Zero telemetry.

## Building & Running from Source

### Prerequisites
- macOS 14.0+
- Xcode 15+

### Steps
1. Clone this repository to your local machine.
2. Open the `PocketKit.xcodeproj` file in Xcode.
3. Select your build scheme.
4. Run the application using `⌘R`.
