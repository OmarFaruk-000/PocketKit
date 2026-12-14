//
//  QRCodeService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit

final class QRCodeService {
    static let shared = QRCodeService()
    private let context = CIContext()

    private init() {}

    func generate(
        payload: String,
        correctionLevel: QRCorrectionLevel,
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        margin: CGFloat = 2,
        logo: NSImage? = nil
    ) -> (image: NSImage?, data: Data?, svgString: String?) {
        guard !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (nil, nil, nil)
        }

        let data = Data(payload.utf8)
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")

        // Force high correction if logo is present
        let effectiveLevel = logo != nil ? "H" : correctionLevel.rawValue
        filter.setValue(effectiveLevel, forKey: "inputCorrectionLevel")

        guard let outputCIImage = filter.outputImage else { return (nil, nil, nil) }

        // Colorize
        let colorFilter = CIFilter.falseColor()
        colorFilter.inputImage = outputCIImage
        colorFilter.color0 = CIColor(color: NSColor(foregroundColor)) ?? .black
        colorFilter.color1 = CIColor(color: NSColor(backgroundColor)) ?? .white

        guard let coloredImage = colorFilter.outputImage else { return (nil, nil, nil) }

        // Crisp nearest-neighbor rendering: draw the native-resolution (1px/module)
        // colored QR into the quiet-zone-inset rect with interpolation disabled, so
        // module edges stay pixel-sharp at 512/1024/2048/4096px output sizes.
        let moduleCount = outputCIImage.extent.width
        let totalModules = moduleCount + margin * 2
        guard let qrCGImage = context.createCGImage(coloredImage, from: coloredImage.extent) else { return (nil, nil, nil) }

