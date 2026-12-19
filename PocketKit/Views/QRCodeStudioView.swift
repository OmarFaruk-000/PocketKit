//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Focused Scene Menu Bar Command Target

/// Stable scene-level reference target published via `.focusedSceneValue` while
/// `QRCodeStudioView` is active. Keeping object identity (`===`) constant across
/// view updates prevents macOS `Edit` menu re-diffing and flickering while open.
@Observable
@MainActor
final class QRStudioCommandTarget: Equatable {
    var viewModel: QRCodeViewModel?

    nonisolated static func == (lhs: QRStudioCommandTarget, rhs: QRStudioCommandTarget) -> Bool {
        lhs === rhs
    }

    var canExportOrPrint: Bool {
        guard let viewModel else { return false }
        return viewModel.qrImage != nil && viewModel.isPayloadValid
    }

    var canResetVisualStyle: Bool {
        viewModel?.canResetVisualStyle ?? false
    }

    func savePNG() {
        guard let viewModel else { return }
        Task { @MainActor in
            let success = await viewModel.exportPNG()
            viewModel.postFeedback(
                success ? "Saved as PNG" : "Save cancelled or failed",
                isError: !success
            )
        }
    }

    func printQRCode() {
        viewModel?.printQRCode()
    }

    func copyQRImage() {
        guard let viewModel else { return }
        let success = viewModel.copyToClipboard()
        viewModel.postFeedback(
            success ? "Copied to clipboard" : "Failed to copy",
            isError: !success
        )
    }

    func pasteAndDecodeQRImage() {
        viewModel?.pasteAndDecodeQRImage()
    }

    func resetVisualStyle() {
        viewModel?.resetVisualStyle()
    }
}

private struct QRStudioCommandTargetKey: FocusedValueKey {
    typealias Value = QRStudioCommandTarget
}

extension FocusedValues {
    var qrStudioCommandTarget: QRStudioCommandTarget? {
        get { self[QRStudioCommandTargetKey.self] }
        set { self[QRStudioCommandTargetKey.self] = newValue }
    }
}

struct QRCodeStudioView: View {
    @State var viewModel = QRCodeViewModel()
    @State private var commandTarget = QRStudioCommandTarget()
    @State private var exportSize: CGFloat = 1024
    @State private var selectedInspectorTab: InspectorTab = .style
    @State var showFeedback: Bool = false
    @State var feedbackMessage: String = ""
    @State var feedbackIsError: Bool = false
    @State var feedbackDismissTask: Task<Void, Never>?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.undoManager) private var undoManager

    enum InspectorTab: String, CaseIterable, Identifiable {
        case style = "Style"
        case center = "Center"
        case caption = "Caption"

        var id: String { rawValue }
    }

    let rightCardMaxWidth: CGFloat = 580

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
        .focusedSceneValue(\.qrStudioCommandTarget, commandTarget)
        .onAppear {
            commandTarget.viewModel = viewModel
            viewModel.attachUndoManager(undoManager)
        }
        .onChange(of: undoManager) { _, newUndoManager in
            viewModel.attachUndoManager(newUndoManager)
        }
        .onDisappear {
            viewModel.detachUndoManager()
            commandTarget.viewModel = nil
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

    // MARK: - Computed Properties for Adaptive Colors

    var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.20)
    }

    var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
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
                    Toggle(isOn: $viewModel.wifiIsHidden) {
                        Text("Hidden Network")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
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
                    let isSelected = Int(Double(viewModel.outputDimension).rounded()) == size
                    Button {
                        let targetSize = CGFloat(size)
                        guard viewModel.outputDimension != targetSize else { return }
                        viewModel.performUndoableStyleMutation(actionName: "Export Resolution") {
                            exportSize = targetSize
                            viewModel.outputDimension = targetSize
                            viewModel.generateQRCode()
                        }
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
        .onChange(of: viewModel.outputDimension) { _, newDimension in
            exportSize = newDimension
        }
    }
}

#Preview {
    QRCodeStudioView()
        .frame(width: 960, height: 600)
}
