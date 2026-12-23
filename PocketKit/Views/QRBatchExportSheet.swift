//
//  QRBatchExportSheet.swift
//  PocketKit
//

import SwiftUI
import AppKit

/// Native macOS sheet for sequential Batch QR Code generation and export across
/// PNG, SVG, and calibrated sRGB / CMYK / Grayscale Vector PDF formats.
struct QRBatchExportSheet: View {
    @Bindable var viewModel: QRCodeViewModel
    private let preferredHostSize: CGSize?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.qrStudioHostSize) private var environmentHostSize
    @State private var capturedWindowSize: CGSize?

    init(viewModel: QRCodeViewModel, hostSize: CGSize? = nil) {
        self.viewModel = viewModel
        self.preferredHostSize = hostSize
        self._capturedWindowSize = State(initialValue: Self.currentHostWindowSize())
    }

    /// Computes explicit sheet dimensions from the studio window/container size so
    /// macOS `.sheet` opens genuinely spacious on normal/wide windows while scaling
    /// down cleanly at the minimum 960×600 window size.
    static func resolvedSheetSize(for hostSize: CGSize?) -> CGSize {
        guard let hostSize, hostSize.width > 0, hostSize.height > 0 else {
            return CGSize(width: 780, height: 620)
        }
        let sheetWidth = max(620, min(860, (hostSize.width - 140).rounded(.down)))
        let sheetHeight = max(500, min(700, (hostSize.height - 90).rounded(.down)))
        return CGSize(width: sheetWidth, height: sheetHeight)
    }

    private static func currentHostWindowSize() -> CGSize? {
        let hostWindow = NSApp.keyWindow?.sheetParent ?? NSApp.mainWindow ?? NSApp.keyWindow
        guard let size = hostWindow?.contentView?.bounds.size,
              size.width > 0, size.height > 0 else {
            return nil
        }
        return size
    }

    private var sheetSize: CGSize {
        let hostSize = preferredHostSize ?? environmentHostSize ?? capturedWindowSize
        return Self.resolvedSheetSize(for: hostSize)
    }

    private var parseResult: QRBatchParseResult {
        viewModel.batchParseResult
    }

    private var validItems: [QRBatchItem] {
        parseResult.items
    }

    private var activeSkippedRows: [QRBatchSkippedRow] {
        if let report = viewModel.batchReport {
            return report.skippedRows
        }
        return parseResult.skippedRows
    }

    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.18)
    }

    private var adaptiveCardBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.055)
    }

    private var adaptivePillBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.055) : Color.white.opacity(0.09)
    }

    private var resolvedFilenamePreview: String {
        guard !validItems.isEmpty else {
            return "No valid rows yet"
        }
        let ext = viewModel.batchExportFormat.fileExtension
        let previewNames = validItems.prefix(3).map { "\($0.sanitizedFilename).\(ext)" }
        let joined = previewNames.joined(separator: ", ")
        return validItems.count > 3 ? "e.g. \(joined)…" : "e.g. \(joined)"
    }

    private var formatSpecSummary: String {
        switch viewModel.batchExportFormat {
        case .png:
            let px = Int(viewModel.outputDimension.rounded())
            return "\(px) × \(px) px"
        case .svg:
            return "Infinite-scale vector"
        case .pdfSRGB:
            return "Vector PDF • sRGB"
        case .pdfCMYK:
            return "Vector PDF • 100% K-black print"
        case .pdfGrayscale:
            return "Vector PDF • Monochrome"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 16)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                inputToolbarRow

                if let errorMessage = viewModel.batchErrorMessage {
                    importErrorStrip(message: errorMessage)
                }

                inputEditorBox

                parsePreviewStrip

                if let warning = viewModel.batchStyleScanabilityWarning {
                    scanabilityWarningStrip(message: warning)
                }

                formatOptionsRow

                if viewModel.isBatchExporting {
                    liveProgressSection
                } else if let report = viewModel.batchReport {
                    resultBannerSection(report: report)
                }

                if !activeSkippedRows.isEmpty {
                    skippedRowsSummarySection(rows: activeSkippedRows)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()

            footerSection
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
        }
        .frame(width: sheetSize.width, height: sheetSize.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .interactiveDismissDisabled(viewModel.isBatchExporting)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.accentColor.opacity(colorScheme == .light ? 0.12 : 0.20))
                    .frame(width: 36, height: 36)

                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Batch QR Export")
                    .font(PocketTypography.cardTitle)
                    .foregroundStyle(.primary)

                HStack(spacing: 6) {
                    Image(systemName: "paintbrush")
                        .font(PocketTypography.meta)
                    Text("Uses active Studio style, colors & logo • Offline Batch Export")
                        .font(PocketTypography.helper)
                }
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)
        }
    }

    // MARK: - Input Toolbar & Monospace Editor

    private var inputToolbarRow: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.importBatchCSVFile()
            } label: {
                Label("Import CSV / TXT...", systemImage: "doc.badge.plus")
                    .font(PocketTypography.controlMedium)
                    .labelStyle(.titleAndIcon)
            }
            .controlSize(.regular)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(viewModel.isBatchExporting)
            .accessibilityLabel("Import CSV or plain text file")

            Button("Load Sample") {
                viewModel.loadBatchSampleInput()
            }
            .font(PocketTypography.controlMedium)
            .controlSize(.regular)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(viewModel.isBatchExporting)
            .accessibilityLabel("Load sample batch CSV rows")

            Spacer(minLength: 8)

            Picker("Input Mode", selection: $viewModel.batchInputMode) {
                ForEach(QRBatchInputMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(viewModel.isBatchExporting)
            .help("Choose Auto, CSV, or Line-by-Line input parsing")
            .accessibilityLabel("Batch input mode")

            Button("Clear") {
                viewModel.clearBatchInput()
            }
            .font(PocketTypography.controlMedium)
            .controlSize(.regular)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(viewModel.isBatchExporting || viewModel.batchRawInput.isEmpty)
            .accessibilityLabel("Clear batch input")
        }
    }

    private func importErrorStrip(message: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(PocketTypography.meta)
                .foregroundStyle(.orange)

            Text(message)
                .font(PocketTypography.helper)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(colorScheme == .light ? 0.12 : 0.18))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private func scanabilityWarningStrip(message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(PocketTypography.meta)
                .foregroundStyle(.orange)
                .padding(.top, 1)

            Text(message)
                .font(PocketTypography.helper)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(colorScheme == .light ? 0.12 : 0.18))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private var inputEditorBox: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $viewModel.batchRawInput)
                .font(PocketTypography.monoControl)
                .scrollContentBackground(.hidden)
                .padding(10)
                .disabled(viewModel.isBatchExporting)
                .accessibilityLabel("Batch QR payloads or CSV rows")

            if viewModel.batchRawInput.isEmpty {
                Text("Paste one URL/text per line, or CSV: payload,filename,caption")
                    .font(PocketTypography.monoControl)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
            }
        }
        .frame(minHeight: 112, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }

    // MARK: - Live Parse & Filename Preview Strip

    private var parsePreviewStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(validItems.isEmpty ? Color.secondary.opacity(0.5) : Color.green)
                        .frame(width: 7, height: 7)

                    Text("\(validItems.count) ready to export")
                        .font(PocketTypography.fieldLabel.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    Text("•")
                        .font(PocketTypography.meta)
                        .foregroundStyle(.tertiary)

                    Text("\(parseResult.skippedRows.count) skipped")
                        .font(parseResult.skippedRows.isEmpty ? PocketTypography.fieldLabel : PocketTypography.fieldLabel.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(parseResult.skippedRows.isEmpty ? Color.secondary : Color.orange)
                }

                Spacer(minLength: 8)

                if !viewModel.batchRawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(parseResult.detectedFormatDescription)
                        .font(PocketTypography.monoMeta)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(adaptivePillBackground)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                        )
                }
            }

            if !validItems.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(PocketTypography.meta)
                        .foregroundStyle(.tertiary)

                    Text(resolvedFilenamePreview)
                        .font(PocketTypography.monoMeta)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(adaptiveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }

    // MARK: - Output Format & CSV Caption Options

    private var formatOptionsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                formatPicker
                formatSpecLabel
                Spacer(minLength: 8)
                csvCaptionToggle
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    formatPicker
                    formatSpecLabel
                    Spacer(minLength: 4)
                }
                csvCaptionToggle
            }
        }
    }

    private var formatPicker: some View {
        Picker("Format", selection: $viewModel.batchExportFormat) {
            ForEach(QRBatchExportFormat.allCases) { format in
                Text(format.label).tag(format)
            }
        }
        .font(PocketTypography.control)
        .pickerStyle(.menu)
        .frame(maxWidth: 260)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(viewModel.isBatchExporting)
        .accessibilityLabel("Batch export format")
    }

    private var formatSpecLabel: some View {
        Text(formatSpecSummary)
            .font(PocketTypography.meta)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    private var csvCaptionToggle: some View {
        Toggle(isOn: $viewModel.batchUsePerRowCaption) {
            Text("Use CSV captions")
                .font(PocketTypography.fieldLabel)
        }
        .toggleStyle(.checkbox)
        .controlSize(.regular)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(viewModel.isBatchExporting)
        .help("Override Studio caption text when a CSV row includes a non-empty caption column")
    }

    // MARK: - Live Progress Bar

    private var liveProgressSection: some View {
        let completed = viewModel.batchProgress?.completed ?? 0
        let total = max(viewModel.batchProgress?.total ?? validItems.count, 1)
        let currentFilename = viewModel.batchProgress?.currentFilename ?? ""

        return VStack(alignment: .leading, spacing: 7) {
            ProgressView(value: Double(min(completed, total)), total: Double(total))
                .progressViewStyle(.linear)

            HStack(spacing: 6) {
                Text("Exporting \(completed) of \(total)")
                    .font(PocketTypography.fieldLabel)
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                if !currentFilename.isEmpty {
                    Text("— \(currentFilename)")
                        .font(PocketTypography.monoMeta)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(adaptiveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }

    // MARK: - Completion & Error Summary Banner

    private func resultBannerSection(report: QRBatchReport) -> some View {
        let isCleanSuccess = !report.wasCancelled && report.skippedRows.isEmpty && report.succeededCount > 0
        let accentColor: Color = isCleanSuccess ? .green : .orange
        let iconName = isCleanSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"

        let summaryTitle: String = {
            if report.wasCancelled {
                return "Cancelled after \(report.succeededCount) of \(report.totalAttempted)"
            }
            if !report.skippedRows.isEmpty {
                return "Exported \(report.succeededCount) • \(report.skippedRows.count) skipped"
            }
            let noun = report.succeededCount == 1 ? "QR code" : "QR codes"
            return "Exported \(report.succeededCount) \(noun)"
        }()

        return HStack(spacing: 10) {
            Image(systemName: iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(summaryTitle)
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(.primary)

                Text(report.outputFolderURL.lastPathComponent)
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Button {
                viewModel.revealBatchOutputFolder()
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
                    .font(PocketTypography.controlMedium)
                    .labelStyle(.titleAndIcon)
            }
            .controlSize(.regular)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Reveal exported QR codes folder in Finder")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(accentColor.opacity(colorScheme == .light ? 0.10 : 0.16))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(accentColor.opacity(colorScheme == .light ? 0.35 : 0.42), lineWidth: 1)
        )
    }

    private func skippedRowsSummarySection(rows: [QRBatchSkippedRow]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle.fill")
                    .font(PocketTypography.meta)
                    .foregroundStyle(.orange)
                Text("Skipped Rows (\(rows.count))")
                    .font(PocketTypography.fieldLabel.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(rows) { skipped in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("Row \(skipped.rowNumber):")
                                .font(PocketTypography.monoMeta)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: true, vertical: false)

                            Text(skipped.reason)
                                .font(PocketTypography.helper)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 38, maxHeight: 78)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(colorScheme == .light ? 0.07 : 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.orange.opacity(colorScheme == .light ? 0.28 : 0.34), lineWidth: 1)
        )
    }

    // MARK: - Footer Actions

    private var footerSection: some View {
        HStack(spacing: 10) {
            if viewModel.isBatchExporting {
                Spacer(minLength: 8)

                Button(role: .destructive) {
                    viewModel.cancelBatchExport()
                } label: {
                    Label("Cancel Export", systemImage: "xmark.circle")
                        .font(PocketTypography.controlMedium)
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .fixedSize(horizontal: true, vertical: false)
                .tint(.red)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Cancel batch QR export")
            } else {
                Button(viewModel.batchReport != nil ? "Done" : "Close") {
                    viewModel.isBatchSheetPresented = false
                }
                .font(PocketTypography.controlMedium)
                .controlSize(.large)
                .fixedSize(horizontal: true, vertical: false)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close batch export sheet")

                Spacer(minLength: 8)

                Button {
                    viewModel.chooseFolderAndStartBatchExport()
                } label: {
                    Label("Choose Folder & Export...", systemImage: "folder.badge.plus")
                        .font(PocketTypography.controlMedium)
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(validItems.isEmpty)
                .accessibilityLabel("Choose destination folder and export batch QR codes")
            }
        }
    }
}
