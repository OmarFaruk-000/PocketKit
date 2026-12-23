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
import ImageIO
import Vision

struct QRScanVerificationResult: Equatable, Sendable {
    let isDecodable: Bool
    let decodedPayload: String?
    let matchesExpectedPayload: Bool

    var isVerified: Bool {
        isDecodable && matchesExpectedPayload
    }
}

struct QRDecodeImageResult: Equatable, Sendable {
    let payload: String
    let totalDetectedCount: Int

    nonisolated init(payload: String, totalDetectedCount: Int) {
        self.payload = payload
        self.totalDetectedCount = totalDetectedCount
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

    /// Mathematically exact WCAG 2.1 equal-contrast luminance midpoint
    /// (`sqrt(1.05 * 0.05) - 0.05 ≈ 0.1791`) where pure white and pure black
    /// achieve identical contrast ratios against a backdrop.
    nonisolated static let wcagEqualContrastLuminanceMidpoint: CGFloat = 0.1791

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

        let fgR: CGFloat
        let fgG: CGFloat
        let fgB: CGFloat
        let fgAlpha = min(1, max(0, fg.alphaComponent))
        if fgAlpha < 0.999 {
            let invAlpha = 1 - fgAlpha
            fgR = fg.redComponent * fgAlpha + bg.redComponent * invAlpha
            fgG = fg.greenComponent * fgAlpha + bg.greenComponent * invAlpha
            fgB = fg.blueComponent * fgAlpha + bg.blueComponent * invAlpha
        } else {
            fgR = fg.redComponent
            fgG = fg.greenComponent
            fgB = fg.blueComponent
        }

        let fgLuminance = calculateLuminance(r: fgR, g: fgG, b: fgB)
        let bgLuminance = calculateLuminance(r: bg.redComponent, g: bg.greenComponent, b: bg.blueComponent)

        let lighter = max(fgLuminance, bgLuminance)
        let darker = min(fgLuminance, bgLuminance)

        return (lighter + 0.05) / (darker + 0.05)
    }

    private func calculateLuminance(r: CGFloat, g: CGFloat, b: CGFloat) -> CGFloat {
        func toLinear(_ c: CGFloat) -> CGFloat {
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b)
    }

