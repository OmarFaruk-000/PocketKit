//
//  QRCodeQuickActionsTests.swift
//  PocketKitTests
//

import XCTest
import SwiftUI
import AppKit
import CoreGraphics
import UniformTypeIdentifiers
@testable import PocketKitCore

final class QRCodeQuickActionsTests: XCTestCase {

    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    // MARK: - 1. Destination-Safe Drag Out (`ShareableQRPNG`)

    @MainActor
    func testShareableQRPNGProducesValidPNGSignature() throws {
        let generated = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/quick-actions",
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512
        )

        let rawPNGData = try XCTUnwrap(generated.data, "Expected rendered QR PNG data")
        let renderedImage = try XCTUnwrap(generated.image, "Expected rendered QR NSImage")

        let shareable = ShareableQRPNG(pngData: rawPNGData)
        XCTAssertEqual(shareable.suggestedFilename, "PocketKit-QR.png")

        let exportedPNGBytes = shareable.makePNGData()
        XCTAssertEqual(exportedPNGBytes, shareable.pngData)
        XCTAssertGreaterThan(exportedPNGBytes.count, Self.pngSignature.count)
        XCTAssertEqual(Array(exportedPNGBytes.prefix(8)), Self.pngSignature)

        // Verify fallback NSImage-to-PNG encoding also produces valid PNG bytes.
        let fallbackPNGData = try XCTUnwrap(QRCodeViewModel.encodePNGData(from: renderedImage))
        let fallbackShareable = ShareableQRPNG(pngData: fallbackPNGData)
        let fallbackBytes = fallbackShareable.makePNGData()
        XCTAssertGreaterThan(fallbackBytes.count, Self.pngSignature.count)
        XCTAssertEqual(Array(fallbackBytes.prefix(8)), Self.pngSignature)
    }

    // MARK: - 2. True Vector Print PDF Generation (Square & Captioned)

    @MainActor
    func testVectorPrintPDFDataForSquareAndCaptionedQRCodes() throws {
        let viewModel = QRCodeViewModel()
        viewModel.selectedType = .urlText
        viewModel.inputText = "https://pocketkit.app/vector-print"
        viewModel.captionText = ""

        // Square QR vector PDF
        let squarePDFData = try XCTUnwrap(
            viewModel.makePrintPDFData(),
            "Expected non-nil vector PDF data for square QR code"
        )
        let squareProvider = try XCTUnwrap(CGDataProvider(data: squarePDFData as CFData))
        let squareDocument = try XCTUnwrap(CGPDFDocument(squareProvider))
        XCTAssertEqual(squareDocument.numberOfPages, 1)

        let squarePage = try XCTUnwrap(squareDocument.page(at: 1))
        let squareBox = squarePage.getBoxRect(.mediaBox)
        XCTAssertGreaterThan(squareBox.width, 0)
        XCTAssertGreaterThan(squareBox.height, 0)
        XCTAssertEqual(squareBox.width, squareBox.height, accuracy: 0.01)

        // Captioned portrait QR vector PDF
        viewModel.captionText = "Scan to Visit PocketKit"
        let captionedPDFData = try XCTUnwrap(
            viewModel.makePrintPDFData(),
            "Expected non-nil vector PDF data for captioned QR code"
        )
        let captionedProvider = try XCTUnwrap(CGDataProvider(data: captionedPDFData as CFData))
        let captionedDocument = try XCTUnwrap(CGPDFDocument(captionedProvider))
        XCTAssertEqual(captionedDocument.numberOfPages, 1)

        let captionedPage = try XCTUnwrap(captionedDocument.page(at: 1))
        let captionedBox = captionedPage.getBoxRect(.mediaBox)
        XCTAssertGreaterThan(captionedBox.width, 0)
        XCTAssertGreaterThan(captionedBox.height, squareBox.width)
        XCTAssertGreaterThan(captionedBox.height, squareBox.height)

        // Empty payload must return nil cleanly
        viewModel.inputText = ""
        XCTAssertNil(viewModel.makePrintPDFData())
    }

    // MARK: - 3. Pure Clipboard / Image URL Resolution Helper

    @MainActor
    func testResolveImageFromFileURLReturnsNilForNonImageURLs() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let uniquePrefix = "PocketKitQuickActions-\(UUID().uuidString)"

        // Real `.txt` file on disk
        let txtURL = tempDir.appendingPathComponent("\(uniquePrefix).txt")
        try Data("plain text, not an image".utf8).write(to: txtURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: txtURL) }

        XCTAssertNil(QRCodeViewModel.resolveImage(fromFileURL: txtURL))
        XCTAssertNil(QRCodeViewModel.resolveImage(fromFileURLs: [txtURL]))

        // Directory URL
        XCTAssertNil(QRCodeViewModel.resolveImage(fromFileURL: tempDir))

        // Non-file URL
        let webURL = try XCTUnwrap(URL(string: "https://pocketkit.app/image.png"))
        XCTAssertNil(QRCodeViewModel.resolveImage(fromFileURL: webURL))

        // Missing file URL with `.png` extension
        let missingPNGURL = tempDir.appendingPathComponent("\(uniquePrefix)-missing.png")
        XCTAssertNil(QRCodeViewModel.resolveImage(fromFileURL: missingPNGURL))

        // Positive check: real `.png` file on disk resolves cleanly
        let generated = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/clipboard-decode",
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 256
        )
        let pngData = try XCTUnwrap(generated.data)
        let pngURL = tempDir.appendingPathComponent("\(uniquePrefix).png")
        try pngData.write(to: pngURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: pngURL) }

        XCTAssertNotNil(QRCodeViewModel.resolveImage(fromFileURL: pngURL))
        XCTAssertNotNil(QRCodeViewModel.resolveImage(fromFileURLs: [txtURL, pngURL]))
    }
}
