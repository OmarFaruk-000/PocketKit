//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI
import UniformTypeIdentifiers

struct QRCodeStudioView: View {
    @State private var viewModel = QRCodeViewModel()
    @State private var exportSize: CGFloat = 1024
    @State private var selectedInspectorTab: InspectorTab = .style
    @State private var showFeedback: Bool = false
    @State private var feedbackMessage: String = ""
    @State private var feedbackIsError: Bool = false
    @State private var feedbackDismissTask: Task<Void, Never>?

    @Environment(\.colorScheme) private var colorScheme

    private enum InspectorTab: String, CaseIterable, Identifiable {
        case style = "Style"
        case center = "Center"
        case caption = "Caption"

        var id: String { rawValue }
    }

    private let rightCardMaxWidth: CGFloat = 580

    var body: some View {
        GeometryReader { geometry in
            // Keep the two-column Studio Workspace side-by-side down to 680pt
            // (so 960x600 with the sidebar expanded stays two-column).
            if geometry.size.width < 680 {
                compactLayout(size: geometry.size)
            } else {
                wideLayout(size: geometry.size)
            }
        }
        .frame(minWidth: 680, minHeight: 540)
        .onDisappear {
            feedbackDismissTask?.cancel()
            feedbackDismissTask = nil
        }
    }

    // MARK: - Responsive Geometry Helpers

    /// Left column targets ~44–46% of detail width while ensuring the mode switcher
    /// and Sample button never crowd at 960x600 with the sidebar expanded.
    private func leftColumnWidth(for totalWidth: CGFloat) -> CGFloat {
        min(max(totalWidth * 0.455, 336), 640)
    }

    /// Computes a balanced square QR preview dimension that scales smoothly from
    /// 960x600 up to fullscreen without crowding the Studio Inspector below.
    private func previewImageSize(
        availableWidth: CGFloat,
        availableHeight: CGFloat,
        isCompactHeight: Bool
    ) -> CGFloat {
        let reservedVertical: CGFloat = isCompactHeight ? 390 : 424
        let maxByHeight = max(136, availableHeight - reservedVertical)
        let maxByWidth = max(136, min(availableWidth, rightCardMaxWidth) - 88)
        return min(300, min(maxByHeight, maxByWidth))
    }

    // MARK: - Wide Layout (2-Column Studio Workspace)

