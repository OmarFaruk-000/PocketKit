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

struct QRScanVerificationResult: Equatable, Sendable {
    let isDecodable: Bool
    let decodedPayload: String?
    let matchesExpectedPayload: Bool

    var isVerified: Bool {
        isDecodable && matchesExpectedPayload
    }
}

final class QRCodeService {
    static let shared = QRCodeService()
    private let context = CIContext()

    // Optically calibrated Dots & Circle finder geometry shared 1:1 by CoreGraphics PNG and SVG
    static let dotModuleDiameterFraction: CGFloat = 0.95
    static let circleFinderOuterRadiusModules: CGFloat = 3.5
    static let circleFinderRingWidthModules: CGFloat = 1.08
    static let circleFinderPupilDiameterModules: CGFloat = 3.15

    /// Fraction of the QR canvas width occupied by the default logo overlay
    /// (retained for backward compatibility with existing tests).
    static let maxLogoOverlayFraction: CGFloat = 0.22

    private init() {}

    enum ResolvedCenterMark {
        case customImage(CGImage)
        case symbol(CGImage)

        var cgImage: CGImage {
            switch self {
            case .customImage(let image), .symbol(let image):
                return image
            }
        }

        var isSymbol: Bool {
            if case .symbol = self { return true }
            return false
        }
    }

    func generate(
        payload: String,
        correctionLevel: QRCorrectionLevel,
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        margin: CGFloat = 2,
        logo: NSImage? = nil,
        style: QRStyleOptions = .default,
        autoBoostErrorCorrection: Bool = true
    ) -> (image: NSImage?, data: Data?, svgString: String?) {
        guard !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (nil, nil, nil)
        }

        let pixelDimension = Int(dimension.rounded())
        guard pixelDimension > 0 else { return (nil, nil, nil) }

        let fgNSColor = NSColor(foregroundColor).usingColorSpace(.sRGB) ?? .black
        let centerMark = resolveCenterMark(
            logo: logo,
            symbolName: style.centerSymbolName,
            tintColor: fgNSColor,
            dimension: dimension,
            scale: style.centerScale
        )

        let data = Data(payload.utf8)
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")

        // Force high correction when a center mark is present and auto-boost is active
        let effectiveLevel = (autoBoostErrorCorrection && centerMark != nil) ? "H" : correctionLevel.rawValue
        filter.setValue(effectiveLevel, forKey: "inputCorrectionLevel")

        guard let outputCIImage = filter.outputImage else { return (nil, nil, nil) }

        let matrix = getQRMatrix(outputCIImage: outputCIImage)
        guard !matrix.isEmpty else { return (nil, nil, nil) }

        let captionLayout = computeCaptionLayout(
            for: style,
            qrDimension: CGFloat(pixelDimension)
        )

        guard let finalCGImage = renderCGImage(
            matrix: matrix,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            dimension: dimension,
            pixelDimension: pixelDimension,
            margin: margin,
            centerMark: centerMark,
            captionLayout: captionLayout,
            style: style
        ) else {
            return (nil, nil, nil)
        }

        let outputHeight = dimension + (captionLayout?.bandHeight ?? 0)
        let finalImage = NSImage(cgImage: finalCGImage, size: NSSize(width: dimension, height: outputHeight))
        let rep = NSBitmapImageRep(cgImage: finalCGImage)
        let pngData = rep.representation(using: .png, properties: [:])

        let svgString = generateSVG(
            matrix: matrix,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            dimension: dimension,
            margin: margin,
            centerMark: centerMark,
            captionLayout: captionLayout,
            style: style
        )

        return (finalImage, pngData, svgString)
    }

    // MARK: - QR Matrix Extraction (1px per module)

    private func getQRMatrix(outputCIImage: CIImage) -> [[Bool]] {
        let extent = outputCIImage.extent
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard width > 0, height > 0 else { return [] }

        var matrix: [[Bool]] = Array(repeating: Array(repeating: false, count: width), count: height)

        guard let cgImage = context.createCGImage(outputCIImage, from: extent) else {
            return matrix
        }

        // Render into a guaranteed 8-bit RGBA bitmap so pixel extraction is format-independent
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 255, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let rendered: Bool = pixels.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let bitmapCtx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            bitmapCtx.interpolationQuality = .none
            bitmapCtx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard rendered else { return matrix }

        for y in 0..<height {
            for x in 0..<width {
                let byteIndex = y * bytesPerRow + x * 4
                let r = pixels[byteIndex]
                let g = pixels[byteIndex + 1]
                let b = pixels[byteIndex + 2]
                let luminance = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
                matrix[y][x] = luminance < 128
            }
        }

        return matrix
    }

    // MARK: - Color Contrast & Luminance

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
