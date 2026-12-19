//
//  QRBatchExportTests.swift
//  PocketKitTests
//

import XCTest
import SwiftUI
import AppKit
@testable import PocketKitCore

final class QRBatchExportTests: XCTestCase {

    // MARK: - Helpers

    private func makeIsolatedTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKit-QRBatchExportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeIsolatedUserDefaults() throws -> (suiteName: String, defaults: UserDefaults) {
        let suiteName = "PocketKit.QRBatchExportTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (suiteName, defaults)
    }

    private func makeSolidLogoPNGData(
        width: Int = 32,
        height: Int = 32,
        color: NSColor = .systemBlue
    ) throws -> (image: NSImage, pngData: Data) {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: width,
                pixelsHigh: height,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 32
            )
        )
        for y in 0..<height {
            for x in 0..<width {
                rep.setColor(color, atX: x, y: y)
            }
        }
        let pngData = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return (image, pngData)
    }

    // MARK: - 1. RFC-4180 CSV + UTF-8 BOM + CRLF + Bengali/Unicode

    func testRFC4180CSVWithBOMQuotesEmbeddedNewlinesAndBengaliUnicode() {
        let rawCSV = "\u{FEFF}payload,filename,caption\r\n"
            + "\"https://example.com/?a=1,2&tag=\"\"vip\"\"\",promo-deal,\"Save \"\"20%\"\" Today\"\r\n"
            + "\"Line 1\r\nLine 2\",multiline-note,\"Multi\nLine Caption\"\r\n"
            + "\"https://example.com/বাংলা\",\"রাজশাহী-অফিস\",\"স্বাগতম বাংলা\"\r\n"

        let result = QRBatchParser.parse(rawCSV)

        XCTAssertTrue(result.skippedRows.isEmpty)
        XCTAssertEqual(result.detectedFormatDescription, "CSV (3 columns)")
        XCTAssertEqual(result.items.count, 3)

        // Row 2: Quoted commas + escaped double quotes `""` -> `"`
        XCTAssertEqual(result.items[0].rowNumber, 2)
        XCTAssertEqual(result.items[0].payload, "https://example.com/?a=1,2&tag=\"vip\"")
        XCTAssertEqual(result.items[0].sanitizedFilename, "promo-deal")
        XCTAssertEqual(result.items[0].caption, "Save \"20%\" Today")

        // Row 3 (spans physical lines 3-5 due to embedded CRLF in payload and LF in caption):
        // payload preserves newline, caption flattens to single line
        XCTAssertEqual(result.items[1].rowNumber, 3)
        XCTAssertEqual(result.items[1].payload, "Line 1\nLine 2")
        XCTAssertEqual(result.items[1].sanitizedFilename, "multiline-note")
        XCTAssertEqual(result.items[1].caption, "Multi Line Caption")

        // Row 6 (1-based physical starting source line after the 3-line record above):
        // Bengali / Unicode payload, filename, and caption preserved intact
        XCTAssertEqual(result.items[2].rowNumber, 6)
        XCTAssertEqual(result.items[2].payload, "https://example.com/বাংলা")
        XCTAssertEqual(result.items[2].sanitizedFilename, "রাজশাহী-অফিস")
        XCTAssertEqual(result.items[2].caption, "স্বাগতম বাংলা")
    }

    // MARK: - 2. Header vs Headerless CSV & Line-by-Line Detection

    func testHeaderMappingHeaderlessCSVAndLineByLineModeDetection() {
        // Case-insensitive reordered header row (`Label,Name,URL`)
        let reorderedHeaderCSV = """
        Label,Name,URL
        Scan Menu,table-01.png,https://cafe.example.com/menu/1
        Order Here,table-02,https://cafe.example.com/menu/2
        """
        let headerResult = QRBatchParser.parse(reorderedHeaderCSV)
        XCTAssertEqual(headerResult.detectedFormatDescription, "CSV (3 columns)")
        XCTAssertEqual(headerResult.items.count, 2)
        XCTAssertEqual(headerResult.items[0].payload, "https://cafe.example.com/menu/1")
        XCTAssertEqual(headerResult.items[0].sanitizedFilename, "table-01")
        XCTAssertEqual(headerResult.items[0].caption, "Scan Menu")
        XCTAssertEqual(headerResult.items[1].payload, "https://cafe.example.com/menu/2")
        XCTAssertEqual(headerResult.items[1].sanitizedFilename, "table-02")
        XCTAssertEqual(headerResult.items[1].caption, "Order Here")

        // Headerless 3-column CSV (`col0 = payload`, `col1 = filename`, `col2 = caption`)
        let headerlessCSV = """
        https://pocketkit.app/alpha,alpha-card,Alpha Badge
        https://pocketkit.app/beta,beta-card,Beta Badge
        """
        let headerlessResult = QRBatchParser.parse(headerlessCSV)
        XCTAssertEqual(headerlessResult.detectedFormatDescription, "CSV (3 columns)")
        XCTAssertEqual(headerlessResult.items.count, 2)
        XCTAssertEqual(headerlessResult.items[0].rowNumber, 1)
        XCTAssertEqual(headerlessResult.items[0].payload, "https://pocketkit.app/alpha")
        XCTAssertEqual(headerlessResult.items[0].sanitizedFilename, "alpha-card")
        XCTAssertEqual(headerlessResult.items[0].caption, "Alpha Badge")

        // Plain multi-line URLs — including an unquoted URL containing a comma — must stay Line-by-Line
        let lineByLineInput = """
        https://apple.com
        https://maps.example.com/?coords=23.8103,90.4125
        WIFI:S:PocketCafe;T:WPA;P:guest123;;
        """
        let lineResult = QRBatchParser.parse(lineByLineInput)
        XCTAssertEqual(lineResult.detectedFormatDescription, "Line-by-Line")
        XCTAssertEqual(lineResult.items.count, 3)
        XCTAssertEqual(lineResult.items[0].payload, "https://apple.com")
        XCTAssertEqual(lineResult.items[0].sanitizedFilename, "apple-com")
        XCTAssertNil(lineResult.items[0].caption)
        XCTAssertEqual(lineResult.items[1].payload, "https://maps.example.com/?coords=23.8103,90.4125")
        XCTAssertNil(lineResult.items[1].caption)
        XCTAssertEqual(lineResult.items[2].sanitizedFilename, "wifi-PocketCafe")
    }

    // MARK: - 3. Filename Sanitization, Grapheme Clamping & Case-Insensitive Deduplication

    func testFilenameSanitizationBengaliGraphemeClampingAndCaseInsensitiveDeduplication() {
        // Forbidden macOS/Finder/cross-platform characters & path traversal dots stripped cleanly
        XCTAssertEqual(
            QRBatchParser.sanitizeFilename("../..//Sales:Report\\2026*?\"<>|\tFinal.pdf"),
            "Sales-Report-2026-Final"
        )
        XCTAssertEqual(QRBatchParser.sanitizeFilename("..."), "")
        XCTAssertEqual(QRBatchParser.sanitizeFilename(".hidden-config"), "hidden-config")

        // Fallback slug generation when payload has only symbols/schemes
        XCTAssertEqual(QRBatchParser.deriveSlug(from: ":///?&=", fallbackIndex: 7), "qr-007")

        // Bengali multi-scalar conjunct + ZWJ/ZWNJ grapheme cluster clamping (strictly <= 60 Characters, valid UTF-8)
        let bengaliUnit = "ক্ষ\u{200D}ক্\u{200C}ষবাংলা" // Multi-scalar Bengali conjuncts with ZWJ & ZWNJ (>= 4 grapheme clusters)
        let longBengaliName = String(repeating: bengaliUnit, count: 20) // >= 80 grapheme clusters (> 60)
        XCTAssertGreaterThan(longBengaliName.count, QRBatchParser.maxFilenameCharacters)

        let clampedBengali = QRBatchParser.sanitizeFilename(longBengaliName)
        XCTAssertLessThanOrEqual(clampedBengali.count, QRBatchParser.maxFilenameCharacters)
        XCTAssertEqual(clampedBengali.count, QRBatchParser.maxFilenameCharacters)
        XCTAssertTrue(longBengaliName.hasPrefix(clampedBengali))
        XCTAssertFalse(clampedBengali.isEmpty)
        XCTAssertEqual(String(decoding: Data(clampedBengali.utf8), as: UTF8.self), clampedBengali)

        // Case-insensitive APFS deduplication: Promo, promo, promo -> Promo, promo-2, promo-3
        let deduped = QRBatchParser.deduplicateFilenames(["Promo", "promo", "promo", "PROMO-2"])
        XCTAssertEqual(deduped, ["Promo", "promo-2", "promo-3", "PROMO-2-2"])

        let csvCollisionInput = """
        payload,filename
        https://example.com/1,Promo
        https://example.com/2,promo
        https://example.com/3,promo
        """
        let parsedCollisions = QRBatchParser.parse(csvCollisionInput)
        XCTAssertEqual(
            parsedCollisions.items.map(\.sanitizedFilename),
            ["Promo", "promo-2", "promo-3"]
        )
    }

    // MARK: - 4. Invalid / Empty / Overlong (> 2,953 UTF-8 Bytes) Row Skipping

    func testInvalidEmptyAndOverlongRowsAreSkippedWithAccurateRowNumbers() {
        let asciiTooLong = String(repeating: "A", count: QRBatchParser.maxQRPayloadUTF8Bytes + 1) // 2,954 bytes
        let bengaliMultiByteTooLong = String(repeating: "বা", count: 600) // 1,200 chars * 3 UTF-8 bytes = 3,600 bytes (> 2,953)
        XCTAssertLessThan(bengaliMultiByteTooLong.count, QRBatchParser.maxQRPayloadUTF8Bytes)
        XCTAssertGreaterThan(bengaliMultiByteTooLong.utf8.count, QRBatchParser.maxQRPayloadUTF8Bytes)

        let mixedCSV = [
            "payload,filename,caption",
            "https://pocketkit.app/ok-1,valid-one,First",
            "   ,empty-payload,Should Skip",
            "\(asciiTooLong),too-long-ascii,Should Skip",
            "\(bengaliMultiByteTooLong),too-long-bengali,Should Skip",
            "https://pocketkit.app/ok-2,valid-two,Second"
        ].joined(separator: "\n")

        let result = QRBatchParser.parse(mixedCSV)

        // Valid sibling rows succeed without failing the batch
        XCTAssertEqual(result.items.count, 2)
        XCTAssertEqual(result.items[0].rowNumber, 2)
        XCTAssertEqual(result.items[0].sanitizedFilename, "valid-one")
        XCTAssertEqual(result.items[1].rowNumber, 6)
        XCTAssertEqual(result.items[1].sanitizedFilename, "valid-two")

        // Invalid rows are captured in skippedRows with exact 1-based line numbers & non-empty reasons
        XCTAssertEqual(result.skippedRows.count, 3)
        XCTAssertEqual(result.skippedRows[0].rowNumber, 3)
        XCTAssertEqual(result.skippedRows[0].reason, "Empty QR payload")

        XCTAssertEqual(result.skippedRows[1].rowNumber, 4)
        XCTAssertTrue(result.skippedRows[1].reason.contains("2,953 UTF-8 bytes"))

        XCTAssertEqual(result.skippedRows[2].rowNumber, 5)
        XCTAssertTrue(result.skippedRows[2].reason.contains("2,953 UTF-8 bytes"))
    }

    // MARK: - 5. End-to-End Export (PNG, SVG, Vector PDF sRGB/CMYK/Grayscale), History Isolation & Cooperative Cancel

    func testEndToEndBatchExportFormatsAndCooperativeCancellation() async throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (_, logoPNGData) = try makeSolidLogoPNGData(color: .systemIndigo)

        var snapshot = QRDesignSnapshot.default
        snapshot.outputDimension = 512
        snapshot.moduleStyle = .rounded
        snapshot.finderEyeStyle = .soft
        snapshot.centerMark.type = .image
        snapshot.centerMark.scale = 0.22

        let sampleItems: [QRBatchItem] = [
            QRBatchItem(
                rowNumber: 2,
                payload: "https://pocketkit.app/welcome",
                sanitizedFilename: "welcome-card",
                caption: "Scan & Visit"
            ),
            QRBatchItem(
                rowNumber: 3,
                payload: "https://example.com/বাংলা",
                sanitizedFilename: "বাংলা-অফিস",
                caption: "স্বাগতম"
            )
        ]

        // 5A. Verify PNG, SVG, and Vector PDF (sRGB, CMYK, Grayscale) outputs write valid non-empty files
        for format in QRBatchExportFormat.allCases {
            let formatDir = tempDir.appendingPathComponent("out-\(format.id)", isDirectory: true)

            let report = await QRBatchExporter.export(
                items: sampleItems,
                format: format,
                outputFolderURL: formatDir,
                designSnapshot: snapshot,
                logoImageData: logoPNGData,
                fallbackCaptionText: "Default Caption",
                usePerRowCaption: true
            )

            XCTAssertFalse(report.wasCancelled)
            XCTAssertEqual(report.totalAttempted, 2)
            XCTAssertEqual(report.succeededCount, 2)
            XCTAssertTrue(report.skippedRows.isEmpty)

            for item in sampleItems {
                let fileURL = formatDir.appendingPathComponent(
                    "\(item.sanitizedFilename).\(format.fileExtension)",
                    isDirectory: false
                )
                XCTAssertTrue(
                    FileManager.default.fileExists(atPath: fileURL.path),
                    "Expected exported file at \(fileURL.lastPathComponent) for format \(format.label)"
                )
                let data = try Data(contentsOf: fileURL)
                XCTAssertFalse(data.isEmpty)

                switch format {
                case .png:
                    let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
                    XCTAssertEqual(Array(data.prefix(8)), pngSignature)
                case .svg:
                    let svgText = try XCTUnwrap(String(data: data, encoding: .utf8))
                    XCTAssertTrue(svgText.contains("<svg"))
                    XCTAssertTrue(svgText.contains("</svg>"))
                    if let expectedCaption = item.caption {
                        let escapedExpected = expectedCaption.replacingOccurrences(of: "&", with: "&amp;")
                        XCTAssertTrue(svgText.contains(escapedExpected))
                    }
                case .pdfSRGB, .pdfCMYK, .pdfGrayscale:
                    let pdfHeader = String(decoding: data.prefix(5), as: UTF8.self)
                    XCTAssertEqual(pdfHeader, "%PDF-")
                }
            }
        }

        // 5B. Verify cooperative cancellation stops cleanly mid-batch with wasCancelled == true
        let manyItems = (1...24).map { idx in
            QRBatchItem(
                rowNumber: idx,
                payload: "https://pocketkit.app/batch-cancel-\(idx)",
                sanitizedFilename: String(format: "cancel-item-%02d", idx),
                caption: "Item \(idx)"
            )
        }
        let cancelDir = tempDir.appendingPathComponent("out-cancelled", isDirectory: true)

        let cancelTask = Task {
            await QRBatchExporter.export(
                items: manyItems,
                format: .png,
                outputFolderURL: cancelDir,
                designSnapshot: snapshot,
                logoImageData: logoPNGData
            ) { progress in
                if progress.completed == 3 {
                    withUnsafeCurrentTask { currentTask in
                        currentTask?.cancel()
                    }
                }
            }
        }

        let cancelledReport = await cancelTask.value
        XCTAssertTrue(cancelledReport.wasCancelled)
        XCTAssertEqual(cancelledReport.totalAttempted, manyItems.count)
        XCTAssertEqual(cancelledReport.succeededCount, 3)
        XCTAssertLessThan(cancelledReport.succeededCount, manyItems.count)
    }

    @MainActor
    func testViewModelBatchImportAndExportNeverFloodsQRHistory() async throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (suiteName, defaults) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let presetStore = QRStylePresetStore(
            baseDirectoryURL: tempDir.appendingPathComponent("Presets", isDirectory: true)
        )
        let historyStore = QRHistoryStore(
            baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)
        )

        let vm = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )

        let csvFileURL = tempDir.appendingPathComponent("batch-input.csv", isDirectory: false)
        try Data(QRCodeViewModel.sampleBatchCSVInput.utf8).write(to: csvFileURL, options: .atomic)

        XCTAssertTrue(vm.importBatchInput(from: csvFileURL))
        XCTAssertEqual(vm.batchParseResult.items.count, 4)

        let (logoImage, _) = try makeSolidLogoPNGData(color: .systemTeal)
        vm.logo = logoImage
        vm.batchExportFormat = .svg

        let outputDir = tempDir.appendingPathComponent("vm-export", isDirectory: true)
        vm.startBatchExport(to: outputDir)

        while vm.isBatchExporting {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        let report = try XCTUnwrap(vm.batchReport)
        XCTAssertFalse(report.wasCancelled)
        XCTAssertEqual(report.succeededCount, 4)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputDir.appendingPathComponent("বাংলা-অফিস.svg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputDir.appendingPathComponent("promo.svg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputDir.appendingPathComponent("Promo-2.svg").path))

        // Batch export MUST NOT flood QRHistoryStore
        XCTAssertTrue(vm.historyEntries.isEmpty)
        XCTAssertTrue(historyStore.loadEntries().isEmpty)
    }
}
