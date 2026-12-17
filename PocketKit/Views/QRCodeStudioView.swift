//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI
import UniformTypeIdentifiers

struct QRCodeStudioView: View {
    @State private var viewModel = QRCodeViewModel()
    @State private var exportSize: CGFloat = 1024
    @State private var showFeedback: Bool = false
    @State private var feedbackMessage: String = ""
    @State private var feedbackIsError: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            // Width tiers drive preview sizing and compact/wide column padding;
            // the 680pt two-pane vs. stacked breakpoint keeps both panes side-by-side
            // even at the 960x600 window minimum with the sidebar open (~740pt detail).
            let tier = previewTier(for: geometry.size.width)

            if tier == .compact {
                // Compact vertical layout
                compactLayout(tier: tier)
            } else {
                // Wide horizontal layout
                wideLayout(tier: tier)
            }
        }
        .frame(minWidth: 680, minHeight: 540)
    }

    // MARK: - Preview Width Tiers

    /// QR preview sizing tier. `<680` matches the existing stacked breakpoint;
    /// `>=860` is Expanded (large card/image), `680...860` is Medium.
    private enum PreviewTier: Equatable {
        case compact
        case medium
        case expanded

        var imageSize: CGFloat {
            switch self {
            case .compact: return 170
            case .medium: return 210
            case .expanded: return 300
            }
        }

        var cardMaxWidth: CGFloat {
            switch self {
            case .compact, .medium: return 420
            case .expanded: return 580
            }
        }
    }

    private func previewTier(for width: CGFloat) -> PreviewTier {
        if width >= 860 { return .expanded }
        if width >= 680 { return .medium }
        return .compact
    }

    // MARK: - Wide Layout (Horizontal Split)
    private func wideLayout(tier: PreviewTier) -> some View {
        HStack(spacing: 0) {
            // Left Configuration Column
            configurationColumn(tier: tier)
                .frame(minWidth: 356, idealWidth: 380, maxWidth: 440)

            // Continuous full-height divider: stretches edge-to-edge with
            // no floating/broken segments between the two panes.
            Divider()
                .frame(maxHeight: .infinity)

            // Right Live Preview Canvas
            previewColumn(tier: tier)
                .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Compact Layout (Vertical Stack)
    private func compactLayout(tier: PreviewTier) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                configurationColumn(tier: tier)
                    .frame(maxWidth: .infinity)

                Divider()
                    .padding(.horizontal, 12)

                previewColumn(tier: tier)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 16)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Configuration Column (Shared)
    private func configurationColumn(tier: PreviewTier) -> some View {
        let horizontalPadding: CGFloat = tier == .expanded ? 24 : 16
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Mode Switcher + Sample (single row, top-aligned)
                HStack(alignment: .center, spacing: 8) {
                    LiquidGlassSegmentedControl(
                        selection: $viewModel.selectedType,
                        items: QRType.allCases,
                        controlSize: .regular,
                        label: { tabLabel(for: $0) }
                    )
                    .accessibilityLabel("QR Code Type")

                    Button("Sample") {
                        viewModel.applySample()
                    }
                    .controlSize(.regular)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .accessibilityLabel("Load sample data")
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.top, 16)
                .frame(maxWidth: .infinity, alignment: .leading)

                // Dynamic Input Card
                DynamicInputCard(viewModel: viewModel)
                    .padding(.horizontal, horizontalPadding)

                // Appearance Card
                AppearanceCard(viewModel: viewModel)
                    .padding(.horizontal, horizontalPadding)

                // Export Resolution Card
                ExportResolutionCard(viewModel: viewModel, exportSize: $exportSize)
                    .padding(.horizontal, horizontalPadding)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tabLabel(for type: QRType) -> String {
        switch type {
        case .urlText: return "URL / Text"
        case .wifi: return "Wi-Fi"
        case .vcard: return "Contact"
        }
    }

    // MARK: - Preview Column (Shared)
    private func previewColumn(tier: PreviewTier) -> some View {
        // Top-aligned: starts flush with the left column's top padding with
        // no floating top Spacer; the only flexible space is at the bottom.
        // Expanded gets 24pt outer padding; medium uses 12pt so action buttons
        // keep ample breathing room at 960pt with the sidebar open.
        let outerPadding: CGFloat = tier == .expanded ? 24 : 12
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .center, spacing: 16) {
                previewCard(tier: tier)
            }
            .padding(.top, outerPadding)
            .padding(.bottom, outerPadding)
            .padding(.horizontal, outerPadding)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(feedbackOverlay)
    }

    // Single clean preview card: QR image, WCAG contrast badge directly
    // beneath it, live spec strip, and the three actions in one row.
    private func previewCard(tier: PreviewTier) -> some View {
        VStack(alignment: .center, spacing: 16) {
            if let qrImage = viewModel.qrImage {
                ZStack {
                    Image(nsImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: tier.imageSize, height: tier.imageSize)
                        .accessibilityLabel("QR Code preview")
                        .accessibilityValue("QR Code generated with \(viewModel.selectedType.rawValue) type")

                    if viewModel.isGenerating {
                        ProgressView()
                            .controlSize(.large)
                            .frame(width: 60, height: 60)
                            .background(Color(nsColor: .controlBackgroundColor).opacity(0.9))
                            .cornerRadius(10)
                            .accessibilityLabel("Generating QR code")
                    }
                }

                Text(viewModel.contrastMessage)
                    .font(.caption)
                    .padding(8)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .foregroundColor(viewModel.contrastColor)
                    .cornerRadius(6)

                // Live QR Spec Strip
                HStack(spacing: tier == .expanded ? 8 : 6) {
                    Text("EC: \(viewModel.correctionLevel.rawValue) • \(viewModel.correctionLevel.label.replacingOccurrences(of: " (", with: "").replacingOccurrences(of: ")", with: ""))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(adaptiveCardBackground)
                        .cornerRadius(6)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(adaptiveBorderColor, lineWidth: 1))

                    Text("\(Int(viewModel.outputDimension)) px")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(adaptiveCardBackground)
                        .cornerRadius(6)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(adaptiveBorderColor, lineWidth: 1))

                    Text("\(viewModel.payload.utf8.count) bytes")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(adaptiveCardBackground)
                        .cornerRadius(6)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(adaptiveBorderColor, lineWidth: 1))
                }
            } else {
                VStack(spacing: 16) {
                    if viewModel.isGenerating {
                        ProgressView()
                            .controlSize(.large)
                            .frame(width: 60, height: 60)
                            .background(Color(nsColor: .controlBackgroundColor).opacity(0.9))
                            .cornerRadius(10)
                            .accessibilityLabel("Generating QR code")
                    } else {
                        Text("Enter details to generate live QR")
                            .foregroundColor(.secondary)
                    }
                    if let message = viewModel.validationMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundColor(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            }

            // Action Buttons — one clean, evenly aligned row inside the card,
            // stepping down to `.small` only if narrowed by a max-width sidebar.
            ViewThatFits(in: .horizontal) {
                actionButtonsRow(spacing: tier == .expanded ? 12 : 8, controlSize: .regular)
                actionButtonsRow(spacing: 6, controlSize: .small)
            }
        }
        .padding(tier == .expanded ? 16 : 14)
        .frame(maxWidth: tier.cardMaxWidth)
        .background(adaptiveCardBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }

    private func actionButtonsRow(spacing: CGFloat, controlSize: ControlSize) -> some View {
        HStack(spacing: spacing) {
            Button("Copy Image") {
                let success = viewModel.copyToClipboard()
                showFeedback(message: success ? "Copied to clipboard" : "Failed to copy", isError: !success)
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Copy QR code image to clipboard")

            Button("Save PNG...") {
                Task {
                    let success = await viewModel.exportPNG()
                    await MainActor.run {
                        showFeedback(message: success ? "Saved as PNG" : "Save cancelled or failed", isError: !success)
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Save QR code as PNG")

            Button("Save SVG...") {
                Task {
                    let success = await viewModel.exportSVG()
                    await MainActor.run {
                        showFeedback(message: success ? "Saved as SVG" : "Save cancelled or failed", isError: !success)
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Save QR code as SVG")
        }
        .controlSize(controlSize)
    }

    // MARK: - Computed Properties for Adaptive Colors
    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.20)
    }

    private var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    private var feedbackOverlay: some View {
        VStack {
            if showFeedback {
                Text(feedbackMessage)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(feedbackIsError ? Color.red.opacity(0.9) : adaptiveCardBackground)
                    .foregroundColor(feedbackIsError ? .white : .primary)
                    .cornerRadius(8)
                    .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
            Spacer()
        }
        .padding(.top, 20)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: showFeedback)
    }

    private func showFeedback(message: String, isError: Bool) {
        feedbackMessage = message
        feedbackIsError = isError
        withAnimation { showFeedback = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation { showFeedback = false }
        }
    }
}

// MARK: - Dynamic Input Card
private struct DynamicInputCard: View {
    @Bindable var viewModel: QRCodeViewModel

    @Environment(\.colorScheme) private var colorScheme

    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.20)
    }

    private var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Content")
                .font(.headline)
                .padding(.horizontal, 14)

            switch viewModel.selectedType {
            case .urlText:
                VStack(spacing: 8) {
                    TextEditor(text: $viewModel.inputText)
                        .frame(height: 96)
                        .textFieldStyle(.plain)
                        .padding(8)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )
                        .accessibilityLabel("QR Code content input")

                    HStack {
                        Button("Clear") { viewModel.inputText = "" }
                            .accessibilityLabel("Clear input")
                        Spacer()
                        Button("Paste") {
                            if let clipboard = NSPasteboard.general.string(forType: .string) {
                                viewModel.inputText = clipboard
                            }
                        }
                        .accessibilityLabel("Paste from clipboard")
                    }
                }
                .padding(.horizontal, 14)

            case .wifi:
                VStack(spacing: 10) {
                    TextField("Network Name (SSID)", text: $viewModel.wifiSSID)
                        .accessibilityLabel("WiFi network name")
                    SecureField("Password", text: $viewModel.wifiPassword)
                        .accessibilityLabel("WiFi password")
                    Picker("Security", selection: $viewModel.wifiEncryption) {
                        ForEach(QRType.wifi.encryptionOptions, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityLabel("WiFi encryption type")
                    Toggle("Hidden Network", isOn: $viewModel.wifiIsHidden)
                        .accessibilityLabel("Hidden network")
                        .padding(.bottom, 12)
                }
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 14)

            case .vcard:
                VStack(spacing: 8) {
                    TextField("Full Name", text: $viewModel.contactName)
                        .accessibilityLabel("Contact full name")
                    TextField("Organization", text: $viewModel.contactOrganization)
                        .accessibilityLabel("Contact organization")
                    TextField("Title", text: $viewModel.contactTitle)
                        .accessibilityLabel("Contact title")
                    TextField("Phone", text: $viewModel.contactPhone)
                        .accessibilityLabel("Contact phone")
                    TextField("Email", text: $viewModel.contactEmail)
                        .accessibilityLabel("Contact email")
                    TextField("Website", text: $viewModel.contactWebsite)
                        .accessibilityLabel("Contact website")
                    TextField("Address", text: $viewModel.contactAddress)
                        .accessibilityLabel("Contact address")
                }
                .textFieldStyle(.roundedBorder)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                )
                .padding(.horizontal, 14)
            }
        }
        .padding(.vertical, 12)
        .background(adaptiveCardBackground)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }
}

// MARK: - Appearance Card
private struct AppearanceCard: View {
    @Bindable var viewModel: QRCodeViewModel

    @Environment(\.colorScheme) private var colorScheme

    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.20)
    }

    private var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Appearance & Branding")
                .font(.headline)
                .padding(.horizontal, 14)

            HStack(spacing: 6) {
                ColorPicker("Foreground", selection: $viewModel.foregroundColor)
                    .lineLimit(1)
                    .accessibilityLabel("QR code foreground color")
                Spacer(minLength: 4)
                Button("Swap") {
                    viewModel.swapColors()
                }
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Swap foreground and background colors")
                Spacer(minLength: 4)
                ColorPicker("Background", selection: $viewModel.backgroundColor)
                    .lineLimit(1)
                    .accessibilityLabel("QR code background color")
            }
            .padding(.horizontal, 14)

            // Color Presets (2x2 Grid)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(QRPreset.presets) { preset in
                    Button(action: {
                        viewModel.foregroundColor = preset.foreground
                        viewModel.backgroundColor = preset.background
                    }) {
                        HStack {
                            Rectangle().fill(preset.foreground).frame(width: 16, height: 16)
                            Text(preset.name).font(.caption).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(adaptiveCardBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Apply \(preset.name) color preset")
                }
            }
            .padding(.horizontal, 14)

            // Quiet Zone
            VStack(alignment: .leading) {
                Text("Quiet Zone (Margin): \(viewModel.margin, specifier: "%.0f")")
                    .font(.caption)
                Slider(value: $viewModel.margin, in: 0...4, step: 1)
                    .accessibilityLabel("Quiet zone margin")
                    .accessibilityValue("\(viewModel.margin, specifier: "%.0f") modules")
            }
            .padding(.horizontal, 14)

            // Logo
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Logo")
                    Spacer(minLength: 4)
                    if viewModel.logo != nil {
                        Text("Selected").font(.caption).foregroundColor(.secondary)
                        Button("Choose Logo...") { viewModel.selectLogo() }
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("Change logo image")
                        Button("Remove Logo") { viewModel.removeLogo() }
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("Remove logo")
                    } else {
                        Button("Choose Logo...") { viewModel.selectLogo() }
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("Choose logo image")
                    }
                }
                if viewModel.logo != nil {
                    Text("Error correction locked to High (30%) while logo is active")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 14)

            // Correction Level
            VStack(alignment: .leading) {
                Text("Error Correction")
                    .font(.caption)
                Picker("", selection: $viewModel.correctionLevel) {
                    ForEach(QRCorrectionLevel.allCases) { Text($0.label).tag($0) }
                }
                .disabled(viewModel.logo != nil)
                .accessibilityLabel("Error correction level")
            }
            .padding(.horizontal, 14)
        }
        .padding(.vertical, 12)
        .background(adaptiveCardBackground)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }
}

// MARK: - Export Resolution Card
private struct ExportResolutionCard: View {
    @Bindable var viewModel: QRCodeViewModel
    @Binding var exportSize: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.20)
    }

    private var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export Resolution")
                .font(.headline)
                .padding(.horizontal, 14)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach([512, 1024, 2048, 4096], id: \.self) { size in
                    Button("\(size) px") {
                        exportSize = CGFloat(size)
                        viewModel.outputDimension = CGFloat(size)
                        viewModel.generateQRCode()
                    }
                    .controlSize(.regular)
                    .accessibilityLabel("Set export resolution to \(size) pixels")
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.vertical, 12)
        .background(adaptiveCardBackground)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }
}

#Preview {
    QRCodeStudioView()
        .frame(width: 900, height: 600)
}
