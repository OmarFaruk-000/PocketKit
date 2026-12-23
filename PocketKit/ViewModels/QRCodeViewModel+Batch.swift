//
//  QRCodeViewModel+Batch.swift
//  PocketKit
//

import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension QRCodeViewModel {
    // MARK: - Batch QR Export Orchestration

    nonisolated static let sampleBatchCSVInput: String = """
    payload,filename,caption
    https://apple.com,website,Visit Website
    "https://example.com/বাংলা","বাংলা-অফিস","স্বাগতম"
    "https://example.com/promo?tier=1,2",promo,Special Offer
    https://example.com/promo-vip,Promo,VIP Offer
    """

    /// Re-parses `batchRawInput` against the active Studio error-correction byte capacity
    /// and selected batch input mode.
    func refreshBatchParseResult() {
        batchParseResult = QRBatchParser.parse(
            batchRawInput,
            maxPayloadUTF8Bytes: activeBatchByteCapacity,
            mode: batchInputMode
        )
    }

    /// Non-blocking scanability warning derived from the active Studio design before batch export.
    var batchStyleScanabilityWarning: String? {
        if scanVerificationState == .failed {
            return "Active Studio style failed scan verification — batch QR codes may be hard to scan."
        }
        if !isTransparentBackground && contrastRatio < 4.5 {
            let formatted = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), contrastRatio)
            return "Low foreground/background contrast (\(formatted):1) — batch QR codes may be hard to scan."
        }
        if !isTransparentBackground && !isForegroundDarkerThanBackground {
            return "Light-on-dark colors detected — some camera scanners struggle with inverted QR codes."
        }
        if margin < 2 {
            return "Quiet zone is below 2 modules — increase margin for reliable scanning on dark or printed surfaces."
        }
        return nil
    }

    /// Presents the Batch QR Export sheet cleanly (triggered from `Export ▾` or `File → Batch Export QR Codes...` `⇧⌘B`).
    @MainActor
    func presentBatchExportSheet() {
        resignActiveTextFieldFocusIfNeeded()
        isHistoryPopoverPresented = false
        refreshBatchParseResult()
        isBatchSheetPresented = true
    }

    /// Populates `batchRawInput` with a 4-row sample showcasing RFC-4180 CSV headers,
    /// Bengali/Unicode text, quoted commas, and case-insensitive filename deduplication.
    @MainActor
    func loadBatchSampleInput() {
        guard !isBatchExporting else { return }
        batchRawInput = Self.sampleBatchCSVInput
    }

    /// Clears the batch editor input and resets any previous export report when idle.
    @MainActor
    func clearBatchInput() {
        guard !isBatchExporting else { return }
        batchRawInput = ""
        batchProgress = nil
        batchReport = nil
        batchErrorMessage = nil
    }

    /// Opens a native file picker allowing `.commaSeparatedText` and `.plainText` files
    /// and loads the selected file as UTF-8 text into `batchRawInput`.
    @MainActor
    func importBatchCSVFile() {
        guard !isBatchExporting else { return }

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .text]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "Import CSV or Text File"
        panel.prompt = "Import"

        let selectURL: (URL) -> Void = { [weak self] url in
            self?.importBatchInput(from: url)
        }

        if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: hostWindow) { response in
                guard response == .OK, let url = panel.url else { return }
                selectURL(url)
            }
        } else {
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                selectURL(url)
            }
        }
    }

    /// Reads a UTF-8 `.csv` or `.txt` file under security-scoped access into `batchRawInput`.
    @discardableResult
    @MainActor
    func importBatchInput(from url: URL) -> Bool {
        guard !isBatchExporting else { return false }

        let granted = url.startAccessingSecurityScopedResource()
        defer {
            if granted {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let data = try Data(contentsOf: url)
            guard let decoded = String(data: data, encoding: .utf8) else {
                let message = "Unable to read \"\(url.lastPathComponent)\" as UTF-8 text"
                batchErrorMessage = message
                postFeedback(message, isError: true)
                return false
            }
            batchRawInput = decoded
            batchErrorMessage = nil
            return true
        } catch {
            let message = "Unable to open \"\(url.lastPathComponent)\""
            batchErrorMessage = message
            postFeedback(message, isError: true)
            return false
        }
    }

    /// Opens a native folder selection panel and launches sequential batch QR export
    /// into the chosen destination directory.
    @MainActor
    func chooseFolderAndStartBatchExport() {
        guard !isBatchExporting, !batchParseResult.items.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.title = "Choose Destination Folder"
        panel.prompt = "Export Here"

        let startInFolder: (URL) -> Void = { [weak self] folderURL in
            self?.startBatchExport(to: folderURL)
        }

        if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: hostWindow) { response in
                guard response == .OK, let folderURL = panel.url else { return }
                startInFolder(folderURL)
            }
        } else {
            panel.begin { response in
                guard response == .OK, let folderURL = panel.url else { return }
                startInFolder(folderURL)
            }
        }
    }

    /// Captures immutable `Sendable` Studio design state on `@MainActor` and executes
    /// sequential `autoreleasepool` batch export off `@MainActor` while keeping
    /// security-scoped folder access alive for the full lifetime of the task.
    @MainActor
    func startBatchExport(to folderURL: URL) {
        guard !isBatchExporting else { return }
        refreshBatchParseResult()
        let parseSnapshot = batchParseResult
        guard !parseSnapshot.items.isEmpty else { return }

        // Capture strictly Sendable inputs before launching detached background work
        let itemsToExport = parseSnapshot.items
        let parseSkippedRows = parseSnapshot.skippedRows
        let selectedFormat = batchExportFormat
        let designSnapshot = captureDesignSnapshot(includeCenterMark: true)
        let logoImageData: Data? = if designSnapshot.centerMark.type == .image,
                                      let activeLogo = activeCenterImage {
            QRHistoryStore.encodePNGData(from: activeLogo) ?? Self.encodePNGData(from: activeLogo)
        } else {
            nil
        }
        let fallbackCaption = captionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let usePerRowCaption = batchUsePerRowCaption

        batchErrorMessage = nil
        batchReport = nil
        isBatchExporting = true
        if let firstItem = itemsToExport.first {
            batchProgress = QRBatchProgress(
                completed: 0,
                total: itemsToExport.count,
                currentFilename: "\(firstItem.sanitizedFilename).\(selectedFormat.fileExtension)"
            )
        } else {
            batchProgress = nil
        }

        var lastUIUpdateUptimeNs: UInt64 = 0
        let minUIIntervalNs: UInt64 = 25_000_000

        let deliverProgressOnMain: @MainActor @Sendable (QRBatchProgress) -> Void = { [weak self] progress in
            guard let self, self.isBatchExporting else { return }
            let now = DispatchTime.now().uptimeNanoseconds
            let isMilestone = progress.completed <= 1 || progress.completed >= progress.total
            if isMilestone || (now - lastUIUpdateUptimeNs >= minUIIntervalNs) {
                lastUIUpdateUptimeNs = now
                self.batchProgress = progress
            }
        }

        batchExportTask = Task { @MainActor [weak self] in
            let granted = folderURL.startAccessingSecurityScopedResource()
            defer {
                if granted {
                    folderURL.stopAccessingSecurityScopedResource()
                }
            }

            let workerTask = Task.detached(priority: .userInitiated) {
                await QRBatchExporter.export(
                    items: itemsToExport,
                    format: selectedFormat,
                    outputFolderURL: folderURL,
                    designSnapshot: designSnapshot,
                    logoImageData: logoImageData,
                    fallbackCaptionText: fallbackCaption,
                    usePerRowCaption: usePerRowCaption
                ) { progress in
                    Task { @MainActor in
                        deliverProgressOnMain(progress)
                    }
                }
            }

            let exportReport = await withTaskCancellationHandler {
                await workerTask.value
            } onCancel: {
                workerTask.cancel()
            }

            guard let self else { return }
            let mergedSkipped = (parseSkippedRows + exportReport.skippedRows)
                .sorted { $0.rowNumber < $1.rowNumber }

            self.batchReport = QRBatchReport(
                outputFolderURL: exportReport.outputFolderURL,
                totalAttempted: exportReport.totalAttempted,
                succeededCount: exportReport.succeededCount,
                skippedRows: mergedSkipped,
                wasCancelled: exportReport.wasCancelled
            )
            self.isBatchExporting = false
            self.batchProgress = nil
            self.batchExportTask = nil
        }
    }

    /// Cooperatively cancels the active batch export task while preserving partial report summary.
    @MainActor
    func cancelBatchExport() {
        batchExportTask?.cancel()
    }

    /// Opens the exported output folder directly in Finder.
    @MainActor
    func revealBatchOutputFolder() {
        guard let folderURL = batchReport?.outputFolderURL else { return }
        NSWorkspace.shared.open(folderURL)
    }
}

