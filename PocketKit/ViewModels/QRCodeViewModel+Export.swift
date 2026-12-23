//
//  QRCodeViewModel+Export.swift
//  PocketKit
//
//  Export, clipboard copy, PDF/PNG/SVG saving, share preparation, raw payload copy,
//  and Vision QR image import/decode methods moved verbatim from QRCodeViewModel.swift.
//

import Foundation
import SwiftUI
import AppKit
import CoreGraphics
import UniformTypeIdentifiers

enum QRExportOutcome: Equatable, Sendable {
    case saved
    case cancelled
    case failed(String)
}

extension QRCodeViewModel {
    // MARK: - Mode-Aware Export Filenames

    /// Clean, filename-safe slug for the active QR template (`QR`, `WiFi`, `Contact`,
    /// `Email`, `Phone`, `SMS`, `Event`, `Location`, `WhatsApp`, or the selected Social platform).
    var exportFilenameSlug: String {
        switch selectedType {
        case .urlText:
            return "QR"
        case .wifi:
            return "WiFi"
        case .vcard:
            return "Contact"
        case .email:
            return "Email"
        case .phoneSMS:
            return phoneActionMode == .sms ? "SMS" : "Phone"
        case .event:
            return "Event"
        case .location:
            return "Location"
        case .whatsapp:
            return "WhatsApp"
        case .social:
            return socialPlatform.exportFilenameSlug
        }
    }

    func suggestedExportFileName(extension fileExtension: String, suffix: String? = nil) -> String {
        if let suffix, !suffix.isEmpty {
            return "PocketKit-\(exportFilenameSlug)-\(suffix).\(fileExtension)"
        }
        return "PocketKit-\(exportFilenameSlug).\(fileExtension)"
    }

    // MARK: - Export & Copy

