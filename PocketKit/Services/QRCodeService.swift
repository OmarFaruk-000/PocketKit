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

    /// Safe UTF-8 byte budget per error-correction level. Keeps generated
    /// modules dense-but-scannable and gives a deterministic guardrail.
    nonisolated static func byteCapacity(for level: QRCorrectionLevel, hasLogo: Bool) -> Int {
        if hasLogo || level == .high { return 1250 }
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
        return String(format: "%04d-%02d-%02d", year, month, day)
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
        return String(format: "%04d-%02d-%02d", year, month, day)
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
        var rawIdentity = ""
        var rawEAPMethod = ""
        var rawPhase2 = ""
        var rawAnonymousIdentity = ""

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
            case "I":
                rawIdentity = value
            case "E":
                rawEAPMethod = value
            case "PH2":
                rawPhase2 = value
            case "A":
                rawAnonymousIdentity = value
            default:
                break
            }
        }

        guard hasSSID, !ssid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let security: QRWiFiSecurityType
        if rawEncryption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !rawEAPMethod.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            security = .wpa2EAP
        } else {
            security = QRWiFiSecurityType.from(
                rawOrWireValue: rawEncryption,
                hasPassword: !password.isEmpty
            )
        }

        let normalizedHidden = rawHidden
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let isHidden = normalizedHidden == "true" || normalizedHidden == "1"

        if security == .wpa2EAP {
            let eapMethod = QRWiFiEAPMethod.from(rawValue: rawEAPMethod) ?? .peap
            let eapPhase2: QRWiFiPhase2Method = eapMethod.supportsPhase2
                ? QRWiFiPhase2Method.from(rawValue: rawPhase2)
                : .none
            return .wifi(
                ssid: ssid,
                password: password,
                encryption: security.rawValue,
                isHidden: isHidden,
                eapIdentity: rawIdentity,
                eapMethod: eapMethod,
                eapPhase2Method: eapPhase2,
                eapAnonymousIdentity: rawAnonymousIdentity
            )
        }

        return .wifi(
            ssid: ssid,
            password: security == .none ? "" : password,
            encryption: security.rawValue,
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
        var structuredFirstName = ""
        var structuredLastName = ""
        var hasStructuredName = false

        var organization = ""
        var department = ""
        var title = ""

        var mobilePhone = ""
        var workPhone = ""
        var homePhone = ""

        var email = ""
        var website = ""

        var hasAddress = false
        var street = ""
        var city = ""
        var state = ""
        var postalCode = ""
        var country = ""

        var nickname = ""
        var birthday = ""
        var linkedIn = ""
        var gitHub = ""
        var notes = ""

        for line in unfoldedLines {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty { continue }

            guard let parsed = splitVCardLine(trimmedLine) else {
                continue
            }

            let propertyName = parsed.property
            let typeTokens = parsed.typeTokens
            let parameters = parsed.parameters
            let rawValue = parsed.value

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
                if !hasStructuredName {
                    // RFC 2426: Family;Given;Additional;Prefix;Suffix
                    let parts = splitUnescapedSemicolons(rawValue).map { unescapeVCardSingleLine($0) }
                    let family = parts.count > 0 ? parts[0] : ""
                    let given = parts.count > 1 ? parts[1] : ""
                    let additional = parts.count > 2 ? parts[2] : ""
                    let prefix = parts.count > 3 ? parts[3] : ""
                    let suffix = parts.count > 4 ? parts[4] : ""

                    let first = [prefix, given, additional].filter { !$0.isEmpty }.joined(separator: " ")
                    let last = [family, suffix].filter { !$0.isEmpty }.joined(separator: " ")
                    if !first.isEmpty || !last.isEmpty {
                        structuredFirstName = first
                        structuredLastName = last
                        hasStructuredName = true
                    }
                }

            case "ORG":
                if organization.isEmpty && department.isEmpty {
                    let parts = splitUnescapedSemicolons(rawValue).map { unescapeVCardSingleLine($0) }
                    if let firstOrg = parts.first {
                        organization = firstOrg
                    }
                    if parts.count > 1 {
                        department = parts.dropFirst()
                            .filter { !$0.isEmpty }
                            .joined(separator: ", ")
                    }
                }

            case "TITLE":
                if title.isEmpty {
                    title = unescapeVCardSingleLine(rawValue)
                }

            case "TEL":
                var value = unescapeVCardSingleLine(rawValue)
                if value.count >= 4, value.prefix(4).caseInsensitiveCompare("tel:") == .orderedSame {
                    value = String(value.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                }
                guard !value.isEmpty else { continue }

                if typeTokens.contains("CELL") || typeTokens.contains("MOBILE") || typeTokens.contains("IPHONE") {
                    if mobilePhone.isEmpty { mobilePhone = value }
                } else if typeTokens.contains("WORK") {
                    if workPhone.isEmpty { workPhone = value }
                } else if typeTokens.contains("HOME") {
                    if homePhone.isEmpty { homePhone = value }
                } else {
                    // Legacy plain `TEL:` or untyped number cascades cleanly without losing data
                    if mobilePhone.isEmpty {
                        mobilePhone = value
                    } else if workPhone.isEmpty {
                        workPhone = value
                    } else if homePhone.isEmpty {
                        homePhone = value
                    }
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
                if !hasAddress {
                    // ADR: POBox;Extended;Street;Locality;Region;PostalCode;Country
                    let parts = splitUnescapedSemicolons(rawValue)
                        .map { unescapeVCardSingleLine($0, newlineReplacement: ", ") }
                    if parts.count == 1 {
                        // Legacy flat single-field ADR without semicolons
                        let flat = parts[0]
                        if !flat.isEmpty {
                            street = flat
                            hasAddress = true
                        }
                    } else {
                        let poBox = parts.count > 0 ? parts[0] : ""
                        let extended = parts.count > 1 ? parts[1] : ""
                        let streetPart = parts.count > 2 ? parts[2] : ""
                        let parsedStreet = [poBox, extended, streetPart]
                            .filter { !$0.isEmpty }
                            .joined(separator: ", ")
                        let parsedCity = parts.count > 3 ? parts[3] : ""
                        let parsedState = parts.count > 4 ? parts[4] : ""
                        let parsedPostal = parts.count > 5 ? parts[5] : ""
                        let parsedCountry = parts.count > 6 ? parts[6] : ""

                        if ![parsedStreet, parsedCity, parsedState, parsedPostal, parsedCountry]
                            .allSatisfy(\.isEmpty) {
                            street = parsedStreet
                            city = parsedCity
                            state = parsedState
                            postalCode = parsedPostal
                            country = parsedCountry
                            hasAddress = true
                        }
                    }
                }

            case "NICKNAME":
                if nickname.isEmpty {
                    nickname = unescapeVCardSingleLine(rawValue)
                }

            case "BDAY":
                if birthday.isEmpty {
                    birthday = normalizeVCardBirthday(unescapeVCardSingleLine(rawValue))
                }

            case "X-SOCIALPROFILE":
                var value = unescapeVCardSingleLine(rawValue)
                if value.isEmpty, let xUser = parameters["X-USER"] {
                    value = unescapeVCardSingleLine(xUser)
                }
                guard !value.isEmpty else { continue }
                if typeTokens.contains("LINKEDIN"), linkedIn.isEmpty {
                    linkedIn = value
                } else if typeTokens.contains("GITHUB"), gitHub.isEmpty {
                    gitHub = value
                }

            case "NOTE":
                if notes.isEmpty {
                    notes = unescapeVCardText(rawValue, newlineReplacement: "\n")
                }

            default:
                break
            }
        }

        let resolvedFirstName: String
        let resolvedLastName: String
        if hasStructuredName {
            resolvedFirstName = structuredFirstName
            resolvedLastName = structuredLastName
        } else if !formattedName.isEmpty {
            let split = splitFullName(formattedName)
            resolvedFirstName = split.firstName
            resolvedLastName = split.lastName
        } else {
            resolvedFirstName = ""
            resolvedLastName = ""
        }

        let contact = QRContactPayload(
            firstName: resolvedFirstName,
            lastName: resolvedLastName,
            organization: organization,
            department: department,
            title: title,
            mobilePhone: mobilePhone,
            workPhone: workPhone,
            homePhone: homePhone,
            email: email,
            website: website,
            street: street,
            city: city,
            state: state,
            postalCode: postalCode,
            country: country,
            nickname: nickname,
            birthday: birthday,
            linkedIn: linkedIn,
            gitHub: gitHub,
            notes: notes
        )

        guard hasEndMarker || contact.hasAnyContent else {
            return nil
        }
        guard contact.hasAnyContent else {
            return nil
        }

        return .contact(contact)
    }

    /// Splits a vCard content line into its normalized uppercase property name (with any
    /// group prefix like `item1.` stripped), parsed uppercase `TYPE` parameter tokens,
    /// parameter dictionary, and raw value.
    private nonisolated static func splitVCardLine(
        _ line: String
    ) -> (property: String, typeTokens: Set<String>, parameters: [String: String], value: String)? {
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
        let header = String(line[..<foundColon])
        let value = String(line[line.index(after: foundColon)...])

        let headerSegments = splitUnquotedSemicolons(header)
        guard let rawNamePart = headerSegments.first else { return nil }

        let ungrouped = rawNamePart.split(separator: ".").last.map(String.init) ?? rawNamePart
        let property = ungrouped
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard !property.isEmpty else { return nil }

        var typeTokens: Set<String> = []
        var parameters: [String: String] = [:]

        for segment in headerSegments.dropFirst() {
            let trimmedSegment = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSegment.isEmpty else { continue }

            if let equalsIndex = trimmedSegment.firstIndex(of: "=") {
                let paramName = String(trimmedSegment[..<equalsIndex])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                var paramValue = String(trimmedSegment[trimmedSegment.index(after: equalsIndex)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if paramValue.count >= 2, paramValue.hasPrefix("\""), paramValue.hasSuffix("\"") {
                    paramValue = String(paramValue.dropFirst().dropLast())
                }
                guard !paramName.isEmpty else { continue }
                parameters[paramName] = paramValue

                if paramName == "TYPE" {
                    for token in paramValue.split(separator: ",") {
                        let cleaned = token
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                            .uppercased()
                        if !cleaned.isEmpty {
                            typeTokens.insert(cleaned)
                        }
                    }
                }
            } else {
                // vCard 2.1 bare type tokens such as `TEL;CELL:` or `TEL;WORK:`
                for token in trimmedSegment.split(separator: ",") {
                    let cleaned = token
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .uppercased()
                    if !cleaned.isEmpty {
                        typeTokens.insert(cleaned)
                    }
                }
            }
        }

        return (property, typeTokens, parameters, value)
    }

    private nonisolated static func splitUnquotedSemicolons(_ string: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inQuotes = false

        for ch in string {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch == ";" && !inQuotes {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        return parts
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

    private nonisolated static func unescapeVCardText(
        _ string: String,
        newlineReplacement: String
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

    private nonisolated static func unescapeVCardSingleLine(
        _ string: String,
        newlineReplacement: String = " "
    ) -> String {
        unescapeVCardText(string, newlineReplacement: newlineReplacement)
    }
}
