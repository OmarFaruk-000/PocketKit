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
    var wifiEncryption: String = "WPA/WPA2" {
        didSet { generateQRCode() }
    }
    var wifiIsHidden: Bool = false {
        didSet { generateQRCode() }
    }

    // vCard
    var contactName: String = "" {
        didSet { generateQRCode() }
    }
    var contactOrganization: String = "" {
        didSet { generateQRCode() }
    }
    var contactTitle: String = "" {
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
    var contactAddress: String = "" {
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
        didSet {
            if logo != nil {
                correctionLevel = .high
            }
            generateQRCode()
        }
    }

    var isGenerating: Bool = false

    /// Non-intrusive validation message (capacity overflow etc.), shown under the preview.
    private(set) var validationMessage: String?

    /// Exact WCAG 2.x contrast ratio between foreground and background colors.
    var contrastRatio: Double {
        QRCodeService.shared.calculateContrastRatio(foreground: foregroundColor, background: backgroundColor)
    }

    /// True when foreground is darker than background (conventional, most-scannable polarity).
    var isForegroundDarkerThanBackground: Bool {
        QRCodeService.shared.calculateRelativeLuminance(of: foregroundColor)
            < QRCodeService.shared.calculateRelativeLuminance(of: backgroundColor)
    }

    /// Computed contrast label for UI.
    var contrastMessage: String {
        let ratio = contrastRatio
        let formatted = String(format: "%.1f", ratio)
        if ratio >= 4.5 {
            return isForegroundDarkerThanBackground
                ? "Scan Ready • High Contrast (\(formatted):1)"
                : "Inverted Colors • Some Scanners May Struggle"
        } else if ratio >= 3.0 {
            return isForegroundDarkerThanBackground
                ? "Moderate Contrast (\(formatted):1) • Test Scan"
                : "Inverted Colors • Some Scanners May Struggle"
        } else {
            return "Low Contrast (\(formatted):1) • May Fail to Scan"
        }
    }

    /// Color for contrast badge (Green/Amber/Red).
    var contrastColor: Color {
        if contrastRatio >= 4.5 && isForegroundDarkerThanBackground {
            return .green
        } else if contrastRatio >= 3.0 {
            return .orange
        } else {
            return .red
        }
    }

    func swapColors() {
        let oldForeground = foregroundColor
        foregroundColor = backgroundColor
        backgroundColor = oldForeground
    }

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
            return [contactName, contactPhone, contactEmail]
                .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    var payload: String {
        switch selectedType {
        case .urlText:
            return inputText
        case .wifi:
            let ssid = wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines)
            let escapedSSID = QRCodeService.escapeWifiString(ssid)
            if wifiEncryption == "None" {
                return "WIFI:T:nopass;S:\(escapedSSID);H:\(wifiIsHidden ? "true" : "false");;"
            }
            let encryption = wifiEncryption == "WPA/WPA2" ? "WPA" : wifiEncryption
            let escapedPassword = QRCodeService.escapeWifiString(wifiPassword)
            return "WIFI:T:\(encryption);S:\(escapedSSID);P:\(escapedPassword);H:\(wifiIsHidden ? "true" : "false");;"
        case .vcard:
            var lines = ["BEGIN:VCARD", "VERSION:3.0"]
            let name = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            let org = contactOrganization.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = contactTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let phone = contactPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let email = contactEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            let website = contactWebsite.trimmingCharacters(in: .whitespacesAndNewlines)
            let address = contactAddress.trimmingCharacters(in: .whitespacesAndNewlines)

            if !name.isEmpty {
                lines.append("\(QRCodeService.structuredNameLine(forFullName: name))")
                lines.append("FN:\(QRCodeService.escapeVCardString(name))")
            }
            if !org.isEmpty { lines.append("ORG:\(QRCodeService.escapeVCardString(org))") }
            if !title.isEmpty { lines.append("TITLE:\(QRCodeService.escapeVCardString(title))") }
            if !phone.isEmpty { lines.append("TEL:\(QRCodeService.escapeVCardString(phone))") }
            if !email.isEmpty { lines.append("EMAIL:\(QRCodeService.escapeVCardString(email))") }
            if !website.isEmpty { lines.append("URL:\(QRCodeService.escapeVCardString(website))") }
            if !address.isEmpty {
                // ADR: POBox;Extended;Street;Locality;Region;PostalCode;Country
                lines.append("ADR:;;\(QRCodeService.escapeVCardString(address));;;;")
            }
            lines.append("END:VCARD")
            return lines.joined(separator: "\r\n")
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
            validationMessage = nil
            return
        }

        let payloadBytes = payload.utf8.count
        let capacity = QRCodeService.byteCapacity(for: correctionLevel, hasLogo: logo != nil)
        guard payloadBytes <= capacity else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            validationMessage = "Content exceeds QR capacity for current error correction level"
            return
        }
        validationMessage = nil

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

    @MainActor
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

    @MainActor
    func selectLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            self.logo = NSImage(contentsOf: url)
            self.correctionLevel = .high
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
            wifiEncryption = "WPA/WPA2"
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
