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

    private(set) var qrImage: NSImage?
    private(set) var pngData: Data?
    private(set) var svgData: String?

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
            // Escape special characters for SSID/Password: \ , ; :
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
        guard isPayloadValid else {
            qrImage = nil
            pngData = nil
            svgData = nil
            return
        }

        let result = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: correctionLevel,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            dimension: outputDimension,
            margin: margin,
            logo: logo
        )

        self.qrImage = result.image
        self.pngData = result.data
        self.svgData = result.svgString
    }

    func exportSVG() {
        guard let svgData else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code as SVG"
        panel.nameFieldStringValue = "QRCode.svg"

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? svgData.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func copyToClipboard() {
        guard let qrImage else { return }
        PasteboardHelper.copy(image: qrImage)
    }

    func exportPNG() {
        guard let qrImage else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code"
        panel.nameFieldStringValue = "QRCode.png"

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            self.saveImage(qrImage, to: url)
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

    private func saveImage(_ image: NSImage, to url: URL) {
        guard let tiffData = image.tiffRepresentation,
              let bitmapImage = NSBitmapImageRep(data: tiffData),
              let pngData = bitmapImage.representation(using: .png, properties: [:]) else {
            return
        }

        try? pngData.write(to: url)
    }
}
