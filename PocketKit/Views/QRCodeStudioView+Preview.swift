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
    /// Computes a balanced square QR preview dimension that scales smoothly from
    /// 960x600 up to fullscreen without crowding the Studio Inspector below.
    private func previewImageSize(
        availableWidth: CGFloat,
        availableHeight: CGFloat,
        isCompactHeight: Bool
    ) -> CGFloat {
        let reservedVertical: CGFloat = isCompactHeight ? 408 : 442
        let maxByHeight = max(136, availableHeight - reservedVertical)
        let maxByWidth = max(136, min(availableWidth, rightCardMaxWidth) - 88)
        return min(300, min(maxByHeight, maxByWidth))
    }

    // Live QR Preview Card: Import button, QR image, WCAG contrast badge, metadata pills, export actions, and drop target
    func previewCard(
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

        return QRPreviewDropCard(
            viewModel: viewModel,
            cardPadding: cardPadding,
            innerSpacing: innerSpacing,
            isCompactHeight: isCompactHeight,
            adaptiveCardBackground: adaptiveCardBackground,
            adaptiveBorderColor: adaptiveBorderColor,
            rightCardMaxWidth: rightCardMaxWidth,
            onFeedback: showFeedback
        ) {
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

                    let qrPreviewImage = Image(nsImage: qrImage)
                        .interpolation(useCrispNearestInterpolation ? .none : .high)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: fittedWidth, height: fittedHeight)
                        .clipShape(RoundedRectangle(cornerRadius: viewModel.isTransparentBackground ? 8 : 0))
                        .accessibilityLabel("QR Code preview")
                        .accessibilityValue("QR Code generated with \(viewModel.selectedType.rawValue) type")

                    if let draggableItem = viewModel.shareableQRPNG {
                        qrPreviewImage
                            .draggable(draggableItem) {
                                dragThumbnailPreview(
                                    image: qrImage,
                                    aspectRatio: imageAspectRatio,
                                    useCrispNearestInterpolation: useCrispNearestInterpolation
                                )
                            }
                            .help("Drag QR image to Finder, Notes, Messages, or Figma")
                    } else {
                        qrPreviewImage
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

                // Compact Metadata Pills (EC, resolution, interactive raw payload bytes)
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
        QRActionBarView(
            viewModel: viewModel,
            spacing: spacing,
            controlSize: controlSize,
            onFeedback: showFeedback
        )
    }

    var feedbackOverlay: some View {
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
}

// MARK: - Option B Minimalist Action Bar & Format Guide Popover

private struct QRActionBarView: View {
    let viewModel: QRCodeViewModel
    let spacing: CGFloat
    let controlSize: ControlSize
    let onFeedback: (String, Bool) -> Void

    @State private var showFormatGuide: Bool = false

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
                    .labelStyle(.titleAndIcon)
            }
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!hasValidQR)
            .accessibilityLabel("Copy QR code image to clipboard")

            Menu {
                Button("Save PNG...") {
                    Task {
                        let success = await viewModel.exportPNG()
                        onFeedback(success ? "Saved as PNG" : "Save cancelled or failed", !success)
                    }
                }
                .disabled(!hasValidQR)

                Button("Save SVG...") {
                    Task {
                        let success = await viewModel.exportSVG()
                        onFeedback(success ? "Saved as SVG" : "Save cancelled or failed", !success)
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
                    .labelStyle(.titleAndIcon)
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Export QR code")

            if let qrImage = viewModel.qrImage, let shareItem = viewModel.shareableQRPNG {
                ShareLink(
                    item: shareItem,
                    preview: SharePreview("PocketKit-QR.png", image: Image(nsImage: qrImage))
                ) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .labelStyle(.titleAndIcon)
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Share QR code")
            } else {
                Button {} label: {
                    Label("Share", systemImage: "square.and.arrow.up")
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
                    .font(controlSize == .small ? .callout : .body)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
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
                    .foregroundStyle(.secondary)
                Text("Export Format Guide")
                    .font(.headline)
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
        .frame(width: 320, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func formatRow(icon: String, title: String, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .center)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(detail)
                    .font(.caption)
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

private struct QRPreviewDropCard<Content: View>: View {
    let viewModel: QRCodeViewModel
    let cardPadding: CGFloat
    let innerSpacing: CGFloat
    let isCompactHeight: Bool
    let adaptiveCardBackground: Color
    let adaptiveBorderColor: Color
    let rightCardMaxWidth: CGFloat
    let onFeedback: (String, Bool) -> Void
    @ViewBuilder let content: () -> Content

    @State private var isDropTargeted: Bool = false
    @State private var showClearHistoryAlert: Bool = false
    @State private var historyEntryPendingDeletion: QRHistoryEntry?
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
                        .frame(height: 12)
                        .padding(.horizontal, 3)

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
                            .labelStyle(.titleAndIcon)
                    }
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Import & Decode QR Image (or Drop Image Here)")
                    .accessibilityLabel("Import and decode QR code image")
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.bottom, isCompactHeight ? -4 : -2)

            content()
        }
        .padding(cardPadding)
        .frame(maxWidth: .infinity)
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
            Text("\"\(entry.displayTitle)\" will be permanently removed from your QR history. This action cannot be undone.")
        }
        .frame(maxWidth: rightCardMaxWidth)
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

            HStack(spacing: 7) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)

                Text("Drop QR Image to Decode")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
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

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in
                    if let url {
                        targetViewModel.importQRImage(from: url)
                    } else {
                        targetViewModel.reportNoQRCodeFound()
                    }
                }
            }
            return true
        }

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

    private var iconForeground: Color {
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
        if isActive {
            return Color.accentColor.opacity(0.14)
        }
        return isHovered ? Color.primary.opacity(0.08) : Color.clear
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(iconForeground)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(iconBackground)
                )
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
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

