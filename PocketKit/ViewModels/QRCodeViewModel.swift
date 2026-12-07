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

    private(set) var qrImage: NSImage?
    private(set) var pngData: Data?
    private let context = CIContext()

    var payload: String {
        switch selectedType {
        case .urlText:
            return inputText
        case .wifi:
            // WIFI:T:WPA;S:SSID;P:PASSWORD;H:true;;
            let encryption = wifiEncryption == "None" ? "nopass" : wifiEncryption
            return "WIFI:T:\(encryption);S:\(wifiSSID);P:\(wifiPassword);H:\(wifiIsHidden ? "true" : "false");;"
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
        let currentPayload = payload
        guard !currentPayload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            qrImage = nil
            pngData = nil
            return
        }

        let data = Data(currentPayload.utf8)
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue(correctionLevel.rawValue, forKey: "inputCorrectionLevel")

        guard let outputCIImage = filter.outputImage else {
            qrImage = nil
            pngData = nil
            return
        }

        // Colorize using CIFalseColor
        let colorFilter = CIFilter.falseColor()
        colorFilter.inputImage = outputCIImage
        colorFilter.color0 = CIColor(color: NSColor(foregroundColor)) ?? CIColor.black
        colorFilter.color1 = CIColor(color: NSColor(backgroundColor)) ?? CIColor.white

        guard let coloredImage = colorFilter.outputImage else {
            qrImage = nil
            pngData = nil
            return
        }

        // Scale to high-res
        let extent = coloredImage.extent
        let scale = outputDimension / extent.width
        let transformedImage = coloredImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        if let cgImage = context.createCGImage(transformedImage, from: transformedImage.extent) {
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: outputDimension, height: outputDimension))
            self.qrImage = nsImage

            let rep = NSBitmapImageRep(cgImage: cgImage)
            self.pngData = rep.representation(using: .png, properties: [:])
        } else {
            self.qrImage = nil
            self.pngData = nil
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

    private func saveImage(_ image: NSImage, to url: URL) {
        guard let tiffData = image.tiffRepresentation,
              let bitmapImage = NSBitmapImageRep(data: tiffData),
              let pngData = bitmapImage.representation(using: .png, properties: [:]) else {
            return
        }

        try? pngData.write(to: url)
    }
}