    func calculateRelativeLuminance(of color: Color) -> CGFloat {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        return calculateLuminance(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }
}

extension QRCodeService {
    /// Wi-Fi QR spec (ZXing): escape `\ ; , : "` in SSID/password/EAP identity fields.
    /// Order matters — backslash first.
    nonisolated static func escapeWifiString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ":", with: "\\:")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// vCard 3.0 (RFC 2426 §4): escape backslash, semicolon, comma, line breaks.
    nonisolated static func escapeVCardString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
    }

    /// Sanitizes a vCard URI value (`URL:`, `X-SOCIALPROFILE:`, etc.) by stripping
    /// CR/LF line breaks and trimming surrounding whitespace without backslash-escaping
    /// URI syntax delimiters such as `,` or `;`.
    nonisolated static func sanitizeVCardURI(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Safe UTF-8 byte budget per error-correction level. Keeps generated
    /// modules dense-but-scannable and gives a deterministic guardrail.
    nonisolated static func byteCapacity(for level: QRCorrectionLevel, hasLogo: Bool) -> Int {
        if hasLogo || level == .high { return 1250 }
        if level == .quartile { return 1650 }
        return 2200
    }

    /// Splits a single full-name string into `(firstName, lastName)`.
    /// A single word becomes `firstName`; two or more words assign the last word
    /// as `lastName` and preceding words as `firstName`.
    nonisolated static func splitFullName(_ fullName: String) -> (firstName: String, lastName: String) {
        let words = fullName.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if words.isEmpty {
            return ("", "")
        } else if words.count == 1 {
            return (words[0], "")
        } else {
            return (words.dropLast().joined(separator: " "), words.last ?? "")
        }
    }

    /// RFC 2426 §3.1.1 `N` structured name: `N:Family;Given;Additional;Prefix;Suffix`.
    /// A single word is treated as given name (`N:;Word;;;`); two or more words
    /// split first name(s) as given and last word as family.
    nonisolated static func structuredNameLine(forFullName fullName: String) -> String {
        let parts = splitFullName(fullName)
        let familyEscaped = escapeVCardString(parts.lastName)
        let givenEscaped = escapeVCardString(parts.firstName)
        return "N:\(familyEscaped);\(givenEscaped);;;"
    }

    /// Formats a `Date` as a Gregorian ISO-8601 `YYYY-MM-DD` string for vCard `BDAY`.
    nonisolated static func formatVCardBirthday(_ date: Date) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 2000
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", locale: Locale(identifier: "en_US_POSIX"), year, month, day)
    }

    /// Normalizes vCard `BDAY` values (`YYYY-MM-DD`, `YYYYMMDD`, or ISO-8601 prefix)
    /// into a validated Gregorian `YYYY-MM-DD` string, or `""` when invalid.
    nonisolated static func normalizeVCardBirthday(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let dateToken: String
        if let tIndex = trimmed.firstIndex(where: { $0 == "T" || $0 == "t" || $0 == " " }) {
            dateToken = String(trimmed[..<tIndex])
        } else {
            dateToken = trimmed
        }

        let year: Int
        let month: Int
        let day: Int

        if dateToken.contains("-") {
            let parts = dateToken.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 3,
                  parts[0].count == 4,
                  let y = Int(parts[0]),
                  let m = Int(parts[1]),
                  let d = Int(parts[2]) else {
                return ""
            }
            year = y
            month = m
            day = d
        } else if dateToken.count == 8, dateToken.allSatisfy(\.isASCII), dateToken.allSatisfy(\.isNumber) {
            let yStart = dateToken.startIndex
            let mStart = dateToken.index(yStart, offsetBy: 4)
            let dStart = dateToken.index(mStart, offsetBy: 2)
            guard let y = Int(dateToken[yStart..<mStart]),
                  let m = Int(dateToken[mStart..<dStart]),
                  let d = Int(dateToken[dStart...]) else {
                return ""
            }
            year = y
            month = m
            day = d
        } else {
            return ""
        }

        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else {
            return ""
        }
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        guard let date = calendar.date(from: components) else {
            return ""
        }
        let verified = calendar.dateComponents([.year, .month, .day], from: date)
        guard verified.year == year, verified.month == month, verified.day == day else {
            return ""
        }
        return String(format: "%04d-%02d-%02d", locale: Locale(identifier: "en_US_POSIX"), year, month, day)
    }

    /// Parses a Gregorian `YYYY-MM-DD` vCard `BDAY` string back into a local-noon `Date`.
    nonisolated static func parseVCardBirthdayDate(_ raw: String) -> Date? {
        let normalized = normalizeVCardBirthday(raw)
        guard !normalized.isEmpty else { return nil }
        let parts = normalized.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        return calendar.date(from: components)
    }
}

// MARK: - QR Image Decoding (Reverse-Parsing lives in QRCodeService+Parser.swift)