    @MainActor
    func exportSVGOutcome() async -> QRExportOutcome {
        guard let svgData else {
            return .failed("No valid QR code to export")
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code as SVG"
        panel.nameFieldStringValue = suggestedExportFileName(extension: "svg")

        let outcome: QRExportOutcome = await withCheckedContinuation { continuation in
            let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: .cancelled)
                    return
                }
                do {
                    try svgData.write(to: url, atomically: true, encoding: .utf8)
                    continuation.resume(returning: .saved)
                } catch {
                    continuation.resume(returning: .failed("Failed to save SVG"))
                }
            }
            if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: hostWindow, completionHandler: handleResponse)
            } else {
                panel.begin(completionHandler: handleResponse)
            }
        }
        if outcome == .saved {
            recordCurrentQRInHistory()
        }
        return outcome
    }

    @MainActor
    func exportSVG() async -> Bool {
        await exportSVGOutcome() == .saved
    }

    @MainActor
    func copyToClipboard() -> Bool {
        guard let qrImage else { return false }
        PasteboardHelper.copy(image: qrImage)
        recordCurrentQRInHistory()
        return true
    }

    /// Copies the active mode's raw encoded QR payload to the general pasteboard
    /// and publishes a high-contrast confirmation toast.
    @discardableResult
    @MainActor
    func copyRawPayload() -> Bool {
        let raw = rawEncodedPayload
        guard !raw.isEmpty else { return false }
        PasteboardHelper.copy(text: raw)
        postFeedback("Copied Raw Payload", isError: false)
        return true
    }

    // MARK: - Import & Decode QR Image

    /// Opens a native image picker to import and decode a QR code image.
    @MainActor
    func openAndImportQRImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .gif, .webP, .bmp, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Import QR Code Image"
        panel.prompt = "Import"

        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.importQRImage(from: url)
        }
    }

    /// Decodes a QR image from a file URL asynchronously off the main actor, then
    /// switches mode and populates matching fields on the MainActor.
    @MainActor
    func importQRImage(from url: URL) {
        importTask?.cancel()
        let targetURL = url
        importTask = Task { @MainActor [weak self] in
            let decodedResult = await Task.detached(priority: .userInitiated) {
                let didAccess = targetURL.startAccessingSecurityScopedResource()
                defer {
                    if didAccess {
                        targetURL.stopAccessingSecurityScopedResource()
                    }
                }
                return QRCodeService.decodeQRResult(from: targetURL)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedResult)
            self.importTask = nil
        }
    }

    /// Decodes a QR payload from an in-memory `NSImage` asynchronously off the main actor,
    /// then switches mode and populates matching fields on the MainActor.
    @MainActor
    func importQRImage(_ image: NSImage) {
        importTask?.cancel()
        guard let cgImage = QRCodeService.extractCGImageForDecoding(from: image) else {
            postFeedback("No QR code found in image", isError: true)
            return
        }
        importTask = Task { @MainActor [weak self] in
            let decodedResult = await Task.detached(priority: .userInitiated) {
                QRCodeService.decodeQRResult(from: cgImage)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedResult)
            self.importTask = nil
        }
    }

    /// Decodes a QR payload from raw dropped image bytes asynchronously off the main actor.
    @MainActor
    func importQRImageData(_ data: Data) {
        importTask?.cancel()
        let imageData = data
        importTask = Task { @MainActor [weak self] in
            let decodedResult = await Task.detached(priority: .userInitiated) {
                QRCodeService.decodeQRResult(from: imageData)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedResult)
            self.importTask = nil
        }
    }

    @MainActor
    private func handleDecodedImportResult(_ decodedResult: QRDecodeImageResult?) {
        guard let decodedResult,
              !decodedResult.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            postFeedback("No QR code found in image", isError: true)
            return
        }

        let parsed = QRCodeService.parseRawPayload(decodedResult.payload)
        applyDecodedPayload(parsed)
        recordCurrentQRInHistory()
        let bannerMessage: String
        if decodedResult.totalDetectedCount > 1 {
            bannerMessage = "\(parsed.importConfirmationMessage) (1 of \(decodedResult.totalDetectedCount) QR codes found)"
        } else {
            bannerMessage = parsed.importConfirmationMessage
        }
        postFeedback(bannerMessage, isError: false)
    }

    @MainActor
    private func applyDecodedPayload(_ parsed: QRDecodedImportPayload) {
        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true
        switch parsed {
        case .urlOrText(let text):
            selectedType = .urlText
            inputText = text
        case .wifi(
            let ssid,
            let password,
            let encryption,
            let isHidden,
            let eapIdentity,
            let eapMethod,
            let eapPhase2Method,
            let eapAnonymousIdentity
        ):
            selectedType = .wifi
            wifiSSID = ssid
            wifiPassword = password
            wifiEncryption = encryption
            wifiIsHidden = isHidden
            wifiEAPIdentity = eapIdentity
            wifiEAPMethod = eapMethod
            wifiEAPPhase2Method = eapPhase2Method
            wifiEAPAnonymousIdentity = eapAnonymousIdentity
        case .contact(let contact):
            selectedType = .vcard
            applyContactPayload(contact)
        case .email(let email):
            selectedType = .email
            applyEmailPayload(email)
        case .phoneSMS(let phoneSMS):
            selectedType = .phoneSMS
            applyPhoneSMSPayload(phoneSMS)
        case .event(let event):
            selectedType = .event
            applyEventPayload(event)
        case .location(let location):
            selectedType = .location
            applyLocationPayload(location)
            locationMapFocusNonce &+= 1
        case .whatsapp(let whatsapp):
            selectedType = .whatsapp
            applyWhatsAppPayload(whatsapp)
        case .social(let social):
            selectedType = .social
            applySocialPayload(social)
        }
        isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            generateQRCode()
        }
    }

    @MainActor
    func reportNoQRCodeFound() {
        postFeedback("No QR code found in image", isError: true)
    }

    // MARK: - PNG, Vector PDF & Share Preparation

    @MainActor
    func exportPNGOutcome() async -> QRExportOutcome {
        guard let qrImage else {
            return .failed("No valid QR code to export")
        }
        let cachedPNGData = self.pngData

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code"
        panel.nameFieldStringValue = suggestedExportFileName(extension: "png")

        let outcome: QRExportOutcome = await withCheckedContinuation { continuation in
            let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: .cancelled)
                    return
                }
                if let cachedPNGData {
                    do {
                        try cachedPNGData.write(to: url, options: .atomic)
                        continuation.resume(returning: .saved)
                        return
                    } catch {
                        continuation.resume(returning: .failed("Failed to save PNG"))
                        return
                    }
                }
                let success = self.saveImage(qrImage, to: url)
                continuation.resume(returning: success ? .saved : .failed("Failed to save PNG"))
            }
            if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: hostWindow, completionHandler: handleResponse)
            } else {
                panel.begin(completionHandler: handleResponse)
            }
        }
        if outcome == .saved {
            recordCurrentQRInHistory()
        }
        return outcome
    }

    @MainActor
    func exportPNG() async -> Bool {
        await exportPNGOutcome() == .saved
    }

    @MainActor
    func savePDF(colorSpace: QRPDFColorSpace) async -> QRPDFExportOutcome {
        guard isPayloadValid, qrImage != nil else {
            return .failed("No valid QR code to export")
        }

        guard let job = QRCodeService.shared.preparePDFRenderJob(
            payload: payload,
            correctionLevel: correctionLevel,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            margin: margin,
            logo: activeCenterImage,
            style: styleOptions,
            autoBoostErrorCorrection: autoBoostErrorCorrectionForCenterMark,
            colorSpace: colorSpace
        ) else {
            return .failed("Failed to prepare Vector PDF")
        }

        let pdfData = await Task.detached(priority: .userInitiated) {
            QRCodeService.renderPDF(job: job)
        }.value

        guard let pdfData else {
            return .failed("Failed to generate Vector PDF")
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code as Vector PDF (\(colorSpace.shortName))"
        panel.nameFieldStringValue = suggestedExportFileName(
            extension: "pdf",
            suffix: colorSpace == .sRGB ? nil : colorSpace.shortName
        )

        let outcome: QRPDFExportOutcome = await withCheckedContinuation { continuation in
            let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: .cancelled)
                    return
                }
                do {
                    try pdfData.write(to: url, options: .atomic)
                    continuation.resume(returning: .saved(colorSpace))
                } catch {
                    continuation.resume(returning: .failed("Failed to save Vector PDF"))
                }
            }
            if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: hostWindow, completionHandler: handleResponse)
            } else {
                panel.begin(completionHandler: handleResponse)
            }
        }
        if case .saved = outcome {
            recordCurrentQRInHistory()
        }
        return outcome
    }

    /// Lightweight `Transferable` PNG representation backing native SwiftUI `ShareLink`
    /// and destination-safe drag out (Finder, Notes, Messages, Keynote, Figma, Freeform).
    var shareableQRPNG: ShareableQRPNG? {
        let filename = suggestedExportFileName(extension: "png")
        if let pngData {
            return ShareableQRPNG(pngData: pngData, suggestedFilename: filename)
        }
        if let qrImage, let encoded = Self.encodePNGData(from: qrImage) {
            return ShareableQRPNG(pngData: encoded, suggestedFilename: filename)
        }
        return nil
    }

    /// Encodes an `NSImage` into crisp PNG bytes.
    nonisolated static func encodePNGData(from image: NSImage) -> Data? {
        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let encoded = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        return encoded
    }

    /// Writes the currently rendered high-resolution QR PNG to a sandbox-safe
    /// temporary file so macOS Share Sheet works 100% offline with AirDrop,
    /// Notes, Photos, Freeform, and Mail.
    @MainActor
    func prepareShareablePNGURL() -> URL? {
        let dataToWrite: Data?
        if let pngData {
            dataToWrite = pngData
        } else if let qrImage {
            dataToWrite = Self.encodePNGData(from: qrImage)
        } else {
            dataToWrite = nil
        }

        guard let data = dataToWrite else { return nil }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKit-QR.png", isDirectory: false)
        do {
            try data.write(to: tempURL, options: .atomic)
            return tempURL
        } catch {
            return nil
        }
    }

    // MARK: - True Vector Print (⌘P)

    /// Generates single-page true-vector PDF data (`.sRGB`) for the current QR state.
    /// Used by `printQRCode()` and deterministic unit tests.
    @MainActor
    func makePrintPDFData(
        pageDimension: CGFloat = QRCodeService.defaultPDFPageDimension
    ) -> Data? {
        guard isPayloadValid else { return nil }
        let payloadBytes = payload.utf8.count
        let capacity = QRCodeService.byteCapacity(
            for: correctionLevel,
            hasLogo: isErrorCorrectionLocked
        )
        guard payloadBytes <= capacity else { return nil }

        return QRCodeService.shared.generatePDF(
            payload: payload,
            correctionLevel: correctionLevel,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            pageDimension: pageDimension,
            margin: margin,
            logo: activeCenterImage,
            style: styleOptions,
            autoBoostErrorCorrection: autoBoostErrorCorrectionForCenterMark,
            colorSpace: .sRGB
        )
    }

    /// Presents the native macOS Print dialog backed by a 100% vector PDF page so
    /// physical printers and "Save as PDF" stay infinitely sharp at any DPI.
    @MainActor
    func printQRCode() {
        guard let pdfData = makePrintPDFData(),
              let dataProvider = CGDataProvider(data: pdfData as CFData),
              let pdfDocument = CGPDFDocument(dataProvider),
              let pdfPage = pdfDocument.page(at: 1) else {
            postFeedback("Failed to prepare QR code for printing", isError: true)
            return
        }

        let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true

        let paperSize = printInfo.paperSize
        let imageable = printInfo.imageablePageBounds
        let printableSize: CGSize
        if imageable.width > 0, imageable.height > 0 {
            printableSize = imageable.size
            printInfo.leftMargin = max(0, imageable.minX)
            printInfo.rightMargin = max(0, paperSize.width - imageable.maxX)
            printInfo.bottomMargin = max(0, imageable.minY)
            printInfo.topMargin = max(0, paperSize.height - imageable.maxY)
        } else {
            printableSize = paperSize
        }

        let printView = QRVectorPrintView(
            frame: CGRect(origin: .zero, size: printableSize),
            pdfDocument: pdfDocument,
            pdfPage: pdfPage
        )

        let operation = NSPrintOperation(view: printView, printInfo: printInfo)
        operation.jobTitle = "PocketKit QR Code"
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true

        if let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow {
            let delegate = QRPrintOperationDelegate(viewModel: self)
            activePrintDelegate = delegate
            operation.runModal(
                for: hostWindow,
                delegate: delegate,
                didRun: #selector(QRPrintOperationDelegate.printOperationDidRun(_:success:contextInfo:)),
                contextInfo: nil
            )
        } else {
            if operation.run() {
                recordCurrentQRInHistory()
            }
        }
    }

    // MARK: - Clipboard QR Image Decode (⇧⌘V)

    /// Pure, deterministic helper validating that a local file URL refers to an image
    /// (`UTType.conforms(to: .image)`) and loading it as an `NSImage`.
    /// Handles Finder file-reference URLs (`file:///.file/id=...`) and security-scoped
    /// sandbox access, and returns `nil` cleanly for non-image URLs (such as `.txt` files),
    /// directories, non-file URLs, or unreadable files without throwing or crashing.
    nonisolated static func resolveImage(fromFileURL url: URL) -> NSImage? {
        guard url.isFileURL else { return nil }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        // Convert Finder file-reference URLs (`file:///.file/id=...`) to standard POSIX file URLs.
        let fileURL: URL = (url as NSURL).filePathURL ?? url.standardizedFileURL
        guard fileURL.isFileURL else { return nil }

        if let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey]) {
            if values.isDirectory == true {
                return nil
            }
            if let contentType = values.contentType {
                guard contentType.conforms(to: .image) else { return nil }
            } else {
                guard isImageFilenameExtension(fileURL.pathExtension) else { return nil }
            }
        } else {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue,
                  isImageFilenameExtension(fileURL.pathExtension) else {
                return nil
            }
        }

        if let image = NSImage(contentsOf: fileURL),
           image.size.width > 0,
           image.size.height > 0 {
            return image
        }
        if let data = try? Data(contentsOf: fileURL),
           let image = NSImage(data: data),
           image.size.width > 0,
           image.size.height > 0 {
            return image
        }
        return nil
    }

    private nonisolated static func isImageFilenameExtension(_ ext: String) -> Bool {
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else {
            return false
        }
        return type.conforms(to: .image)
    }

    /// Resolves the first valid image from an array of file URLs, returning `nil` if none match.
    nonisolated static func resolveImage(fromFileURLs urls: [URL]) -> NSImage? {
        for url in urls {
            if let image = resolveImage(fromFileURL: url) {
                return image
            }
        }
        return nil
    }

    /// Safely resolves an image from a pasteboard, supporting both copied image file URLs
    /// (e.g. Finder) and direct image pasteboard data (e.g. screenshots via ⌃⇧⌘4, browsers, Preview).
    @MainActor
    static func resolveImage(from pasteboard: NSPasteboard) -> NSImage? {
        // 1. Check copied file URLs first so Finder copies load the real image file rather than
        // a Finder icon, and non-image files (e.g. `.txt`) cleanly return `nil`.
        let fileURLOptions: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        if let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: fileURLOptions) as? [URL],
           !fileURLs.isEmpty {
            let imageFileURLOptions: [NSPasteboard.ReadingOptionKey: Any] = [
                .urlReadingFileURLsOnly: true,
                .urlReadingContentsConformToTypes: [UTType.image.identifier]
            ]
            if let imageURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: imageFileURLOptions) as? [URL],
               let image = resolveImage(fromFileURLs: imageURLs) {
                return image
            }
            return resolveImage(fromFileURLs: fileURLs)
        }

        // 2. Direct image pasteboard data (screenshots via ⌃⇧⌘4, Copy Image from Preview/browsers).
        if pasteboard.canReadObject(forClasses: [NSImage.self], options: nil),
           let image = NSImage(pasteboard: pasteboard),
           image.size.width > 0,
           image.size.height > 0 {
            return image
        }

        // 3. Raw PNG / TIFF pasteboard data fallback.
        for type in [NSPasteboard.PasteboardType.png, NSPasteboard.PasteboardType.tiff] {
            if let data = pasteboard.data(forType: type),
               let image = NSImage(data: data),
               image.size.width > 0,
               image.size.height > 0 {
                return image
            }
        }

        return nil
    }

    /// Reads an image from `NSPasteboard.general` (direct image or copied image file URL)
    /// and decodes it via the existing async Vision `importQRImage(_:)` pipeline.
    @MainActor
    func pasteAndDecodeQRImage() {
        guard let image = Self.resolveImage(from: .general) else {
            postFeedback("No image found on clipboard", isError: true)
            return
        }
        importQRImage(image)
    }

    private func saveImage(_ image: NSImage, to url: URL) -> Bool {
        guard let pngData = Self.encodePNGData(from: image) else {
            return false
        }

        do {
            try pngData.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

@MainActor
private final class QRPrintOperationDelegate: NSObject {
    private weak var viewModel: QRCodeViewModel?

    init(viewModel: QRCodeViewModel) {
        self.viewModel = viewModel
        super.init()
    }

    @objc func printOperationDidRun(
        _ operation: NSPrintOperation,
        success: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        guard let viewModel else { return }
        if viewModel.activePrintDelegate === self {
            viewModel.activePrintDelegate = nil
        }
        if success {
            viewModel.recordCurrentQRInHistory()
        }
    }
}

extension ShareableQRPNG {
    /// Returns the exact PNG bytes exported by both `FileRepresentation` and `DataRepresentation`.
    nonisolated func makePNGData() -> Data {
        pngData
    }
}

// MARK: - True Vector Print View

/// Lightweight `NSView` that renders page 1 of a `CGPDFDocument` directly into the
/// active print `CGContext`, centering and aspect-fitting cleanly with balanced margins
/// for both square and captioned portrait QR codes at native vector resolution.
private final class QRVectorPrintView: NSView {
    private let pdfDocument: CGPDFDocument
    private let pdfPage: CGPDFPage

    init(frame: NSRect, pdfDocument: CGPDFDocument, pdfPage: CGPDFPage) {
        self.pdfDocument = pdfDocument
        self.pdfPage = pdfPage
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { false }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: 1)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        bounds
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let pageBox = pdfPage.getBoxRect(.mediaBox)
        guard pageBox.width > 0, pageBox.height > 0,
              bounds.width > 0, bounds.height > 0 else {
            return
        }

        // Balanced margin inset (~6% of the shorter printable dimension, clamped to 24...48 pt)
        // for clean visual framing on both square and captioned portrait QR sheets.
        let inset = min(48, max(24, min(bounds.width, bounds.height) * 0.06))
        let targetRect = bounds.insetBy(dx: inset, dy: inset)
        guard targetRect.width > 0, targetRect.height > 0 else { return }

        let scale = min(targetRect.width / pageBox.width, targetRect.height / pageBox.height)
        let fittedWidth = pageBox.width * scale
        let fittedHeight = pageBox.height * scale
        let drawRect = CGRect(
            x: targetRect.midX - fittedWidth / 2,
            y: targetRect.midY - fittedHeight / 2,
            width: fittedWidth,
            height: fittedHeight
        )

        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: drawRect.minX, y: drawRect.minY)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -pageBox.minX, y: -pageBox.minY)
        ctx.drawPDFPage(pdfPage)
        ctx.restoreGState()
    }
}