    private func wideLayout(size: CGSize) -> some View {
        let leftWidth = leftColumnWidth(for: size.width)
        let rightWidth = max(340, size.width - leftWidth - 1)
        let isCompactHeight = size.height < 680

        return HStack(spacing: 0) {
            // Left Column: Content & Export Workspace (~44–46% width)
            ScrollView(.vertical, showsIndicators: true) {
                leftWorkspaceContent(
                    columnWidth: leftWidth,
                    isCompactHeight: isCompactHeight
                )
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: leftWidth)
            .frame(maxHeight: .infinity)

            // Continuous full-height divider between the two workspace columns
            Divider()
                .frame(maxHeight: .infinity)

            // Right Column: Live Preview & Tabbed Studio Inspector (~54–56% width)
            rightWorkspaceColumn(
                columnWidth: rightWidth,
                availableHeight: size.height,
                isCompactHeight: isCompactHeight
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Compact Layout (Stacked Fallback < 680pt)

    private func compactLayout(size: CGSize) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 16) {
                leftWorkspaceContent(
                    columnWidth: size.width,
                    isCompactHeight: true
                )

                Divider()
                    .padding(.horizontal, 14)

                VStack(alignment: .center, spacing: 14) {
                    previewCard(
                        columnWidth: size.width,
                        availableHeight: size.height,
                        isCompactHeight: true,
                        fixedImageSize: 170
                    )

                    StudioInspectorCard(
                        viewModel: viewModel,
                        selectedTab: $selectedInspectorTab,
                        isCompactHeight: true
                    )
                    .frame(maxWidth: rightCardMaxWidth)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(feedbackOverlay)
    }

    // MARK: - Left Column: Content & Export Workspace

    private func leftWorkspaceContent(columnWidth: CGFloat, isCompactHeight: Bool) -> some View {
        let horizontalPadding: CGFloat = columnWidth >= 460 ? 20 : (columnWidth >= 370 ? 16 : 14)
        let topPadding: CGFloat = isCompactHeight ? 14 : 20
        let sectionSpacing: CGFloat = isCompactHeight ? 14 : 16

        return VStack(alignment: .leading, spacing: sectionSpacing) {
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
            .frame(maxWidth: .infinity, alignment: .leading)

            // Primary Card: Active Mode Input Form
            DynamicInputCard(viewModel: viewModel)

            // Secondary Card: Export Resolution Selector
            ExportResolutionCard(viewModel: viewModel, exportSize: $exportSize)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, topPadding)
        .padding(.bottom, topPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tabLabel(for type: QRType) -> String {
        switch type {
        case .urlText: return "URL / Text"
        case .wifi: return "Wi-Fi"
        case .vcard: return "Contact"
        }
    }

    // MARK: - Right Column: Live Preview & Tabbed Studio Inspector

    private func rightWorkspaceColumn(
        columnWidth: CGFloat,
        availableHeight: CGFloat,
        isCompactHeight: Bool
    ) -> some View {
        let horizontalPadding: CGFloat = columnWidth >= 480 ? 20 : 14
        let verticalPadding: CGFloat = isCompactHeight ? 14 : 20
        let cardSpacing: CGFloat = isCompactHeight ? 12 : 16

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .center, spacing: cardSpacing) {
                previewCard(
                    columnWidth: columnWidth,
                    availableHeight: availableHeight,
                    isCompactHeight: isCompactHeight,
                    fixedImageSize: nil
                )

                StudioInspectorCard(
                    viewModel: viewModel,
                    selectedTab: $selectedInspectorTab,
                    isCompactHeight: isCompactHeight
                )
                .frame(maxWidth: rightCardMaxWidth)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(feedbackOverlay)
    }

    // Live QR Preview Card: QR image, WCAG contrast badge, metadata pills, and export actions
    private func previewCard(
        columnWidth: CGFloat,
        availableHeight: CGFloat,
        isCompactHeight: Bool,
        fixedImageSize: CGFloat?
    ) -> some View {
        let imageSize = fixedImageSize ?? previewImageSize(
            availableWidth: columnWidth,
            availableHeight: availableHeight,
            isCompactHeight: isCompactHeight
        )
        let cardPadding: CGFloat = isCompactHeight ? 12 : 16
        let innerSpacing: CGFloat = isCompactHeight ? 10 : 12
        let useCrispNearestInterpolation = viewModel.moduleStyle == .sharp
            && viewModel.finderEyeStyle == .square
            && !viewModel.hasActiveCenterMark
            && !viewModel.hasActiveCaption

        return VStack(alignment: .center, spacing: innerSpacing) {
            if let qrImage = viewModel.qrImage {
                let imageAspectRatio: CGFloat = qrImage.size.height > 0
                    ? qrImage.size.width / qrImage.size.height
                    : 1.0
                let fittedWidth: CGFloat = imageAspectRatio >= 1.0 ? imageSize : imageSize * imageAspectRatio
                let fittedHeight: CGFloat = imageAspectRatio >= 1.0 ? imageSize / imageAspectRatio : imageSize

                ZStack {
                    if viewModel.isTransparentBackground {
                        TransparencyCheckerboardView()
                            .frame(width: fittedWidth, height: fittedHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                            )
                    }

                    Image(nsImage: qrImage)
                        .interpolation(useCrispNearestInterpolation ? .none : .high)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: fittedWidth, height: fittedHeight)
                        .clipShape(RoundedRectangle(cornerRadius: viewModel.isTransparentBackground ? 8 : 0))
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
                .frame(width: imageSize, height: imageSize)

                // Honest Vision-Verified Scan Status Badge
                HStack(spacing: 5) {
                    if viewModel.scanVerificationState == .verifying {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let symbolName = viewModel.scanStatusSymbolName {
                        Image(systemName: symbolName)
                            .font(.caption)
                    }

                    Text(viewModel.scanStatusDisplayText)
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, isCompactHeight ? 5 : 6)
                .background(Color(nsColor: .controlBackgroundColor))
                .foregroundColor(viewModel.scanStatusColor)
                .cornerRadius(6)
                .accessibilityLabel("QR scan verification status")
                .accessibilityValue(viewModel.scanStatusDisplayText)

                // Compact Metadata Pills (EC, resolution, payload bytes)
                ViewThatFits(in: .horizontal) {
                    metadataPillsRow(spacing: 8, horizontalPadding: 8)
                    metadataPillsRow(spacing: 6, horizontalPadding: 6)
                }
            } else {
                VStack(spacing: 12) {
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
                .frame(maxWidth: .infinity, minHeight: imageSize)
            }

            // Single-row Export Action Buttons
            ViewThatFits(in: .horizontal) {
                actionButtonsRow(spacing: isCompactHeight ? 8 : 10, controlSize: .regular)
                actionButtonsRow(spacing: 6, controlSize: .small)
            }
        }
        .padding(cardPadding)
        .frame(maxWidth: .infinity)
        .background(adaptiveCardBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
        .frame(maxWidth: rightCardMaxWidth)
    }

    private func metadataPillsRow(spacing: CGFloat, horizontalPadding: CGFloat) -> some View {
        HStack(spacing: spacing) {
            metadataPill(
                "EC: \(viewModel.correctionLevel.rawValue) • \(viewModel.correctionLevel.label.replacingOccurrences(of: " (", with: "").replacingOccurrences(of: ")", with: ""))",
                horizontalPadding: horizontalPadding
            )

            metadataPill(
                dimensionPillLabel,
                horizontalPadding: horizontalPadding
            )

            metadataPill(
                "\(viewModel.payload.utf8.count) bytes",
                horizontalPadding: horizontalPadding
            )
        }
    }

    private var dimensionPillLabel: String {
        if let size = viewModel.qrImage?.size {
            let width = Int(size.width.rounded())
            let height = Int(size.height.rounded())
            if width > 0, height > 0, width != height {
                return "\(width)×\(height) px"
            }
        }
        return "\(Int(viewModel.outputDimension)) px"
    }

    private func metadataPill(_ text: String, horizontalPadding: CGFloat) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 4)
            .background(adaptiveCardBackground)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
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
        VStack(spacing: 0) {
            if showFeedback {
                HStack(spacing: 7) {
                    Image(systemName: feedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(feedbackIsError ? Color.orange : Color.green)

                    Text(feedbackMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.96))
                )
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.32), radius: 10, x: 0, y: 4)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(10)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(feedbackMessage)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 12)
        .zIndex(10)
        .allowsHitTesting(false)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: showFeedback)
    }

    private func showFeedback(message: String, isError: Bool) {
        feedbackDismissTask?.cancel()
        feedbackMessage = message
        feedbackIsError = isError
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            showFeedback = true
        }
        feedbackDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                showFeedback = false
            }
            feedbackDismissTask = nil
        }
    }

    // MARK: - Studio Inspector Card (Compact Tabbed Panel)

    private struct StudioInspectorCard: View {
        @Bindable var viewModel: QRCodeViewModel
        @Binding var selectedTab: InspectorTab
        let isCompactHeight: Bool

        @Environment(\.colorScheme) private var colorScheme

        private var adaptiveBorderColor: Color {
            colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.20)
        }

        private var adaptiveCardBackground: Color {
            colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
        }

        var body: some View {
            VStack(alignment: .leading, spacing: isCompactHeight ? 10 : 12) {
                // Inspector Header + Native Liquid Glass Tab Switcher
                HStack(alignment: .center, spacing: 8) {
                    Text("Studio Inspector")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 4)

                    LiquidGlassSegmentedControl(
                        selection: $selectedTab,
                        items: InspectorTab.allCases,
                        controlSize: .regular,
                        label: { $0.rawValue }
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Studio Inspector Tab")
                }

                Divider()

                // Tab Body
                switch selectedTab {
                case .style:
                    styleTabContent
                case .center:
                    centerTabContent
                case .caption:
                    captionTabContent
                }
            }
            .padding(isCompactHeight ? 12 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(adaptiveCardBackground)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(adaptiveBorderColor, lineWidth: 1)
            )
        }

        private var styleTabContent: some View {
            VStack(alignment: .leading, spacing: isCompactHeight ? 10 : 12) {
                // Foreground / Swap / Background Controls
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
                    .disabled(viewModel.isTransparentBackground)
                    .accessibilityLabel("Swap foreground and background colors")

                    Spacer(minLength: 4)

                    ColorPicker("Background", selection: $viewModel.backgroundColor)
                        .lineLimit(1)
                        .disabled(viewModel.isTransparentBackground)
                        .opacity(viewModel.isTransparentBackground ? 0.45 : 1.0)
                        .help(viewModel.isTransparentBackground ? "Disabled while Transparent Background is enabled" : "")
                        .accessibilityLabel("QR code background color")
                }

                // 4 Color Presets (Compact 2x2 Grid)
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 6
                ) {
                    ForEach(QRPreset.presets) { preset in
                        Button {
                            viewModel.foregroundColor = preset.foreground
                            viewModel.backgroundColor = preset.background
                        } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(preset.foreground)
                                    .frame(width: 14, height: 14)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                                    )

                                Text(preset.name)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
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

                // Compact Surface & Gradient Toggles
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        transparentBackgroundToggle
                        Spacer(minLength: 4)
                        foregroundGradientToggle
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        transparentBackgroundToggle
                        foregroundGradientToggle
                    }
                }