extension QRCodeService {
    /// Extracts a `Sendable` `CGImage` from an `NSImage` for off-main-actor Vision decoding.
    static func extractCGImageForDecoding(from image: NSImage) -> CGImage? {
        if let direct = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return direct
        }
        if let tiffData = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData) {
            return bitmap.cgImage
        }
        return nil
    }

    /// Decodes the first valid QR string payload from an `NSImage` using Apple Vision.
    static func decodeQRPayload(from image: NSImage) -> String? {
        decodeQRResult(from: image)?.payload
    }

    /// Decodes the first valid QR payload and total detected QR count from an `NSImage`.
    static func decodeQRResult(from image: NSImage) -> QRDecodeImageResult? {
        guard let cgImage = extractCGImageForDecoding(from: image) else { return nil }
        return decodeQRResult(from: cgImage)
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder reading directly from an image file URL
    /// while respecting EXIF orientation metadata.
    nonisolated static func decodeQRPayload(from url: URL) -> String? {
        decodeQRResult(from: url)?.payload
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder reading directly from an image file URL
    /// while respecting EXIF orientation metadata, returning the first payload and total count.
    nonisolated static func decodeQRResult(from url: URL) -> QRDecodeImageResult? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        return decodeQRResult(fromImageSource: source)
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder reading directly from raw image data.
    nonisolated static func decodeQRPayload(from data: Data) -> String? {
        decodeQRResult(from: data)?.payload
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder reading directly from raw image data,
    /// returning the first valid payload and total detected QR count.
    nonisolated static func decodeQRResult(from data: Data) -> QRDecodeImageResult? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return decodeQRResult(fromImageSource: source)
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder extracting the first valid QR payload
    /// from a `CGImage` (with automatic backdrop fallback for transparent QR PNGs).
    nonisolated static func decodeQRPayload(
        from cgImage: CGImage,
        orientation: CGImagePropertyOrientation = .up
    ) -> String? {
        decodeQRResult(from: cgImage, orientation: orientation)?.payload
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder extracting the first valid QR payload
    /// and total detected QR count from a `CGImage` (with automatic backdrop fallback for transparent QR PNGs).
    nonisolated static func decodeQRResult(
        from cgImage: CGImage,
        orientation: CGImagePropertyOrientation = .up
    ) -> QRDecodeImageResult? {
        if let result = detectQRResult(in: cgImage, orientation: orientation) {
            return result
        }

        // Transparent QR PNGs (e.g. exported with transparent background) may need
        // a solid contrast backdrop before Vision barcode detection can locate finders.
        let hasAlpha: Bool
        switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly:
            hasAlpha = true
        default:
            hasAlpha = false
        }
        guard hasAlpha else { return nil }

        if let onWhite = compositeForDecoding(cgImage, whiteBackdrop: true),
           let result = detectQRResult(in: onWhite, orientation: orientation) {
            return result
        }
        if let onBlack = compositeForDecoding(cgImage, whiteBackdrop: false),
           let result = detectQRResult(in: onBlack, orientation: orientation) {
            return result
        }
        return nil
    }

    private nonisolated static func decodeQRResult(fromImageSource source: CGImageSource) -> QRDecodeImageResult? {
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        var orientation: CGImagePropertyOrientation = .up
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let rawOrientation = properties[kCGImagePropertyOrientation] as? UInt32,
           let parsedOrientation = CGImagePropertyOrientation(rawValue: rawOrientation) {
            orientation = parsedOrientation
        }

        return decodeQRResult(from: cgImage, orientation: orientation)
    }

    private nonisolated static func detectQRResult(
        in cgImage: CGImage,
        orientation: CGImagePropertyOrientation
    ) -> QRDecodeImageResult? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        guard let observations = request.results, !observations.isEmpty else {
            return nil
        }

        var validPayloads: [String] = []
        for observation in observations {
            guard observation.symbology == .qr,
                  let payload = observation.payloadStringValue,
                  !payload.isEmpty else {
                continue
            }
            validPayloads.append(payload)
        }

        guard let firstPayload = validPayloads.first else {
            return nil
        }
        return QRDecodeImageResult(
            payload: firstPayload,
            totalDetectedCount: validPayloads.count
        )
    }

    private nonisolated static func compositeForDecoding(
        _ cgImage: CGImage,
        whiteBackdrop: Bool
    ) -> CGImage? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if whiteBackdrop {
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        } else {
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        }
        ctx.fill(rect)
        ctx.draw(cgImage, in: rect)
        return ctx.makeImage()
    }
}

// MARK: - Temporary QR Share File Cleanup

extension QRCodeService {
    /// Subdirectory name inside the temporary directory used for QR share exports.
    nonisolated static let temporaryShareDirectoryName = "PocketKitShare"

    /// Safely and silently removes leftover PocketKit temporary QR share artifacts
    /// (`PocketKitShare/` and `PocketKit-QR*.png`) from the given directory without
    /// touching unrelated temporary files or subdirectories.
    nonisolated static func cleanupTemporaryShareFiles(
        in directory: URL = FileManager.default.temporaryDirectory
    ) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) else {
            return
        }

        for itemURL in entries {
            let name = itemURL.lastPathComponent
            if name == temporaryShareDirectoryName {
                try? fileManager.removeItem(at: itemURL)
                continue
            }

            let isDirectory = (try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard !isDirectory else { continue }

            if name.hasPrefix("PocketKit-QR"),
               itemURL.pathExtension.caseInsensitiveCompare("png") == .orderedSame {
                try? fileManager.removeItem(at: itemURL)
            }
        }
    }
}