// MARK: - Privacy-First Offline QR History Popover

private struct QRHistoryPopoverView: View {
    let viewModel: QRCodeViewModel
    let onRequestClearAll: () -> Void
    let onRequestDelete: (QRHistoryEntry) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var countBadgeText: String {
        let count = "\(viewModel.historyEntries.count)/\(QRHistoryStore.maxEntries)"
        return viewModel.isHistoryEnabled ? count : "Paused • \(count)"
    }

    private var countBadgeForegroundColor: Color {
        viewModel.isHistoryEnabled ? .secondary : .orange
    }

    private var pillBackgroundColor: Color {
        if !viewModel.isHistoryEnabled {
            return Color.orange.opacity(colorScheme == .light ? 0.12 : 0.18)
        }
        return colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    private var pillBorderColor: Color {
        if !viewModel.isHistoryEnabled {
            return Color.orange.opacity(colorScheme == .light ? 0.35 : 0.40)
        }
        return colorScheme == .light ? Color.black.opacity(0.16) : Color.white.opacity(0.16)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Title + Count Badge + Compact Save History Switch
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text("History")
                        .font(.headline)

                    Text(countBadgeText)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(countBadgeForegroundColor)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(pillBackgroundColor)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(pillBorderColor, lineWidth: 0.75)
                        )
                }

                Spacer(minLength: 8)

                Toggle(isOn: Binding(
                    get: { viewModel.isHistoryEnabled },
                    set: { viewModel.isHistoryEnabled = $0 }
                )) {
                    Text("Save")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("Automatically save exported, copied, or imported QR codes offline")
            }

            Divider()

            // Body: Scrollable history rows (with paused notice inside) OR calm empty state
            if viewModel.historyEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: viewModel.isHistoryEnabled ? "clock.arrow.circlepath" : "pause.circle")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.secondary.opacity(0.75))

                    Text(
                        viewModel.isHistoryEnabled
                            ? "Copied, exported, printed, or imported QR codes appear here. Wi-Fi passwords are never saved."
                            : "History recording is paused."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.vertical, 26)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 4) {
                        if !viewModel.isHistoryEnabled {
                            HStack(spacing: 5) {
                                Image(systemName: "pause.circle")
                                    .font(.caption2)
                                Text("History recording is paused.")
                                    .font(.caption2)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(colorScheme == .light ? 0.04 : 0.07))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(.bottom, 2)
                        }

                        ForEach(viewModel.historyEntries) { entry in
                            QRHistoryRowView(
                                entry: entry,
                                onRestore: {
                                    viewModel.restoreHistoryEntry(entry)
                                },
                                onDelete: {
                                    onRequestDelete(entry)
                                }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 150, maxHeight: 280)
            }

            Divider()

            // Footer: Manual Save Current + Destructive Clear History
            HStack(spacing: 8) {
                Button {
                    viewModel.recordCurrentQRInHistory(force: true)
                } label: {
                    Label("Save Current", systemImage: "plus.circle")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(viewModel.isPayloadValid ? Color.accentColor : Color.secondary.opacity(0.45))
                .disabled(!viewModel.isPayloadValid)
                .help("Save current QR code to History")

                Spacer(minLength: 8)

                Button(role: .destructive) {
                    onRequestClearAll()
                } label: {
                    Text("Clear History...")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(viewModel.historyEntries.isEmpty ? Color.secondary.opacity(0.45) : Color.red)
                .disabled(viewModel.historyEntries.isEmpty)
                .help("Permanently remove all saved QR history")
            }
        }
        .padding(14)
        .frame(width: 340, alignment: .leading)
        .frame(maxHeight: 420)
    }
}

