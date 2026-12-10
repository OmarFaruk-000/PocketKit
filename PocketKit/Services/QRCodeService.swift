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

        // Scale - account for margin (quiet zone)
        let moduleCount = outputCIImage.extent.width
        let totalModules = moduleCount + margin * 2
        let scale = dimension / totalModules
        let transform = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: margin, y: margin)
        let translatedImage = coloredImage.transformed(by: transform)

        // Render CIImage to CGImage
        guard let qrCGImage = context.createCGImage(translatedImage, from: translatedImage.extent) else { return (nil, nil, nil) }

        // Composite Logo using CGContext (Thread-safe)
        let finalImage: NSImage
        if let logo = logo {
            let logoSize = dimension * 0.22
            let logoRect = CGRect(
                x: (dimension - logoSize) / 2,
                y: (dimension - logoSize) / 2,
                width: logoSize,
                height: logoSize
            )

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: Int(dimension),
                height: Int(dimension),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return (NSImage(cgImage: qrCGImage, size: NSSize(width: dimension, height: dimension)), nil, nil) }

            ctx.draw(qrCGImage, in: CGRect(x: 0, y: 0, width: dimension, height: dimension))

            // White backing for logo
            let padding: CGFloat = 8
            let paddedRect = logoRect.insetBy(dx: -padding, dy: -padding)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(paddedRect)

            // Draw logo
            if let logoCGImage = logo.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                ctx.draw(logoCGImage, in: logoRect)
            }

            if let finalCGImage = ctx.makeImage() {
                finalImage = NSImage(cgImage: finalCGImage, size: NSSize(width: dimension, height: dimension))
            } else {
                finalImage = NSImage(cgImage: qrCGImage, size: NSSize(width: dimension, height: dimension))
            }
        } else {
            finalImage = NSImage(cgImage: qrCGImage, size: NSSize(width: dimension, height: dimension))
        }

        let rep = NSBitmapImageRep(cgImage: finalImage.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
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
                let alpha = pixels?[byteIndex + 3] ?? 0
                matrix[y][x] = alpha > 128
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

        // Add logo if present
        if let logo = logo {
            let logoSize = dimension * 0.25
            let logoX = (dimension - logoSize) / 2
            let logoY = (dimension - logoSize) / 2

            // White backing
            svg += """
            <rect x="\(logoX - 4)" y="\(logoY - 4)" width="\(logoSize + 8)" height="\(logoSize + 8)" fill="white"/>
            <image href="data:image/png;base64,\(logoToBase64(logo))" x="\(logoX)" y="\(logoY)" width="\(logoSize)" height="\(logoSize)"/>
            """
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
}

extension QRCodeService {
    static func escapeWifiString(_ string: String) -> String {
        return string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ":", with: "\\:")
    }
}