                // Conditional Gradient Controls (only shown when Foreground Gradient is ON)
                if viewModel.useGradient {
                    HStack(spacing: 10) {
                        ColorPicker("End Color", selection: $viewModel.gradientEndColor)
                            .lineLimit(1)
                            .accessibilityLabel("Gradient end color")

                        Spacer(minLength: 6)

                        HStack(spacing: 6) {
                            Text("Direction")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)

                            Picker("Direction", selection: $viewModel.gradientDirection) {
                                ForEach(QRGradientDirection.allCases) { direction in
                                    Text(direction.label).tag(direction)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 98)
                            .accessibilityLabel("Gradient direction")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(adaptiveBorderColor.opacity(0.65), lineWidth: 1)
                    )
                }

                // Compact 2-Column Shape Selectors (Modules & Eyes)
                ViewThatFits(in: .horizontal) {
                    shapeSelectorsRow(layout: .tabsRegular)
                    shapeSelectorsRow(layout: .tabsSmall)
                    shapeSelectorsRow(layout: .menu)
                }

                // Quiet Zone (Margin) & Error Correction (Compact 2-Column Row)
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Quiet Zone (Margin): \(viewModel.margin, specifier: "%.0f")")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Slider(value: $viewModel.margin, in: 0...8, step: 1)
                            .controlSize(.small)
                            .accessibilityLabel("Quiet zone margin")
                            .accessibilityValue("\(viewModel.margin, specifier: "%.0f") modules")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Error Correction")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Picker("", selection: $viewModel.correctionLevel) {
                            ForEach(QRCorrectionLevel.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .disabled(viewModel.isErrorCorrectionLocked)
                        .help(viewModel.isErrorCorrectionLocked ? "Auto-boosted to High (30%) while center mark is active" : "")
                        .accessibilityLabel("Error correction level")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }

        private var transparentBackgroundToggle: some View {
            Toggle("Transparent Background", isOn: $viewModel.isTransparentBackground)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .font(.caption)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Transparent background")
        }

        private var foregroundGradientToggle: some View {
            Toggle("Foreground Gradient", isOn: $viewModel.useGradient)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .font(.caption)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Foreground gradient")
        }

        private enum ShapeSelectorLayout {
            case tabsRegular
            case tabsSmall
            case menu
        }

        @ViewBuilder
        private func shapeSelectorsRow(layout: ShapeSelectorLayout) -> some View {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Modules")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    switch layout {
                    case .tabsRegular:
                        LiquidGlassSegmentedControl(
                            selection: $viewModel.moduleStyle,
                            items: QRModuleStyle.allCases,
                            controlSize: .regular,
                            label: { $0.label }
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Module style")

                    case .tabsSmall:
                        LiquidGlassSegmentedControl(
                            selection: $viewModel.moduleStyle,
                            items: QRModuleStyle.allCases,
                            controlSize: .small,
                            label: { $0.label }
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Module style")

                    case .menu:
                        Picker("Modules", selection: $viewModel.moduleStyle) {
                            ForEach(QRModuleStyle.allCases) { style in
                                Text(style.label).tag(style)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .controlSize(.small)
                        .accessibilityLabel("Module style")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Eyes")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    switch layout {
                    case .tabsRegular:
                        LiquidGlassSegmentedControl(
                            selection: $viewModel.finderEyeStyle,
                            items: QRFinderEyeStyle.allCases,
                            controlSize: .regular,
                            label: { $0.label }
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Finder eye style")

                    case .tabsSmall:
                        LiquidGlassSegmentedControl(
                            selection: $viewModel.finderEyeStyle,
                            items: QRFinderEyeStyle.allCases,
                            controlSize: .small,
                            label: { $0.label }
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Finder eye style")

                    case .menu:
                        Picker("Eyes", selection: $viewModel.finderEyeStyle) {
                            ForEach(QRFinderEyeStyle.allCases) { style in
                                Text(style.label).tag(style)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .controlSize(.small)
                        .accessibilityLabel("Finder eye style")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        // MARK: - Center Tab Content (SF Symbols, Custom Image, Backing, Scale, Auto-Boost)

        private var centerTabContent: some View {
            VStack(alignment: .leading, spacing: isCompactHeight ? 9 : 11) {
                // Top Center Mark Type Selector: None | Symbol | Image
                LiquidGlassSegmentedControl(
                    selection: $viewModel.centerMarkType,
                    items: QRCenterMarkType.allCases,
                    controlSize: .regular,
                    label: { $0.label }
                )
                .accessibilityLabel("Center mark type")

                switch viewModel.centerMarkType {
                case .none:
                    Text("Add a native SF Symbol or custom image emblem to the center of this QR code.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                case .symbol:
                    centerSymbolGrid
                    Divider()
                    centerMarkOptionsSection

                case .image:
                    centerImagePickerSection
                    Divider()
                    centerMarkOptionsSection
                }
            }
        }

        private var centerSymbolGrid: some View {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)

            return LazyVGrid(columns: columns, spacing: 6) {
                ForEach(QRCenterSymbolPreset.allCases) { preset in
                    let isSelected = viewModel.centerSymbolPreset == preset
                    Button {
                        viewModel.centerSymbolPreset = preset
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: preset.symbolName)
                                .font(.system(size: 14, weight: .semibold))
                                .frame(height: 16)

                            Text(preset.label)
                                .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 2)
                        .background(isSelected ? Color.accentColor.opacity(0.16) : adaptiveCardBackground)
                        .foregroundColor(isSelected ? .accentColor : .primary)
                        .cornerRadius(7)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(
                                    isSelected ? Color.accentColor : adaptiveBorderColor,
                                    lineWidth: isSelected ? 1.25 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .help(preset.label)
                    .accessibilityLabel("\(preset.label) symbol")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }

        @ViewBuilder
        private var centerImagePickerSection: some View {
            if let logoImage = viewModel.logoImage {
                HStack(alignment: .center, spacing: 12) {
                    Image(nsImage: logoImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .padding(4)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )
                        .accessibilityLabel("Selected logo preview")

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("Logo")
                                .font(.subheadline.weight(.medium))
                            Text("Selected")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        HStack(spacing: 8) {
                            Button("Choose Logo...") { viewModel.selectLogo() }
                                .controlSize(.small)
                                .fixedSize(horizontal: true, vertical: false)
                                .accessibilityLabel("Change logo image")

                            Button("Remove") { viewModel.removeLogo() }
                                .controlSize(.small)
                                .fixedSize(horizontal: true, vertical: false)
                                .accessibilityLabel("Remove logo")
                        }
                    }

                    Spacer(minLength: 0)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Logo")
                            .font(.subheadline.weight(.medium))
                        Text("Add a PNG or JPEG center emblem")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Spacer(minLength: 8)

                    Button("Choose Logo...") { viewModel.selectLogo() }
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Choose logo image")
                }
            }
        }

        private var centerMarkOptionsSection: some View {
            let scalePercentage = Int((viewModel.centerScale * 100).rounded())

            return VStack(alignment: .leading, spacing: isCompactHeight ? 8 : 10) {
                // Backing Shape Selector: None | Circle | Rounded
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 10) {
                        Text("Backing")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        backingShapeControl
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Backing")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        backingShapeControl
                    }
                }

                // Safe Size Slider (12% to 26%)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Size")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        Text("\(scalePercentage)%")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                    }

                    Slider(
                        value: $viewModel.centerScale,
                        in: QRStyleOptions.centerScaleRange,
                        step: 0.01
                    )
                    .controlSize(.small)
                    .accessibilityLabel("Center mark size")
                    .accessibilityValue("\(scalePercentage) percent")
                }

                // Auto-Boost Error Correction Toggle + Status Caption
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Auto-Boost EC (High 30%)", isOn: $viewModel.autoBoostErrorCorrectionForCenterMark)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.caption)
                        .accessibilityLabel("Auto-boost error correction to high")

                    Text(autoBoostStatusCaption)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        private var backingShapeControl: some View {
            LiquidGlassSegmentedControl(
                selection: $viewModel.centerBackingShape,
                items: QRCenterBackingShape.allCases,
                controlSize: .regular,
                label: { $0.label }
            )
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Center mark backing shape")
        }

        private var autoBoostStatusCaption: String {
            if viewModel.autoBoostErrorCorrectionForCenterMark {
                if viewModel.isErrorCorrectionLocked {
                    return "Error Correction locked to High (30%) for reliable scanning."
                } else {
                    return "Automatically boosts Error Correction to High (30%) once an image is selected."
                }
            } else {
                return "Manual Error Correction active (\(viewModel.correctionLevel.label))."
            }
        }

        // MARK: - Caption Tab Content (Label Text, Position, Typeface, Weight, Size)

        private var captionTabContent: some View {
            let isCaptionActive = viewModel.hasActiveCaption
            let captionPointSize = Int((viewModel.outputDimension * viewModel.captionSize).rounded())
            let isAtCharacterLimit = viewModel.captionText.count >= QRCodeViewModel.maxCaptionLength

            return VStack(alignment: .leading, spacing: isCompactHeight ? 9 : 11) {
                // Label Text Input + Character Counter + Inline Clear Button
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Label Text")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        Text("\(viewModel.captionText.count)/\(QRCodeViewModel.maxCaptionLength)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundColor(isAtCharacterLimit ? .orange : .secondary)
                    }

                    HStack(spacing: 6) {
                        TextField("Optional label (e.g., Scan to Connect)", text: $viewModel.captionText)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.regular)
                            .accessibilityLabel("QR code caption text")

                        if !viewModel.captionText.isEmpty {
                            Button("Clear") {
                                viewModel.clearCaption()
                            }
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("Clear caption text")
                        }
                    }
                }

                Divider()

                // Caption Formatting Controls (softly dimmed when caption text is empty)
                VStack(alignment: .leading, spacing: isCompactHeight ? 9 : 11) {
                    // Position: Bottom | Top
                    HStack(alignment: .center, spacing: 10) {
                        Text("Position")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        LiquidGlassSegmentedControl(
                            selection: $viewModel.captionPosition,
                            items: QRCaptionPosition.allCases,
                            controlSize: .regular,
                            label: { $0.label }
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Caption position")
                    }

                    // Typeface & Weight (Clean 2-Column Picker Row)
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Font")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)

                            Picker("Font", selection: $viewModel.captionFontStyle) {
                                ForEach(QRCaptionFontStyle.allCases) { style in
                                    Text(style.label).tag(style)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.small)
                            .accessibilityLabel("Caption font style")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Weight")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)

                            Picker("Weight", selection: $viewModel.captionWeight) {
                                ForEach(QRCaptionWeight.allCases) { weight in
                                    Text(weight.label).tag(weight)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.small)
                            .accessibilityLabel("Caption font weight")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Proportional Size Slider (Small to Large)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Size")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Spacer()

                            Text("\(captionPointSize) pt")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(.secondary)
                        }

                        HStack(spacing: 8) {
                            Text("Small")
                                .font(.caption2)
                                .foregroundColor(.secondary)

                            Slider(
                                value: $viewModel.captionSize,
                                in: QRStyleOptions.captionSizeRange
                            )
                            .controlSize(.small)
                            .accessibilityLabel("Caption size")
                            .accessibilityValue("\(captionPointSize) points")

                            Text("Large")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .disabled(!isCaptionActive)
                .opacity(isCaptionActive ? 1.0 : 0.45)
            }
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
                VStack(spacing: 10) {
                    TextEditor(text: $viewModel.inputText)
                        .frame(height: 124)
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
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("Hidden network")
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
                .padding(.horizontal, 14)
            }
        }
        .padding(.vertical, 14)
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

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach([512, 1024, 2048, 4096], id: \.self) { size in
                    let isSelected = Int(viewModel.outputDimension) == size
                    Button {
                        exportSize = CGFloat(size)
                        viewModel.outputDimension = CGFloat(size)
                        viewModel.generateQRCode()
                    } label: {
                        Text("\(size) px")
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(isSelected ? Color.accentColor.opacity(0.16) : adaptiveCardBackground)
                            .foregroundColor(isSelected ? .accentColor : .primary)
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(isSelected ? Color.accentColor : adaptiveBorderColor, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set export resolution to \(size) pixels")
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.vertical, 14)
        .background(adaptiveCardBackground)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }
}

// MARK: - Adaptive Transparency Checkerboard

private struct TransparencyCheckerboardView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let tileSize: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            let lightTile = colorScheme == .light ? Color(white: 0.96) : Color(white: 0.22)
            let darkTile = colorScheme == .light ? Color(white: 0.86) : Color(white: 0.16)

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(lightTile))

            let columns = Int(ceil(size.width / tileSize))
            let rows = Int(ceil(size.height / tileSize))

            var darkPath = Path()
            for row in 0..<rows {
                for col in 0..<columns where (row + col).isMultiple(of: 2) {
                    let rect = CGRect(
                        x: CGFloat(col) * tileSize,
                        y: CGFloat(row) * tileSize,
                        width: tileSize,
                        height: tileSize
                    )
                    darkPath.addRect(rect)
                }
            }
            context.fill(darkPath, with: .color(darkTile))
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    QRCodeStudioView()
        .frame(width: 960, height: 600)
}
