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

extension QRCodeStudioView {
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

    // Live QR Preview Card: QR image, WCAG contrast badge, metadata pills, and export actions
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

                Button("Save SVG...") {
                    Task {
                        let success = await viewModel.exportSVG()
                        onFeedback(success ? "Saved as SVG" : "Save cancelled or failed", !success)
                    }
                }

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
                    }
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.down")
                    .labelStyle(.titleAndIcon)
            }
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!hasValidQR)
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