        let pixelDimension = Int(dimension.rounded())
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelDimension,
            height: pixelDimension,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (NSImage(cgImage: qrCGImage, size: NSSize(width: dimension, height: dimension)), nil, nil) }

        ctx.interpolationQuality = .none
        let backgroundCG = (NSColor(backgroundColor).usingColorSpace(.sRGB) ?? .white).cgColor
        ctx.setFillColor(backgroundCG)
        ctx.fill(CGRect(x: 0, y: 0, width: pixelDimension, height: pixelDimension))

        let moduleSize = dimension / totalModules
        let qrRect = CGRect(
            x: margin * moduleSize,
            y: margin * moduleSize,
            width: moduleCount * moduleSize,
            height: moduleCount * moduleSize
        )
        ctx.draw(qrCGImage, in: qrRect)

        // Composite Logo using CGContext (thread-safe, no lockFocus)
        if let logo = logo {
            let layout = logoLayout(dimension: dimension)

            // Rounded backing pad matching the QR background color (total overlay <= 22%)
            let padPath = CGPath(roundedRect: layout.padRect, cornerWidth: layout.cornerRadius, cornerHeight: layout.cornerRadius, transform: nil)
            ctx.setFillColor(backgroundCG)
            ctx.addPath(padPath)
            ctx.fillPath()

            if let logoCGImage = logo.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                ctx.saveGState()
                let clipPath = CGPath(roundedRect: layout.logoRect, cornerWidth: layout.cornerRadius * 0.5, cornerHeight: layout.cornerRadius * 0.5, transform: nil)
                ctx.addPath(clipPath)
                ctx.clip()
                ctx.interpolationQuality = .none
                ctx.draw(logoCGImage, in: layout.logoRect)
                ctx.restoreGState()
            }
        }

        guard let finalCGImage = ctx.makeImage() else {
            return (NSImage(cgImage: qrCGImage, size: NSSize(width: dimension, height: dimension)), nil, nil)
        }
        let finalImage = NSImage(cgImage: finalCGImage, size: NSSize(width: dimension, height: dimension))

        let rep = NSBitmapImageRep(cgImage: finalCGImage)
        let pngData = rep.representation(using: .png, properties: [:])

        // Generate SVG
        let svgString = generateSVG(
            matrix: getQRMatrix(outputCIImage: outputCIImage),
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            dimension: dimension,
            margin: margin,
            logo: logo
        )

        return (finalImage, pngData, svgString)
    }

    /// Fraction of the QR canvas width occupied by the *entire* logo overlay
    /// (backing pad + logo). Kept <= 22% so finder/alignment patterns stay clear.
    static let maxLogoOverlayFraction: CGFloat = 0.22

    private struct LogoLayout {
        let logoRect: CGRect
        let padRect: CGRect
        let cornerRadius: CGFloat
    }

    /// Single source of truth for logo size in both PNG and SVG pipelines.
    private func logoLayout(dimension: CGFloat) -> LogoLayout {
        let padSize = dimension * Self.maxLogoOverlayFraction
        let padInset = padSize * 0.06
        let padRect = CGRect(
            x: (dimension - padSize) / 2,
            y: (dimension - padSize) / 2,
            width: padSize,
            height: padSize
        )
        let logoRect = padRect.insetBy(dx: padInset, dy: padInset)
        return LogoLayout(
            logoRect: logoRect,
            padRect: padRect,
            cornerRadius: padSize * 0.18
        )
    }

    private func getQRMatrix(outputCIImage: CIImage) -> [[Bool]] {
        let extent = outputCIImage.extent
        let width = Int(extent.width)
        let height = Int(extent.height)

        var matrix: [[Bool]] = Array(repeating: Array(repeating: false, count: width), count: height)

        // Render to bitmap to extract matrix
        let tempContext = CIContext()
        guard let cgImage = tempContext.createCGImage(outputCIImage, from: extent),
              let data = cgImage.dataProvider?.data else {
            return matrix
        }

        let pixels = CFDataGetBytePtr(data)
        let bytesPerRow = cgImage.bytesPerRow

        for y in 0..<height {
            for x in 0..<width {
                let byteIndex = y * bytesPerRow + x * 4
                let r = pixels?[byteIndex] ?? 255
                let g = pixels?[byteIndex + 1] ?? 255
                let b = pixels?[byteIndex + 2] ?? 255
                let luminance = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
                matrix[y][x] = luminance < 128
            }
        }

        return matrix
    }

    private func generateSVG(
        matrix: [[Bool]],
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        margin: CGFloat,
        logo: NSImage?
    ) -> String {
        let moduleCount = matrix.count
        let totalModules = moduleCount + Int(margin * 2)
        let moduleSize = dimension / CGFloat(totalModules)

        let fgColor = NSColor(foregroundColor).usingColorSpace(.sRGB) ?? .black
        let bgColor = NSColor(backgroundColor).usingColorSpace(.sRGB) ?? .white

        let fgHex = String(format: "#%02X%02X%02X",
            Int(fgColor.redComponent * 255),
            Int(fgColor.greenComponent * 255),
            Int(fgColor.blueComponent * 255)
        )

        let bgHex = String(format: "#%02X%02X%02X",
            Int(bgColor.redComponent * 255),
            Int(bgColor.greenComponent * 255),
            Int(bgColor.blueComponent * 255)
        )

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg width="\(dimension)" height="\(dimension)" viewBox="0 0 \(dimension) \(dimension)" xmlns="http://www.w3.org/2000/svg">
          <rect width="\(dimension)" height="\(dimension)" fill="\(bgHex)"/>
          <g>
        """

        // Generate path for QR modules
        var pathData = ""
        for y in 0..<moduleCount {
            for x in 0..<moduleCount {
                if matrix[y][x] {
                    let px = CGFloat(x + Int(margin)) * moduleSize
                    let py = CGFloat(y + Int(margin)) * moduleSize
                    pathData += "M\(px),\(py)h\(moduleSize)v\(moduleSize)h\(-moduleSize)z "
                }
            }
        }

        svg += "    <path d=\"\(pathData)\" fill=\"\(fgHex)\"/>"

        // Add logo if present — same layout as PNG (<= 22% overlay, background-colored
        // rounded pad) so SVG exports match the PNG preview 1:1.
        if let logo = logo {
            let layout = logoLayout(dimension: dimension)
            let base64 = logoToBase64(logo)
            if !base64.isEmpty {
                svg += """

            <rect x="\(layout.padRect.origin.x)" y="\(layout.padRect.origin.y)" width="\(layout.padRect.width)" height="\(layout.padRect.height)" rx="\(layout.cornerRadius)" fill="\(bgHex)"/>
            <image href="data:image/png;base64,\(base64)" x="\(layout.logoRect.origin.x)" y="\(layout.logoRect.origin.y)" width="\(layout.logoRect.width)" height="\(layout.logoRect.height)" preserveAspectRatio="xMidYMid meet"/>
            """
            }
        }

        svg += """
          </g>
        </svg>
        """

        return svg
    }

    private func logoToBase64(_ logo: NSImage) -> String {
        guard let tiffData = logo.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return ""
        }
        return pngData.base64EncodedString()
    }

    func calculateContrastRatio(foreground: Color, background: Color) -> Double {
        let fg = NSColor(foreground).usingColorSpace(.sRGB) ?? .black
        let bg = NSColor(background).usingColorSpace(.sRGB) ?? .white

        let fgLuminance = calculateLuminance(r: fg.redComponent, g: fg.greenComponent, b: fg.blueComponent)
        let bgLuminance = calculateLuminance(r: bg.redComponent, g: bg.greenComponent, b: bg.blueComponent)

        let lighter = max(fgLuminance, bgLuminance)
        let darker = min(fgLuminance, bgLuminance)

        return (lighter + 0.05) / (darker + 0.05)
    }

    private func calculateLuminance(r: CGFloat, g: CGFloat, b: CGFloat) -> CGFloat {
        func toLinear(_ c: CGFloat) -> CGFloat {
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b)
    }

    func calculateRelativeLuminance(of color: Color) -> CGFloat {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        return calculateLuminance(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }
}

extension QRCodeService {
    /// Wi-Fi QR spec (ZXing): escape `\ ; , : "` in SSID/password.
    /// Order matters — backslash first.
    static func escapeWifiString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ":", with: "\\:")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// vCard 3.0 (RFC 2426 §4): escape backslash, semicolon, comma, line breaks.
    static func escapeVCardString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
    }

    /// Safe UTF-8 byte budget per error-correction level. Keeps generated
    /// modules dense-but-scannable and gives a deterministic guardrail.
    static func byteCapacity(for level: QRCorrectionLevel, hasLogo: Bool) -> Int {
        if hasLogo || level == .high { return 1250 }
        return 2200
    }

    /// RFC 2426 §3.1.1 `N` structured name: `N:Family;Given;Additional;Prefix;Suffix`.
    /// A single word is treated as given name (`N:;Word;;;`); two or more words
    /// split first name(s) as given and last word as family.
    static func structuredNameLine(forFullName fullName: String) -> String {
        let words = fullName.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let family: String
        let given: String
        if words.count <= 1 {
            family = ""
            given = words.first ?? ""
        } else {
            family = words.last ?? ""
            given = words.dropLast().joined(separator: " ")
        }
        let familyEscaped = escapeVCardString(family)
        let givenEscaped = escapeVCardString(given)
        return "N:\(familyEscaped);\(givenEscaped);;;"
    }
}
