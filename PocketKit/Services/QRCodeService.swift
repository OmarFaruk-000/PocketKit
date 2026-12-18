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

// MARK: - QR Image Decoding & Smart Reverse-Parsing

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
        guard let cgImage = extractCGImageForDecoding(from: image) else { return nil }
        return decodeQRPayload(from: cgImage)
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder reading directly from an image file URL
    /// while respecting EXIF orientation metadata.
    nonisolated static func decodeQRPayload(from url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        return decodeQRPayload(fromImageSource: source)
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder reading directly from raw image data.
    nonisolated static func decodeQRPayload(from data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return decodeQRPayload(fromImageSource: source)
    }

    /// Thread-safe, `Sendable`-compliant Vision QR decoder extracting the first valid QR payload
    /// from a `CGImage` (with automatic backdrop fallback for transparent QR PNGs).
    nonisolated static func decodeQRPayload(
        from cgImage: CGImage,
        orientation: CGImagePropertyOrientation = .up
    ) -> String? {
        if let payload = detectQRPayload(in: cgImage, orientation: orientation) {
            return payload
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
           let payload = detectQRPayload(in: onWhite, orientation: orientation) {
            return payload
        }
        if let onBlack = compositeForDecoding(cgImage, whiteBackdrop: false),
           let payload = detectQRPayload(in: onBlack, orientation: orientation) {
            return payload
        }
        return nil
    }

    private nonisolated static func decodeQRPayload(fromImageSource source: CGImageSource) -> String? {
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

        return decodeQRPayload(from: cgImage, orientation: orientation)
    }

    private nonisolated static func detectQRPayload(
        in cgImage: CGImage,
        orientation: CGImagePropertyOrientation
    ) -> String? {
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

        for observation in observations {
            guard observation.symbology == .qr,
                  let payload = observation.payloadStringValue,
                  !payload.isEmpty else {
                continue
            }
            return payload
        }
        return nil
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

    // MARK: - Smart Payload Reverse-Parser

    /// Pure, deterministic reverse-parser converting a decoded QR string into
    /// a structured Wi-Fi, Contact (vCard), or URL/Text payload.
    nonisolated static func parseRawPayload(_ raw: String) -> QRDecodedImportPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Wi-Fi QR (`WIFI:` prefix, case-insensitive)
        if trimmed.count >= 5,
           trimmed.prefix(5).caseInsensitiveCompare("WIFI:") == .orderedSame {
            let body = String(trimmed.dropFirst(5))
            if let wifi = parseWifiPayload(body) {
                return wifi
            }
        }

        // 2. Contact vCard (`BEGIN:VCARD` ... `END:VCARD`, case-insensitive)
        let normalizedNewlines = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if let firstLine = normalizedNewlines.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first,
           firstLine.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("BEGIN:VCARD") == .orderedSame,
           let contact = parseVCardPayload(normalizedNewlines) {
            return contact
        }

        // 3. Fallback: URL / Text
        return .urlOrText(raw)
    }

    // MARK: Wi-Fi Reverse-Parser

    private nonisolated static func parseWifiPayload(_ body: String) -> QRDecodedImportPayload? {
        var ssid = ""
        var hasSSID = false
        var password = ""
        var rawEncryption = ""
        var rawHidden = ""

        var index = body.startIndex
        while index < body.endIndex {
            // Skip empty segments (such as trailing `;;`)
            if body[index] == ";" {
                index = body.index(after: index)
                continue
            }

            // Read token key up to unescaped `:` or `;`
            let keyStart = index
            var colonIndex: String.Index?
            while index < body.endIndex {
                let ch = body[index]
                if ch == ":" {
                    colonIndex = index
                    index = body.index(after: index)
                    break
                } else if ch == ";" {
                    index = body.index(after: index)
                    break
                }
                index = body.index(after: index)
            }

            guard let foundColon = colonIndex else { continue }
            let key = String(body[keyStart..<foundColon])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()

            // Read token value up to unescaped `;`, unescaping ZXing Wi-Fi escapes (`\\`, `\;`, `\:`, `\,`, `\"`)
            var value = ""
            while index < body.endIndex {
                let ch = body[index]
                if ch == ";" {
                    index = body.index(after: index)
                    break
                }
                if ch == "\\" {
                    let next = body.index(after: index)
                    if next < body.endIndex {
                        let escaped = body[next]
                        if escaped == "\\" || escaped == ";" || escaped == ":" || escaped == "," || escaped == "\"" {
                            value.append(escaped)
                            index = body.index(after: next)
                            continue
                        }
                    }
                }
                value.append(ch)
                index = body.index(after: index)
            }

            switch key {
            case "S":
                ssid = value
                hasSSID = true
            case "P":
                password = value
            case "T":
                rawEncryption = value
            case "H":
                rawHidden = value
            default:
                break
            }
        }

        guard hasSSID, !ssid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let normalizedType = rawEncryption
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let encryption: String
        switch normalizedType {
        case "", "NOPASS", "NONE":
            encryption = "None"
        case "WEP":
            encryption = "WEP"
        case "WPA3", "SAE":
            encryption = "WPA3"
        default:
            if normalizedType.hasPrefix("WPA") {
                encryption = "WPA/WPA2"
            } else {
                encryption = password.isEmpty ? "None" : "WPA/WPA2"
            }
        }

        let normalizedHidden = rawHidden
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let isHidden = normalizedHidden == "true" || normalizedHidden == "1"

        return .wifi(
            ssid: ssid,
            password: encryption == "None" ? "" : password,
            encryption: encryption,
            isHidden: isHidden
        )
    }

    // MARK: vCard Reverse-Parser

    private nonisolated static func parseVCardPayload(_ normalized: String) -> QRDecodedImportPayload? {
        // RFC 2425 / 6350 line unfolding: continuation lines begin with a single space or tab
        var unfoldedLines: [String] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            if let first = rawLine.first, (first == " " || first == "\t"), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1].append(contentsOf: rawLine.dropFirst())
            } else {
                unfoldedLines.append(rawLine)
            }
        }

        var hasEndMarker = false
        var formattedName = ""
        var structuredNameFallback = ""
        var organization = ""
        var title = ""
        var phone = ""
        var email = ""
        var website = ""
        var address = ""

        for line in unfoldedLines {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty { continue }

            guard let (propertyName, rawValue) = splitVCardLine(trimmedLine) else {
                continue
            }

            if propertyName == "END",
               rawValue.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("VCARD") == .orderedSame {
                hasEndMarker = true
                break
            }

            switch propertyName {
            case "FN":
                if formattedName.isEmpty {
                    formattedName = unescapeVCardSingleLine(rawValue)
                }
            case "N":
                if structuredNameFallback.isEmpty {
                    // RFC 2426: Family;Given;Additional;Prefix;Suffix
                    let parts = splitUnescapedSemicolons(rawValue).map { unescapeVCardSingleLine($0) }
                    let family = parts.count > 0 ? parts[0] : ""
                    let given = parts.count > 1 ? parts[1] : ""
                    let additional = parts.count > 2 ? parts[2] : ""
                    let prefix = parts.count > 3 ? parts[3] : ""
                    let suffix = parts.count > 4 ? parts[4] : ""
                    let ordered = [prefix, given, additional, family, suffix].filter { !$0.isEmpty }
                    structuredNameFallback = ordered.joined(separator: " ")
                }
            case "ORG":
                if organization.isEmpty {
                    let parts = splitUnescapedSemicolons(rawValue)
                        .map { unescapeVCardSingleLine($0) }
                        .filter { !$0.isEmpty }
                    organization = parts.joined(separator: ", ")
                }
            case "TITLE":
                if title.isEmpty {
                    title = unescapeVCardSingleLine(rawValue)
                }
            case "TEL":
                if phone.isEmpty {
                    var value = unescapeVCardSingleLine(rawValue)
                    if value.count >= 4, value.prefix(4).caseInsensitiveCompare("tel:") == .orderedSame {
                        value = String(value.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                    }
                    phone = value
                }
            case "EMAIL":
                if email.isEmpty {
                    var value = unescapeVCardSingleLine(rawValue)
                    if value.count >= 7, value.prefix(7).caseInsensitiveCompare("mailto:") == .orderedSame {
                        value = String(value.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                    }
                    email = value
                }
            case "URL":
                if website.isEmpty {
                    website = unescapeVCardSingleLine(rawValue)
                }
            case "ADR":
                if address.isEmpty {
                    // ADR: POBox;Extended;Street;Locality;Region;PostalCode;Country
                    let parts = splitUnescapedSemicolons(rawValue)
                        .map { unescapeVCardSingleLine($0, newlineReplacement: ", ") }
                        .filter { !$0.isEmpty }
                    address = parts.joined(separator: ", ")
                }
            default:
                break
            }
        }

        let resolvedName = formattedName.isEmpty ? structuredNameFallback : formattedName
        let hasAnyField = [resolvedName, organization, title, phone, email, website, address]
            .contains { !$0.isEmpty }
        guard hasEndMarker || hasAnyField else {
            return nil
        }
        guard hasAnyField else {
            return nil
        }

        return .contact(
            name: resolvedName,
            organization: organization,
            title: title,
            phone: phone,
            email: email,
            website: website,
            address: address
        )
    }

    /// Splits a vCard content line into its normalized uppercase property name (with any
    /// group prefix like `item1.` and parameter list like `;TYPE=CELL` stripped) and raw value.
    private nonisolated static func splitVCardLine(_ line: String) -> (property: String, value: String)? {
        var inQuotes = false
        var colonIndex: String.Index?

        var index = line.startIndex
        while index < line.endIndex {
            let ch = line[index]
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == ":" && !inQuotes {
                colonIndex = index
                break
            }
            index = line.index(after: index)
        }

        guard let foundColon = colonIndex else { return nil }
        let header = line[..<foundColon]
        let value = String(line[line.index(after: foundColon)...])

        let namePart = header.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let ungrouped = namePart.split(separator: ".").last ?? namePart
        let property = String(ungrouped)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard !property.isEmpty else { return nil }

        return (property, value)
    }

    private nonisolated static func splitUnescapedSemicolons(_ string: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var index = string.startIndex

        while index < string.endIndex {
            let ch = string[index]
            if ch == "\\" {
                let next = string.index(after: index)
                if next < string.endIndex {
                    current.append(ch)
                    current.append(string[next])
                    index = string.index(after: next)
                    continue
                }
            }
            if ch == ";" {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            index = string.index(after: index)
        }
        parts.append(current)
        return parts
    }

    private nonisolated static func unescapeVCardSingleLine(
        _ string: String,
        newlineReplacement: String = " "
    ) -> String {
        var result = ""
        var index = string.startIndex
        while index < string.endIndex {
            let ch = string[index]
            if ch == "\\" {
                let next = string.index(after: index)
                if next < string.endIndex {
                    let escaped = string[next]
                    switch escaped {
                    case "\\", ";", ",", ":":
                        result.append(escaped)
                        index = string.index(after: next)
                        continue
                    case "n", "N":
                        result.append(contentsOf: newlineReplacement)
                        index = string.index(after: next)
                        continue
                    default:
                        break
                    }
                }
            }
            result.append(ch)
            index = string.index(after: index)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
