//
//  QRBatchModels.swift
//  PocketKit
//

import Foundation

// MARK: - Batch Input Mode

/// Explicit or automatic parsing mode for batch QR input text and files.
enum QRBatchInputMode: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto"
    case csv = "CSV"
    case lineByLine = "Line-by-Line"

    nonisolated var id: String { rawValue }
    nonisolated var label: String { rawValue }
}

// MARK: - Batch Export Output Format

/// Supported output formats for sequential batch QR code export, reusing the exact
/// CoreGraphics PNG, vector SVG, and calibrated vector PDF rendering pipelines.
enum QRBatchExportFormat: String, CaseIterable, Identifiable, Sendable {
    case png = "PNG Image"
    case svg = "SVG Vector"
    case pdfSRGB = "PDF — sRGB"
    case pdfCMYK = "PDF — CMYK (Print)"
    case pdfGrayscale = "PDF — Grayscale"

    nonisolated var id: String { rawValue }

    nonisolated var label: String { rawValue }

    nonisolated var fileExtension: String {
        switch self {
        case .png:
            return "png"
        case .svg:
            return "svg"
        case .pdfSRGB, .pdfCMYK, .pdfGrayscale:
            return "pdf"
        }
    }

    nonisolated var pdfColorSpace: QRPDFColorSpace? {
        switch self {
        case .png, .svg:
            return nil
        case .pdfSRGB:
            return .sRGB
        case .pdfCMYK:
            return .cmyk
        case .pdfGrayscale:
            return .grayscale
        }
    }
}

// MARK: - Parsed Batch Row & Validation Models

/// Validated, deduplicated batch QR export row ready for sequential rendering.
struct QRBatchItem: Identifiable, Sendable, Equatable {
    let id: UUID
    let rowNumber: Int
    let payload: String
    /// Sanitized, case-insensitively deduplicated base filename without file extension.
    let sanitizedFilename: String
    /// Optional per-row caption override from CSV input.
    let caption: String?

    nonisolated init(
        id: UUID = UUID(),
        rowNumber: Int,
        payload: String,
        sanitizedFilename: String,
        caption: String? = nil
    ) {
        self.id = id
        self.rowNumber = rowNumber
        self.payload = payload
        self.sanitizedFilename = sanitizedFilename
        self.caption = caption
    }
}

/// Details of an input row skipped during batch parsing or sequential export.
struct QRBatchSkippedRow: Identifiable, Sendable, Equatable {
    let id: UUID
    let rowNumber: Int
    let rawPreview: String
    let reason: String

    nonisolated init(
        id: UUID = UUID(),
        rowNumber: Int,
        rawPreview: String,
        reason: String
    ) {
        self.id = id
        self.rowNumber = rowNumber
        self.rawPreview = rawPreview
        self.reason = reason
    }
}

/// Pure, deterministic result of parsing raw CSV or line-by-line batch input.
struct QRBatchParseResult: Sendable, Equatable {
    nonisolated static let empty = QRBatchParseResult(
        items: [],
        skippedRows: [],
        detectedFormatDescription: "Line-by-Line"
    )

    let items: [QRBatchItem]
    let skippedRows: [QRBatchSkippedRow]
    let detectedFormatDescription: String

    nonisolated init(
        items: [QRBatchItem],
        skippedRows: [QRBatchSkippedRow],
        detectedFormatDescription: String
    ) {
        self.items = items
        self.skippedRows = skippedRows
        self.detectedFormatDescription = detectedFormatDescription
    }
}

// MARK: - Live Progress & Completion Report Models

/// Incremental progress snapshot emitted during sequential batch export.
struct QRBatchProgress: Sendable, Equatable {
    let completed: Int
    let total: Int
    let currentFilename: String

    nonisolated init(
        completed: Int,
        total: Int,
        currentFilename: String
    ) {
        self.completed = completed
        self.total = total
        self.currentFilename = currentFilename
    }
}

/// Final summary report produced when a batch export completes or is cancelled.
struct QRBatchReport: Sendable, Equatable {
    let outputFolderURL: URL
    let totalAttempted: Int
    let succeededCount: Int
    let skippedRows: [QRBatchSkippedRow]
    let wasCancelled: Bool

    nonisolated init(
        outputFolderURL: URL,
        totalAttempted: Int,
        succeededCount: Int,
        skippedRows: [QRBatchSkippedRow],
        wasCancelled: Bool
    ) {
        self.outputFolderURL = outputFolderURL
        self.totalAttempted = totalAttempted
        self.succeededCount = succeededCount
        self.skippedRows = skippedRows
        self.wasCancelled = wasCancelled
    }
}
