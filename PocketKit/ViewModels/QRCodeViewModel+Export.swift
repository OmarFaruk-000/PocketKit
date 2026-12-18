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
import UniformTypeIdentifiers

extension QRCodeViewModel {
    // MARK: - Export & Copy

    @MainActor
    func exportSVG() async -> Bool {
        guard let svgData else { return false }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code as SVG"
        panel.nameFieldStringValue = "QRCode.svg"

        return await withCheckedContinuation { continuation in
            panel.begin { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: false)
                    return
                }
                do {
                    try svgData.write(to: url, atomically: true, encoding: .utf8)
                    continuation.resume(returning: true)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    func copyToClipboard() -> Bool {
        guard let qrImage else { return false }
        PasteboardHelper.copy(image: qrImage)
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
            let decodedPayload = await Task.detached(priority: .userInitiated) {
                let didAccess = targetURL.startAccessingSecurityScopedResource()
                defer {
                    if didAccess {
                        targetURL.stopAccessingSecurityScopedResource()
                    }
                }
                return QRCodeService.decodeQRPayload(from: targetURL)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedPayload)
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
            let decodedPayload = await Task.detached(priority: .userInitiated) {
                QRCodeService.decodeQRPayload(from: cgImage)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedPayload)
            self.importTask = nil
        }
    }

    /// Decodes a QR payload from raw dropped image bytes asynchronously off the main actor.
    @MainActor
    func importQRImageData(_ data: Data) {
        importTask?.cancel()
        let imageData = data
        importTask = Task { @MainActor [weak self] in
            let decodedPayload = await Task.detached(priority: .userInitiated) {
                QRCodeService.decodeQRPayload(from: imageData)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedPayload)
            self.importTask = nil
        }
    }

    @MainActor
    private func handleDecodedImportResult(_ decodedPayload: String?) {
        guard let raw = decodedPayload,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            postFeedback("No QR code found in image", isError: true)
            return
        }

        let parsed = QRCodeService.parseRawPayload(raw)
        applyDecodedPayload(parsed)
        postFeedback(parsed.importConfirmationMessage, isError: false)
    }

    @MainActor
    private func applyDecodedPayload(_ parsed: QRDecodedImportPayload) {
        isSuppressingGeneration = true
        switch parsed {
        case .urlOrText(let text):
            selectedType = .urlText
            inputText = text
        case .wifi(let ssid, let password, let encryption, let isHidden):
            selectedType = .wifi
            wifiSSID = ssid
            wifiPassword = password
            wifiEncryption = encryption
            wifiIsHidden = isHidden
        case .contact(let name, let organization, let title, let phone, let email, let website, let address):
            selectedType = .vcard
            contactName = name
            contactOrganization = organization
            contactTitle = title
            contactPhone = phone
            contactEmail = email
            contactWebsite = website
            contactAddress = address
        }
        isSuppressingGeneration = false
        generateQRCode()
    }

    @MainActor
    func reportNoQRCodeFound() {
        postFeedback("No QR code found in image", isError: true)
    }

    // MARK: - PNG, Vector PDF & Share Preparation

    @MainActor
    func exportPNG() async -> Bool {
        guard let qrImage else { return false }
        let cachedPNGData = self.pngData

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code"
        panel.nameFieldStringValue = "QRCode.png"

        return await withCheckedContinuation { continuation in
            panel.begin { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: false)
                    return
                }
                if let cachedPNGData {
                    do {
                        try cachedPNGData.write(to: url, options: .atomic)
                        continuation.resume(returning: true)
                        return
                    } catch {
                        continuation.resume(returning: false)
                        return
                    }
                }
                let success = self.saveImage(qrImage, to: url)
                continuation.resume(returning: success)
            }
        }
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
        panel.nameFieldStringValue = colorSpace.defaultFileName

        return await withCheckedContinuation { continuation in
            panel.begin { response in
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
        }
    }

    /// Lightweight `Transferable` PNG representation for native SwiftUI `ShareLink`.
    var shareableQRPNG: ShareableQRPNG? {
        if let pngData {
            return ShareableQRPNG(pngData: pngData)
        }
        if let qrImage,
           let tiffData = qrImage.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           let encoded = bitmap.representation(using: .png, properties: [:]) {
            return ShareableQRPNG(pngData: encoded)
        }
        return nil
    }

    /// Writes the currently rendered high-resolution QR PNG to a sandbox-safe
    /// temporary file so macOS Share Sheet works 100% offline with AirDrop,
    /// Notes, Photos, Freeform, and Mail.
    @MainActor
    func prepareShareablePNGURL() -> URL? {
        let dataToWrite: Data?
        if let pngData {
            dataToWrite = pngData
        } else if let qrImage,
                  let tiffData = qrImage.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiffData) {
            dataToWrite = bitmap.representation(using: .png, properties: [:])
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

    private func saveImage(_ image: NSImage, to url: URL) -> Bool {
        guard let tiffData = image.tiffRepresentation,
              let bitmapImage = NSBitmapImageRep(data: tiffData),
              let pngData = bitmapImage.representation(using: .png, properties: [:]) else {
            return false
        }

        do {
            try pngData.write(to: url)
            return true
        } catch {
            return false
        }
    }
}
