//
//  QRCodeViewModel.swift
//  PocketKit
//

import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit
import UniformTypeIdentifiers

@Observable
final class QRCodeViewModel {
    var selectedType: QRType = .urlText {
        didSet { generateQRCode() }
    }

    // URL / Text
    var inputText: String = "https://apple.com" {
        didSet { generateQRCode() }
    }

    // Wi-Fi
    var wifiSSID: String = "" {
        didSet { generateQRCode() }
    }
    var wifiPassword: String = "" {
        didSet { generateQRCode() }
    }
    var wifiEncryption: String = "WPA" {
        didSet { generateQRCode() }
    }
    var wifiIsHidden: Bool = false {
        didSet { generateQRCode() }
    }

    // vCard
    var contactName: String = "" {
        didSet { generateQRCode() }
    }
    var contactPhone: String = "" {
        didSet { generateQRCode() }
    }
    var contactEmail: String = "" {
        didSet { generateQRCode() }
    }
    var contactWebsite: String = "" {
        didSet { generateQRCode() }
    }

    var foregroundColor: Color = .black {
        didSet { generateQRCode() }
    }
    var backgroundColor: Color = .white {
        didSet { generateQRCode() }
    }
    var correctionLevel: QRCorrectionLevel = .medium {
        didSet { generateQRCode() }
    }
    var outputDimension: CGFloat = 1024
    var margin: CGFloat = 2 {
        didSet { generateQRCode() }
    }

    var logo: NSImage? {
        didSet { generateQRCode() }
    }

    var isGenerating: Bool = false

    private(set) var qrImage: NSImage?
    private(set) var pngData: Data?
    private(set) var svgData: String?

    private var generationCounter: UInt64 = 0

    private var isPayloadValid: Bool {
        switch selectedType {
        case .urlText:
            return !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .wifi:
            return !wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .vcard:
            return !contactName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var payload: String {
        switch selectedType {
        case .urlText:
            return inputText
        case .wifi:
            let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\")
                                        .replacingOccurrences(of: ",", with: "\\,")
                                        .replacingOccurrences(of: ";", with: "\\;")
                                        .replacingOccurrences(of: ":", with: "\\:") }
            let encryption = wifiEncryption == "None" ? "nopass" : wifiEncryption
            return "WIFI:T:\(encryption);S:\(esc(wifiSSID));P:\(esc(wifiPassword));H:\(wifiIsHidden ? "true" : "false");;"
        case .vcard:
            return """
            BEGIN:VCARD
            VERSION:3.0
            FN:\(contactName)
            TEL:\(contactPhone)
            EMAIL:\(contactEmail)
            URL:\(contactWebsite)
            END:VCARD
            """
        }
    }

    init() {
        generateQRCode()
    }

    func generateQRCode() {
        // Increment counter immediately to invalidate previous tasks
        let currentGeneration = generationCounter + 1
        generationCounter = currentGeneration

        guard isPayloadValid else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            return
        }

        isGenerating = true

        let payload = self.payload
        let correctionLevel = self.correctionLevel
        let foregroundColor = self.foregroundColor
        let backgroundColor = self.backgroundColor
        let dimension = self.outputDimension
        let margin = self.margin
        let logo = self.logo

        Task.detached(priority: .userInitiated) {
            let result = await QRCodeService.shared.generate(
                payload: payload,
                correctionLevel: correctionLevel,
                foregroundColor: foregroundColor,
                backgroundColor: backgroundColor,
                dimension: dimension,
                margin: margin,
                logo: logo
            )

            await MainActor.run {
                guard self.generationCounter == currentGeneration else { return }
                self.qrImage = result.image
                self.pngData = result.data
                self.svgData = result.svgString
                self.isGenerating = false
            }
        }
    }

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

    func exportPNG() async -> Bool {
        guard let qrImage else { return false }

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
                let success = self.saveImage(qrImage, to: url)
                continuation.resume(returning: success)
            }
        }
    }

    func selectLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            self.logo = NSImage(contentsOf: url)
        }
    }

    func removeLogo() {
        self.logo = nil
    }

    func applySample() {
        switch selectedType {
        case .urlText:
            inputText = "https://apple.com"
        case .wifi:
            wifiSSID = "MyWiFi"
            wifiPassword = "password123"
            wifiEncryption = "WPA"
            wifiIsHidden = false
        case .vcard:
            contactName = "John Doe"
            contactPhone = "123-456-7890"
            contactEmail = "john.doe@example.com"
            contactWebsite = "https://example.com"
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
