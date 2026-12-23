//
//  QRCodeStudioView+Preview.swift
//  PocketKit
//
//  Right Column Live Preview area, checkerboard backdrop, Apple Vision
//  scan-verification status badge, metadata pills, export action buttons,
//  and confirmation toast overlay, moved verbatim from QRCodeStudioView.swift
//  (behavior unchanged).
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension QRCodeStudioView {
    // Live QR Preview Card: Import button, Save to Folder menu, QR image, WCAG contrast badge, metadata pills, export actions, and drop target
    func previewCard(
        isCompactHeight: Bool = false,
        fixedImageSize: CGFloat? = nil,
        fillsAvailableHeight: Bool = false
    ) -> some View {
        let maxImageSize = fixedImageSize ?? 380
        let cardPadding: CGFloat = isCompactHeight ? 14 : 18
        let innerSpacing: CGFloat = isCompactHeight ? 11 : 14
        let useCrispNearestInterpolation = viewModel.moduleStyle == .sharp
            && viewModel.finderEyeStyle == .square
            && !viewModel.hasActiveCenterMark
            && !viewModel.hasActiveCaption
        let actionBarStyle: (spacing: CGFloat, controlSize: ControlSize, labelFont: Font) = (
            spacing: 7,
            controlSize: .regular,
            labelFont: PocketTypography.controlMedium
        )

        return QRPreviewDropCard(
            viewModel: viewModel,
            cardPadding: cardPadding,
            innerSpacing: innerSpacing,
            isCompactHeight: isCompactHeight,
            fillsAvailableHeight: fillsAvailableHeight,
            adaptiveCardBackground: adaptiveCardBackground,
            adaptiveBorderColor: adaptiveBorderColor,
            onFeedback: showFeedback
        ) {
            if let qrImage = viewModel.qrImage {
                let imageAspectRatio: CGFloat = qrImage.size.height > 0
                    ? qrImage.size.width / qrImage.size.height
                    : 1.0
                let qrPreviewCornerRadius: CGFloat = viewModel.isTransparentBackground ? 8 : 0

                let qrPreviewArtwork = Image(nsImage: qrImage)
                    .interpolation(useCrispNearestInterpolation ? .none : .high)
                    .resizable()
                    .aspectRatio(imageAspectRatio, contentMode: .fit)
                    .background {
                        if viewModel.isTransparentBackground {
                            TransparencyCheckerboardView()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: qrPreviewCornerRadius))
                    .overlay {
                        // UI-only 1pt hairline border framing the QR preview container
                        // (never baked into exported PNG, SVG, PDF, print, or clipboard images).
                        RoundedRectangle(cornerRadius: qrPreviewCornerRadius)
                            .strokeBorder(qrPreviewHairlineBorderColor, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .accessibilityLabel("QR Code preview")
                    .accessibilityValue("QR Code generated with \(viewModel.selectedType.rawValue) type")

                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        ZStack {
                            if let draggableItem = viewModel.shareableQRPNG {
                                qrPreviewArtwork
                                    .draggable(draggableItem) {
                                        dragThumbnailPreview(
                                            image: qrImage,
                                            aspectRatio: imageAspectRatio,
                                            useCrispNearestInterpolation: useCrispNearestInterpolation
                                        )
                                    }
                                    .help("Drag QR image to Finder, Notes, Messages, or Figma")
                            } else {
                                qrPreviewArtwork
                            }

                            if viewModel.isGenerating {
                                ProgressView()
                                    .controlSize(.large)
                                    .frame(width: 60, height: 60)
                                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.9))
                                    .cornerRadius(10)
                                    .accessibilityLabel("Generating QR code")
                            }
                        }
                    }
                    .frame(maxWidth: maxImageSize)

                // Honest Vision-Verified Scan Status Badge
                HStack(spacing: 6) {
                    if viewModel.scanVerificationState == .verifying {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let symbolName = viewModel.scanStatusSymbolName {
                        Image(systemName: symbolName)
                            .font(PocketTypography.meta)
                    }

                    Text(viewModel.scanStatusDisplayText)
                        .font(PocketTypography.meta)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, isCompactHeight ? 5.5 : 6.5)
                .background(Color(nsColor: .controlBackgroundColor))
                .foregroundColor(viewModel.scanStatusColor)
                .cornerRadius(7)
                .accessibilityLabel("QR scan verification status")
                .accessibilityValue(viewModel.scanStatusDisplayText)

                // Compact Metadata Pills (EC, resolution, interactive raw payload bytes)
                metadataPillsRow(
                    spacing: 7,
                    horizontalPadding: 8
                )
            } else {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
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
                                    .font(PocketTypography.control)
                                    .foregroundColor(.secondary)
                            }
                            if let message = viewModel.validationMessage {
                                Text(message)
                                    .font(PocketTypography.helper)
                                    .foregroundColor(.orange)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 12)
                            }
                        }
                    }
                    .frame(maxWidth: maxImageSize)
            }

            // Single-row Export Action Buttons (deterministic sizing avoids ViewThatFits
            // multi-pass probing and ShareLink/Menu teardown during live sidebar resize)
            actionButtonsRow(
                spacing: actionBarStyle.spacing,
                controlSize: actionBarStyle.controlSize,
                labelFont: actionBarStyle.labelFont
            )
        }
        .sheet(isPresented: $viewModel.isBatchSheetPresented) {
            QRBatchExportSheet(viewModel: viewModel)
        }
    }

    private func dragThumbnailPreview(
        image: NSImage,
        aspectRatio: CGFloat,
        useCrispNearestInterpolation: Bool
    ) -> some View {
        let maxSide: CGFloat = 128
        let thumbWidth: CGFloat = aspectRatio >= 1.0 ? maxSide : maxSide * aspectRatio
        let thumbHeight: CGFloat = aspectRatio >= 1.0 ? maxSide / aspectRatio : maxSide

        return Image(nsImage: image)
            .interpolation(useCrispNearestInterpolation ? .none : .high)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: thumbWidth, height: thumbHeight)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: Color.black.opacity(0.22), radius: 6, x: 0, y: 2)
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

            QRRawPayloadPillButton(
                viewModel: viewModel,
                horizontalPadding: horizontalPadding,
                adaptiveCardBackground: adaptiveCardBackground,
                adaptiveBorderColor: adaptiveBorderColor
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
            .font(PocketTypography.monoMeta)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 5)
            .background(adaptiveCardBackground)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(adaptiveBorderColor, lineWidth: 1)
            )
    }

    private func actionButtonsRow(
        spacing: CGFloat,
        controlSize: ControlSize,
        labelFont: Font
    ) -> some View {
        QRActionBarView(
            viewModel: viewModel,
            spacing: spacing,
            controlSize: controlSize,
            labelFont: labelFont,
            onFeedback: showFeedback
        )
    }

    var feedbackOverlay: some View {
        VStack(spacing: 0) {
            if showFeedback {
                HStack(spacing: 7) {
                    Image(systemName: feedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(PocketTypography.controlMedium)
                        .foregroundStyle(feedbackIsError ? Color.orange : Color.green)

                    Text(feedbackMessage)
                        .font(PocketTypography.controlMedium)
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
}

// MARK: - Option B Minimalist Action Bar & Format Guide Popover

private struct QRActionBarView: View {
    let viewModel: QRCodeViewModel
    let spacing: CGFloat
    let controlSize: ControlSize
    let labelFont: Font
    let onFeedback: (String, Bool) -> Void

    @State private var showFormatGuide: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var hasValidQR: Bool {
        viewModel.qrImage != nil
    }

    var body: some View {
        HStack(spacing: spacing) {
            Button {
                let success = viewModel.copyToClipboard()
                onFeedback(success ? "Copied to clipboard" : "Failed to copy", !success)
            } label: {
                Label("Copy Image", systemImage: "doc.on.doc")
                    .font(labelFont)
                    .labelStyle(.titleAndIcon)
            }
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!hasValidQR)
            .accessibilityLabel("Copy QR code image to clipboard")

            Menu {
                Button("Save PNG...") {
                    Task {
                        let outcome = await viewModel.exportPNGOutcome()
                        switch outcome {
                        case .saved:
                            onFeedback("Saved as PNG", false)
                        case .cancelled:
                            break
                        case .failed(let message):
                            let detail = message.trimmingCharacters(in: .whitespacesAndNewlines)
                            onFeedback(detail.isEmpty ? "Failed to save PNG" : detail, true)
                        }
                    }
                }
                .disabled(!hasValidQR)

                Button("Save SVG...") {
                    Task {
                        let outcome = await viewModel.exportSVGOutcome()
                        switch outcome {
                        case .saved:
                            onFeedback("Saved as SVG", false)
                        case .cancelled:
                            break
                        case .failed(let message):
                            let detail = message.trimmingCharacters(in: .whitespacesAndNewlines)
                            onFeedback(detail.isEmpty ? "Failed to save SVG" : detail, true)
                        }
                    }
                }
                .disabled(!hasValidQR)

                Section("Vector PDF") {
                    ForEach(QRPDFColorSpace.allCases) { colorSpace in
                        Button(colorSpace.menuTitle) {
                            Task {
                                let outcome = await viewModel.savePDF(colorSpace: colorSpace)
                                switch outcome {
                                case .saved(let savedSpace):
                                    onFeedback("Saved Vector PDF (\(savedSpace.shortName))", false)
                                case .cancelled:
                                    break
                                case .failed(let message):
                                    onFeedback(message, true)
                                }
                            }
                        }
                        .disabled(!hasValidQR)
                    }
                }

                Divider()

                Button {
                    viewModel.presentBatchExportSheet()
                } label: {
                    Label("Batch Export...", systemImage: "square.stack.3d.up")
                }

                Divider()

                Button {
                    viewModel.printQRCode()
                } label: {
                    Label("Print...", systemImage: "printer")
                }
                .disabled(!hasValidQR)
            } label: {
                Label("Export", systemImage: "square.and.arrow.down")
                    .font(labelFont)
                    .labelStyle(.titleAndIcon)
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Export QR code")

            if let qrImage = viewModel.qrImage, let shareItem = viewModel.shareableQRPNG {
                ShareLink(
                    item: shareItem,
                    preview: SharePreview(shareItem.exportFilename, image: Image(nsImage: qrImage))
                ) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(labelFont)
                        .labelStyle(.titleAndIcon)
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Share QR code")
            } else {
                Button {} label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(labelFont)
                        .labelStyle(.titleAndIcon)
                }
                .fixedSize(horizontal: true, vertical: false)
                .disabled(true)
                .accessibilityLabel("Share QR code")
            }

            Button {
                showFormatGuide.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: controlSize == .small ? 13 : 14.5))
                    .foregroundStyle(colorScheme == .light ? Color.primary.opacity(0.70) : Color.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .fixedSize(horizontal: true, vertical: false)
            .help("Export Format Guide")
            .accessibilityLabel("Export Format Guide")
            .popover(isPresented: $showFormatGuide, arrowEdge: .bottom) {
                QRFormatGuidePopoverView()
            }
        }
        .controlSize(controlSize)
    }
}

private struct QRFormatGuidePopoverView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                Text("Export Format Guide")
                    .font(PocketTypography.cardTitle)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                formatRow(
                    icon: "photo",
                    title: "PNG",
                    detail: "Best for screens, messaging, and quick sharing (uses selected export resolution)."
                )

                formatRow(
                    icon: "point.topleft.down.to.point.bottomright.curvepath",
                    title: "SVG",
                    detail: "Infinite-scale vector for web, Figma, and vector editors."
                )

                formatRow(
                    icon: "doc.richtext",
                    title: "PDF (Vector)",
                    detail: "Print-ready vector format — choose **CMYK** for commercial print (pure K-black), **sRGB** for general documents, or **Grayscale** for monochrome printing."
                )

                formatRow(
                    icon: "square.and.arrow.up",
                    title: "Share",
                    detail: "Works offline via AirDrop, Notes, Photos, and Freeform."
                )
            }
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func formatRow(icon: String, title: String, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13.5))
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(.primary)

                Text(detail)
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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

// MARK: - Preview Drop Target Container & Top-Trailing Import Control

private struct NewFolderSaveConflict: Identifiable {
    let id = UUID()
    let existingFolder: QRFolder
    let proposedName: String
}

private struct QRPreviewDropCard<Content: View>: View {
    let viewModel: QRCodeViewModel
    let cardPadding: CGFloat
    let innerSpacing: CGFloat
    let isCompactHeight: Bool
    let fillsAvailableHeight: Bool
    let adaptiveCardBackground: Color
    let adaptiveBorderColor: Color
    let onFeedback: (String, Bool) -> Void
    @ViewBuilder let content: () -> Content

    @State private var isDropTargeted: Bool = false
    @State private var showClearHistoryAlert: Bool = false
    @State private var historyEntryPendingDeletion: QRHistoryEntry?
    @State private var showNewFolderAndSaveSheet: Bool = false
    @State private var duplicateFolderSaveConflict: NewFolderSaveConflict?
    @Environment(\.colorScheme) private var colorScheme

    private var undoTooltip: String {
        if let actionName = viewModel.undoActionName {
            return "Undo \(actionName) (⌘Z)"
        }
        return "Undo Style Change (⌘Z)"
    }

    private var redoTooltip: String {
        if let actionName = viewModel.redoActionName {
            return "Redo \(actionName) (⇧⌘Z)"
        }
        return "Redo Style Change (⇧⌘Z)"
    }

    var body: some View {
        VStack(alignment: .center, spacing: innerSpacing) {
            HStack(alignment: .center, spacing: 6) {
                HStack(alignment: .center, spacing: 2) {
                    QRPreviewHeaderIconButton(
                        systemImage: "arrow.uturn.backward",
                        isEnabled: viewModel.canUndoStyle,
                        helpText: undoTooltip,
                        accessibilityLabelText: undoTooltip
                    ) {
                        viewModel.undoStyle()
                    }

                    QRPreviewHeaderIconButton(
                        systemImage: "arrow.uturn.forward",
                        isEnabled: viewModel.canRedoStyle,
                        helpText: redoTooltip,
                        accessibilityLabelText: redoTooltip
                    ) {
                        viewModel.redoStyle()
                    }

                    Divider()
                        .frame(height: 14)
                        .padding(.horizontal, 4)

                    QRPreviewHeaderIconButton(
                        systemImage: "arrow.counterclockwise",
                        isEnabled: viewModel.canResetVisualStyle,
                        helpText: "Reset Visual Style to Defaults",
                        accessibilityLabelText: "Reset Visual Style to Defaults"
                    ) {
                        viewModel.resetVisualStyle()
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 12)

                HStack(alignment: .center, spacing: 6) {
                    QRPreviewHeaderIconButton(
                        systemImage: "clock.arrow.circlepath",
                        isEnabled: true,
                        isActive: viewModel.isHistoryPopoverPresented,
                        helpText: "QR History (⌘Y)",
                        accessibilityLabelText: "QR History"
                    ) {
                        viewModel.toggleHistoryPopover()
                    }
                    .popover(
                        isPresented: Binding(
                            get: { viewModel.isHistoryPopoverPresented },
                            set: { viewModel.isHistoryPopoverPresented = $0 }
                        ),
                        arrowEdge: .bottom
                    ) {
                        QRHistoryPopoverView(
                            viewModel: viewModel,
                            onRequestClearAll: {
                                viewModel.isHistoryPopoverPresented = false
                                showClearHistoryAlert = true
                            },
                            onRequestDelete: { entry in
                                viewModel.isHistoryPopoverPresented = false
                                historyEntryPendingDeletion = entry
                            }
                        )
                    }

                    if viewModel.folders.isEmpty {
                        Button {
                            showNewFolderAndSaveSheet = true
                        } label: {
                            Label("Save", systemImage: "bookmark")
                                .font(PocketTypography.fieldLabel)
                                .labelStyle(.titleAndIcon)
                        }
                        .controlSize(.regular)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(!viewModel.isPayloadValid)
                        .help(viewModel.isPayloadValid ? "New Folder & Save" : "Enter QR content to save")
                        .accessibilityLabel("Save QR code to new folder")
                    } else {
                        Menu {
                            Section("Save to Folder") {
                                ForEach(viewModel.folders) { folder in
                                    Button {
                                        viewModel.saveCurrentQR(toFolder: folder.id)
                                    } label: {
                                        Label(folder.name, systemImage: "folder")
                                    }
                                }
                            }

                            Divider()

                            Button {
                                showNewFolderAndSaveSheet = true
                            } label: {
                                Label("New Folder & Save...", systemImage: "folder.badge.plus")
                            }
                        } label: {
                            Label("Save", systemImage: "bookmark")
                                .font(PocketTypography.fieldLabel)
                                .labelStyle(.titleAndIcon)
                        }
                        .controlSize(.regular)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(!viewModel.isPayloadValid)
                        .help(viewModel.isPayloadValid ? "Save QR Code to Folder" : "Enter QR content to save")
                        .accessibilityLabel("Save QR code to folder")
                    }

                    Menu {
                        Button {
                            viewModel.openAndImportQRImage()
                        } label: {
                            Label("Open Image...", systemImage: "folder")
                        }

                        Button {
                            viewModel.pasteAndDecodeQRImage()
                        } label: {
                            Label("Paste QR Image", systemImage: "doc.on.clipboard")
                        }
                    } label: {
                        Label("Import", systemImage: "qrcode.viewfinder")
                            .font(PocketTypography.fieldLabel)
                            .labelStyle(.titleAndIcon)
                    }
                    .controlSize(.regular)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Import & Decode QR Image (or Drop Image Here)")
                    .accessibilityLabel("Import and decode QR code image")
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.bottom, isCompactHeight ? -2 : 0)

            VStack(alignment: .center, spacing: innerSpacing) {
                content()
            }
            .frame(
                maxWidth: .infinity,
                maxHeight: fillsAvailableHeight ? .infinity : nil,
                alignment: .center
            )
        }
        .padding(cardPadding)
        .frame(
            maxWidth: .infinity,
            maxHeight: fillsAvailableHeight ? .infinity : nil,
            alignment: .top
        )
        .background(adaptiveCardBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
        .overlay {
            if isDropTargeted {
                dropTargetOverlay
            }
        }
        .animation(.easeInOut(duration: 0.16), value: isDropTargeted)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .onChange(of: viewModel.latestFeedback) { _, banner in
            guard let banner else { return }
            onFeedback(banner.message, banner.isError)
        }
        .alert("Clear QR History?", isPresented: $showClearHistoryAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) {
                viewModel.clearAllHistory()
            }
        } message: {
            Text("All \(viewModel.historyEntries.count) saved history entries and their cached logo copies will be permanently removed. This action cannot be undone.")
        }
        .alert(
            "Delete History Entry?",
            isPresented: Binding(
                get: { historyEntryPendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        historyEntryPendingDeletion = nil
                    }
                }
            ),
            presenting: historyEntryPendingDeletion
        ) { entry in
            Button("Cancel", role: .cancel) {
                historyEntryPendingDeletion = nil
            }
            Button("Delete", role: .destructive) {
                viewModel.deleteHistoryEntry(id: entry.id)
                historyEntryPendingDeletion = nil
            }
        } message: { entry in
            Text("\"\(QRHistoryPopoverView.truncatedAlertTitle(entry.displayTitle))\" will be permanently removed from your QR history. This action cannot be undone.")
        }
        .onChange(of: showNewFolderAndSaveSheet) { _, isPresented in
            if !isPresented {
                duplicateFolderSaveConflict = nil
            }
        }
        .sheet(isPresented: $showNewFolderAndSaveSheet) {
            QRNamePromptSheet(
                title: "New Folder & Save",
                subtitle: "Create a folder and save this QR code inside it offline.",
                fieldLabel: "Folder Name",
                placeholder: "Business Cards",
                initialValue: "",
                confirmLabel: "Create & Save",
                dismissesOnConfirm: false
            ) { folderName in
                let trimmed = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                if let existing = viewModel.existingFolder(named: trimmed) {
                    duplicateFolderSaveConflict = NewFolderSaveConflict(
                        existingFolder: existing,
                        proposedName: trimmed
                    )
                } else {
                    if let folder = viewModel.createFolder(name: trimmed) {
                        viewModel.saveCurrentQR(toFolder: folder.id)
                    }
                    showNewFolderAndSaveSheet = false
                }
            }
            .alert(
                duplicateFolderSaveConflict.map { "A folder named \"\($0.existingFolder.name)\" already exists." } ?? "",
                isPresented: Binding(
                    get: { duplicateFolderSaveConflict != nil },
                    set: { isPresented in
                        if !isPresented {
                            duplicateFolderSaveConflict = nil
                        }
                    }
                ),
                presenting: duplicateFolderSaveConflict
            ) { conflict in
                Button("Save into Existing") {
                    viewModel.saveCurrentQR(toFolder: conflict.existingFolder.id)
                    duplicateFolderSaveConflict = nil
                    showNewFolderAndSaveSheet = false
                }
                Button("Replace", role: .destructive) {
                    for item in conflict.existingFolder.items {
                        QRFolderGalleryView.removeCachedThumbnail(for: item)
                    }
                    if let replaced = viewModel.replaceFolder(
                        id: conflict.existingFolder.id,
                        withNewName: conflict.proposedName
                    ) {
                        viewModel.saveCurrentQR(toFolder: replaced.id)
                    }
                    duplicateFolderSaveConflict = nil
                    showNewFolderAndSaveSheet = false
                }
                Button("Cancel", role: .cancel) {
                    duplicateFolderSaveConflict = nil
                }
            } message: { conflict in
                let count = conflict.existingFolder.items.count
                let itemText = count == 1 ? "1 saved item" : "\(count) saved items"
                Text("You can save this QR code into the existing folder, replace the existing folder (permanently deleting its \(itemText)), or cancel to choose a different name.")
            }
        }
    }

    private var dropTargetOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.accentColor.opacity(colorScheme == .light ? 0.08 : 0.14))

            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 2, dash: [7, 5])
                )
                .padding(2)

            HStack(spacing: 8) {
                Image(systemName: "qrcode.viewfinder")
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(Color.accentColor)

                Text("Drop QR Image to Decode")
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 3)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            || $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }) else {
            viewModel.reportNoQRCodeFound()
            return false
        }

        let targetViewModel = viewModel
        let hasImageData = provider.hasItemConformingToTypeIdentifier(UTType.image.identifier)

        let loadImageData: @MainActor () -> Void = {
            let imageTypeID = provider.registeredTypeIdentifiers.first {
                UTType($0)?.conforms(to: .image) == true
            } ?? UTType.image.identifier

            provider.loadDataRepresentation(forTypeIdentifier: imageTypeID) { data, _ in
                Task { @MainActor in
                    if let data {
                        targetViewModel.importQRImageData(data)
                    } else {
                        targetViewModel.reportNoQRCodeFound()
                    }
                }
            }
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in
                    if let url, url.isFileURL {
                        targetViewModel.importQRImage(from: url)
                    } else if hasImageData {
                        loadImageData()
                    } else {
                        targetViewModel.reportNoQRCodeFound()
                    }
                }
            }
            return true
        }

        loadImageData()
        return true
    }
}