private struct QRHistoryRowView: View {
    let entry: QRHistoryEntry
    let onRestore: () -> Void
    let onDelete: () -> Void

    @State private var isHovered: Bool = false
    @State private var isDeleteHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var rowBackground: Color {
        guard isHovered else { return Color.clear }
        return Color.primary.opacity(colorScheme == .light ? 0.055 : 0.085)
    }

    private var iconBadgeBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    private var swatchBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.22) : Color.white.opacity(0.32)
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onRestore) {
                HStack(spacing: 9) {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(iconBadgeBackground)
                            .frame(width: 26, height: 26)
                            .overlay(
                                Image(systemName: entry.modeSymbolName)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            )

                        Circle()
                            .fill(entry.designSnapshot.foregroundColor.color)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .strokeBorder(swatchBorderColor, lineWidth: 0.75)
                            )
                            .offset(x: 2, y: 2)
                    }
                    .frame(width: 28, height: 28)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(entry.displayTitle)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: 4)

                            Text(entry.formattedTimestamp())
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        Text(entry.displaySubtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(
                        isDeleteHovered
                            ? Color.red
                            : Color.secondary.opacity(isHovered ? 0.85 : 0.45)
                    )
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .onHover { hovering in
                isDeleteHovered = hovering
            }
            .help("Remove from History")
            .accessibilityLabel("Remove \(entry.displayTitle) from History")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(rowBackground)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Interactive Raw Payload Pill & Inspector Popover

private struct QRRawPayloadPillButton: View {
    let viewModel: QRCodeViewModel
    let horizontalPadding: CGFloat
    let adaptiveCardBackground: Color
    let adaptiveBorderColor: Color

    @State private var showRawPayloadPopover: Bool = false
    @State private var isHovering: Bool = false

    private var rawPayload: String {
        viewModel.rawEncodedPayload
    }

    private var byteCount: Int {
        rawPayload.utf8.count
    }

    var body: some View {
        Button {
            showRawPayloadPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "curlybraces")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isHovering ? Color.accentColor : .secondary)

                Text("\(byteCount) bytes")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 4)
            .background(isHovering ? Color.accentColor.opacity(0.10) : adaptiveCardBackground)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        isHovering ? Color.accentColor.opacity(0.55) : adaptiveBorderColor,
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(rawPayload.isEmpty)
        .onHover { hovering in
            isHovering = hovering && !rawPayload.isEmpty
        }
        .help("Inspect Raw Payload")
        .accessibilityLabel("Inspect raw QR payload, \(byteCount) bytes")
        .popover(isPresented: $showRawPayloadPopover, arrowEdge: .bottom) {
            QRRawPayloadPopoverView(viewModel: viewModel)
        }
    }
}

private struct QRRawPayloadPopoverView: View {
    let viewModel: QRCodeViewModel

    @State private var copiedRecently: Bool = false
    @State private var copyResetTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var colorScheme

    private var rawPayload: String {
        viewModel.rawEncodedPayload
    }

    private var byteCount: Int {
        rawPayload.utf8.count
    }

    private var modeBadgeLabel: String {
        switch viewModel.selectedType {
        case .urlText: return "URL / Text"
        case .wifi: return "Wi-Fi"
        case .vcard: return "vCard"
        }
    }

    private var containerBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.20) : Color.white.opacity(0.18)
    }

    private var pillBackgroundColor: Color {
        colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: title + active mode & byte count pill
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "curlybraces")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text("Raw Payload")
                        .font(.headline)
                }

                Spacer(minLength: 8)

                Text("\(modeBadgeLabel) • \(byteCount) bytes")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(pillBackgroundColor)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(containerBorderColor, lineWidth: 0.75)
                    )
            }

            Divider()

            // Body: scrollable selectable monospace payload container
            ScrollView(.vertical, showsIndicators: true) {
                Text(rawPayload)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(minHeight: 72, maxHeight: 190)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(containerBorderColor, lineWidth: 1)
            )

            // Footer: Copy Raw Payload action
            HStack {
                Spacer(minLength: 0)

                Button {
                    if viewModel.copyRawPayload() {
                        copyResetTask?.cancel()
                        copiedRecently = true
                        copyResetTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            guard !Task.isCancelled else { return }
                            copiedRecently = false
                            copyResetTask = nil
                        }
                    }
                } label: {
                    Label(
                        copiedRecently ? "Copied" : "Copy Raw Payload",
                        systemImage: copiedRecently ? "checkmark" : "doc.on.doc"
                    )
                    .labelStyle(.titleAndIcon)
                }
                .controlSize(.small)
                .disabled(rawPayload.isEmpty)
                .accessibilityLabel("Copy raw QR payload to clipboard")
            }
        }
        .padding(14)
        .frame(width: 340, alignment: .leading)
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }
}
