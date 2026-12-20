//
//  View+Extensions.swift
//  PocketKit
//

import SwiftUI

// MARK: - Centralized App-Wide Typography Scale

/// Standardized macOS typography tokens shared across all PocketKit workspaces.
/// Pure `SwiftUI.Font` definitions with zero view-layer dependencies so both the
/// app target and `PocketKitCore` SwiftPM tests compile cleanly.
enum PocketTypography {
    /// Card & sheet headers (`Social`, `Inspector`, `Export Resolution`, `Batch QR Export`, template & tool titles).
    static let cardTitle: Font = .system(size: 15, weight: .semibold)
    /// Sub-section headers (`My Presets`, `Quick Brand Kit`, form group headers).
    static let sectionTitle: Font = .system(size: 13.5, weight: .semibold)
    /// Form & Inspector labels (`Foreground`, `Background`, `Modules`, `Eyes`, `Quiet Zone`, `Error Correction`, input field labels).
    static let fieldLabel: Font = .system(size: 12.5, weight: .medium)
    /// Text fields, pickers, standard body copy, sidebar items.
    static let control: Font = .system(size: 13, weight: .regular)
    /// Action buttons, preset tiles, resolution buttons, Quick Brand Kit buttons.
    static let controlMedium: Font = .system(size: 13, weight: .medium)
    /// Secondary hints, compatibility strips, History privacy notice.
    static let helper: Font = .system(size: 11.5, weight: .regular)
    /// Status badge, secondary metadata, tabular counters.
    static let meta: Font = .system(size: 11.5, weight: .medium)
    /// Monospaced metadata pills (`EC: M`, `1024 px`, `32 bytes`), generated link preview, tabular counters.
    static let monoMeta: Font = .system(size: 11.5, weight: .medium, design: .monospaced)
    /// Monospaced batch editor & raw payload inspector body.
    static let monoControl: Font = .system(size: 12.5, weight: .regular, design: .monospaced)
}

extension View {
    func macOSCardStyle() -> some View {
        self
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }

    func elevatedCardStyle() -> some View {
        self
            .padding()
            .background(.regularMaterial)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

struct CopyButton: View {
    let textToCopy: String?
    let imageToCopy: NSImage?
    var label: String = "Copy"

    @State private var copied: Bool = false

    var body: some View {
        Button(action: {
            if let image = imageToCopy {
                PasteboardHelper.copy(image: image)
            } else if let text = textToCopy {
                PasteboardHelper.copy(text: text)
            }
            withAnimation(.spring()) {
                copied = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation(.spring()) {
                    copied = false
                }
            }
        }) {
            HStack(spacing: 6) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .foregroundColor(copied ? .green : .primary)
                Text(copied ? "Copied!" : label)
                    .font(PocketTypography.controlMedium)
                    .foregroundColor(copied ? .green : .primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(textToCopy == nil && imageToCopy == nil)
    }
}