private struct QRPreviewHeaderIconButton: View {
    let systemImage: String
    let isEnabled: Bool
    var isActive: Bool = false
    let helpText: String
    let accessibilityLabelText: String
    let action: () -> Void

    @State private var isHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var iconForeground: Color {
        if colorScheme == .light {
            if !isEnabled {
                return Color.primary.opacity(0.45)
            }
            if isActive {
                return Color.accentColor
            }
            return Color.primary.opacity(isHovered ? 1.0 : 0.88)
        }

        if !isEnabled {
            return Color.secondary.opacity(0.42)
        }
        if isActive {
            return Color.accentColor
        }
        return Color.primary.opacity(isHovered ? 0.95 : 0.78)
    }

    private var iconBackground: Color {
        guard isEnabled else { return Color.clear }
        if colorScheme == .light {
            if isActive {
                return Color.accentColor.opacity(0.16)
            }
            return isHovered ? Color.black.opacity(0.09) : Color.clear
        }

        if isActive {
            return Color.accentColor.opacity(0.14)
        }
        return isHovered ? Color.primary.opacity(0.08) : Color.clear
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(iconForeground)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(iconBackground)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { hovering in
            isHovered = hovering && isEnabled
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled {
                isHovered = false
            }
        }
        .help(helpText)
        .accessibilityLabel(accessibilityLabelText)
    }
}
