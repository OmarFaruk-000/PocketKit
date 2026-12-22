//
//  DevEncodingService.swift
//  PocketKit
//

import Foundation

// MARK: - Base64 Types

enum Base64Variant: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard = "Standard (RFC 4648)"
    case urlSafe = "URL-Safe (- _)"
    case mimeWrapped = "MIME (76-char lines)"

    nonisolated var id: String { rawValue }
}

struct Base64EncodeOptions: Equatable, Sendable {
    var variant: Base64Variant
    var omitPadding: Bool

    nonisolated init(
        variant: Base64Variant = .standard,
        omitPadding: Bool = false
    ) {
        self.variant = variant
        self.omitPadding = omitPadding
    }
}

// MARK: - Data URI Types

struct DataURIContent: Equatable, Sendable {
    let mimeType: String
    let isBase64: Bool
    let data: Data

    nonisolated var byteCount: Int { data.count }
    nonisolated var isImage: Bool { mimeType.lowercased().hasPrefix("image/") }

    nonisolated init(mimeType: String, isBase64: Bool, data: Data) {
        self.mimeType = mimeType
        self.isBase64 = isBase64
        self.data = data
    }
}

// MARK: - Hex Types

enum HexSeparator: String, CaseIterable, Identifiable, Sendable {
    case none = "None"
    case space = "Space"
    case colon = "Colon"
    case bytePrefix = "0x Prefix"

    nonisolated var id: String { rawValue }
}

struct HexFormatOptions: Equatable, Sendable {
    var uppercase: Bool
    var separator: HexSeparator

    nonisolated init(
        uppercase: Bool = false,
        separator: HexSeparator = .none
    ) {
        self.uppercase = uppercase
        self.separator = separator
    }
}

// MARK: - Errors

enum DevEncodingError: Error, LocalizedError, Equatable, Sendable {
    case invalidBase64(String)
    case invalidDataURI(String)
    case invalidHex(String)
    case invalidUTF8

    nonisolated var errorDescription: String? {
        switch self {
        case .invalidBase64(let detail):
            return "Invalid Base64: \(detail)"
        case .invalidDataURI(let detail):
            return "Invalid Data URI: \(detail)"
        case .invalidHex(let detail):
            return "Invalid Hex: \(detail)"
        case .invalidUTF8:
            return "Decoded bytes are not valid UTF-8 text."
        }
    }
}

// MARK: - Service

final class DevEncodingService: Sendable {
    nonisolated static let shared = DevEncodingService()

    nonisolated private static let lowerHexDigits: [UInt8] = Array("0123456789abcdef".utf8)
    nonisolated private static let upperHexDigits: [UInt8] = Array("0123456789ABCDEF".utf8)

    nonisolated init() {}

    // MARK: - Base64

    nonisolated func encodeBase64(
        data: Data,
        options: Base64EncodeOptions = Base64EncodeOptions()
    ) -> String {
        var encoded = data.base64EncodedString()

        if options.variant == .urlSafe {
            encoded = encoded
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
        }

        if options.omitPadding {
            while encoded.hasSuffix("=") {
                encoded.removeLast()
            }
        }

        if options.variant == .mimeWrapped {
            return Self.wrapLines(encoded, lineLength: 76)
        }

        return encoded
    }

    nonisolated func encodeBase64(
        text: String,
        options: Base64EncodeOptions = Base64EncodeOptions()
    ) -> String {
        encodeBase64(data: Data(text.utf8), options: options)
    }

    nonisolated func decodeBase64ToData(_ input: String) throws -> Data {
        var working = input.trimmingCharacters(in: .whitespacesAndNewlines)

        // Gracefully strip a data:<mime>;base64, prefix when present.
        if working.lowercased().hasPrefix("data:"),
           let commaIndex = working.firstIndex(of: ",") {
            let header = working[working.index(working.startIndex, offsetBy: 5)..<commaIndex]
            let tokens = header.split(separator: ";").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
            if tokens.last == "base64" {
                working = String(working[working.index(after: commaIndex)...])
            }
        }

        var normalized = String()
        normalized.reserveCapacity(working.count)

        var seenPadding = false
        var paddingCount = 0

        for scalar in working.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                continue
            }

            let value = scalar.value
            if value == 0x3D { // '='
                seenPadding = true
                paddingCount += 1
                if paddingCount > 2 {
                    throw DevEncodingError.invalidBase64("Too many padding '=' characters.")
                }
                normalized.append("=")
                continue
            }

            if seenPadding {
                throw DevEncodingError.invalidBase64("Unexpected characters after '=' padding.")
            }

            switch value {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2B, 0x2F: // A-Z, a-z, 0-9, +, /
                normalized.unicodeScalars.append(scalar)
            case 0x2D: // '-' -> '+'
                normalized.append("+")
            case 0x5F: // '_' -> '/'
                normalized.append("/")
            default:
                throw DevEncodingError.invalidBase64("Unexpected character '\(scalar)'.")
            }
        }

        if normalized.isEmpty {
            return Data()
        }

        let remainder = normalized.count % 4
        if seenPadding {
            if remainder != 0 {
                throw DevEncodingError.invalidBase64("Padded Base64 input length must be a multiple of 4.")
            }
        } else {
            switch remainder {
            case 0:
                break
            case 1:
                throw DevEncodingError.invalidBase64("Invalid Base64 length (cannot have 1 trailing character).")
            case 2:
                normalized.append("==")
            case 3:
                normalized.append("=")
            default:
                break
            }
        }

        guard let decoded = Data(base64Encoded: normalized) else {
            throw DevEncodingError.invalidBase64("Payload could not be decoded.")
        }

        return decoded
    }

    nonisolated func decodeBase64ToText(_ input: String) throws -> String {
        let data = try decodeBase64ToData(input)
        guard let text = String(data: data, encoding: .utf8) else {
            throw DevEncodingError.invalidUTF8
        }
        return text
    }

    // MARK: - Data URI & Magic-Byte MIME Detection

    nonisolated func detectMIMEType(for data: Data, fileExtension: String? = nil) -> String {
        let bytes = [UInt8](data.prefix(16))

        // PNG: 89 50 4E 47
        if bytes.count >= 4,
           bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "image/png"
        }

        // JPEG: FF D8 FF
        if bytes.count >= 3,
           bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "image/jpeg"
        }

        // GIF: GIF87a or GIF89a
        if bytes.count >= 6,
           bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38,
           (bytes[4] == 0x37 || bytes[4] == 0x39), bytes[5] == 0x61 {
            return "image/gif"
        }

        // WebP: RIFF....WEBP
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "image/webp"
        }

        // PDF: %PDF
        if bytes.count >= 4,
           bytes[0] == 0x25, bytes[1] == 0x50, bytes[2] == 0x44, bytes[3] == 0x46 {
            return "application/pdf"
        }

        // ZIP: 50 4B 03 04
        if bytes.count >= 4,
           bytes[0] == 0x50, bytes[1] == 0x4B, bytes[2] == 0x03, bytes[3] == 0x04 {
            return "application/zip"
        }

        // GZIP: 1F 8B
        if bytes.count >= 2,
           bytes[0] == 0x1F, bytes[1] == 0x8B {
            return "application/gzip"
        }

        // SVG: trimmed UTF-8 starting with <svg or <?xml containing <svg
        if !data.isEmpty {
            let sample = data.prefix(2048)
            if !sample.contains(0x00) {
                let text = String(decoding: sample, as: UTF8.self)
                let trimmed = text
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
                    .lowercased()
                if trimmed.hasPrefix("<svg") || (trimmed.hasPrefix("<?xml") && trimmed.contains("<svg")) {
                    return "image/svg+xml"
                }
            }
        }

        // Fallback to file extension mapping
        if let rawExtension = fileExtension {
            let ext = rawExtension
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))

            switch ext {
            case "png": return "image/png"
            case "jpg", "jpeg": return "image/jpeg"
            case "gif": return "image/gif"
            case "webp": return "image/webp"
            case "svg": return "image/svg+xml"
            case "pdf": return "application/pdf"
            case "json": return "application/json"
            case "txt": return "text/plain"
            case "html", "htm": return "text/html"
            case "css": return "text/css"
            case "js": return "text/javascript"
            case "xml": return "application/xml"
            case "csv": return "text/csv"
            case "zip": return "application/zip"
            case "gz", "gzip": return "application/gzip"
            default: break
            }
        }

        return "application/octet-stream"
    }

    nonisolated func encodeDataURI(
        data: Data,
        mimeType: String? = nil,
        fileExtension: String? = nil
    ) -> String {
        let resolvedMIME: String
        if let provided = mimeType?.trimmingCharacters(in: .whitespacesAndNewlines),
           !provided.isEmpty {
            resolvedMIME = provided
        } else {
            resolvedMIME = detectMIMEType(for: data, fileExtension: fileExtension)
        }

        let payload = data.base64EncodedString()
        return "data:\(resolvedMIME);base64,\(payload)"
    }

    nonisolated func decodeDataURI(_ input: String) throws -> DataURIContent {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("data:") else {
            throw DevEncodingError.invalidDataURI("Input must begin with 'data:'.")
        }

        let afterScheme = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 5)...]
        guard let commaIndex = afterScheme.firstIndex(of: ",") else {
            throw DevEncodingError.invalidDataURI("Missing ',' delimiter separating metadata and payload.")
        }

        let metadata = String(afterScheme[..<commaIndex])
        let payload = String(afterScheme[afterScheme.index(after: commaIndex)...])

        var tokens = metadata.split(separator: ";", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var isBase64 = false
        if let lastToken = tokens.last, lastToken.lowercased() == "base64" {
            isBase64 = true
            tokens.removeLast()
        }

        let resolvedMIME: String
        let nonEmptyTokens = tokens.filter { !$0.isEmpty }
        if nonEmptyTokens.isEmpty {
            resolvedMIME = "text/plain;charset=US-ASCII"
        } else if let first = tokens.first, first.isEmpty {
            // Omitted media type with parameters (e.g. data:;charset=utf-8,...)
            resolvedMIME = "text/plain;" + nonEmptyTokens.joined(separator: ";")
        } else {
            resolvedMIME = nonEmptyTokens.joined(separator: ";")
        }

        let data: Data
        if isBase64 {
            data = try decodeBase64ToData(payload)
        } else {
            data = try Self.decodePercentEncodedData(payload)
        }

        return DataURIContent(mimeType: resolvedMIME, isBase64: isBase64, data: data)
    }

    // MARK: - Hex & Hex Dump

    nonisolated func encodeHex(
        data: Data,
        options: HexFormatOptions = HexFormatOptions()
    ) -> String {
        guard !data.isEmpty else { return "" }

        let table = options.uppercase ? Self.upperHexDigits : Self.lowerHexDigits
        var output = [UInt8]()

        let estimatedPerByte: Int
        switch options.separator {
        case .none: estimatedPerByte = 2
        case .space, .colon: estimatedPerByte = 3
        case .bytePrefix: estimatedPerByte = 6
        }
        output.reserveCapacity(data.count * estimatedPerByte)

        for (index, byte) in data.enumerated() {
            if index > 0 {
                switch options.separator {
                case .none:
                    break
                case .space:
                    output.append(0x20) // ' '
                case .colon:
                    output.append(0x3A) // ':'
                case .bytePrefix:
                    output.append(0x2C) // ','
                    output.append(0x20) // ' '
                }
            }

            if options.separator == .bytePrefix {
                output.append(0x30) // '0'
                output.append(0x78) // 'x'
            }

            output.append(table[Int(byte >> 4)])
            output.append(table[Int(byte & 0x0F)])
        }

        return String(decoding: output, as: UTF8.self)
    }

    nonisolated func encodeHex(
        text: String,
        options: HexFormatOptions = HexFormatOptions()
    ) -> String {
        encodeHex(data: Data(text.utf8), options: options)
    }

    nonisolated func decodeHexToData(_ input: String) throws -> Data {
        var nibbles = [UInt8]()
        nibbles.reserveCapacity(input.utf8.count)

        let scalars = Array(input.unicodeScalars)
        var index = 0
        var atTokenBoundary = true

        while index < scalars.count {
            let scalar = scalars[index]

            if Self.isHexDelimiter(scalar) {
                atTokenBoundary = true
                index += 1
                continue
            }

            // Allow 0x / 0X prefix at the start of any token.
            if atTokenBoundary,
               scalar.value == 0x30, // '0'
               index + 1 < scalars.count,
               (scalars[index + 1].value == 0x78 || scalars[index + 1].value == 0x58) { // 'x' or 'X'
                index += 2
                atTokenBoundary = false

                guard index < scalars.count, Self.hexNibble(for: scalars[index]) != nil else {
                    throw DevEncodingError.invalidHex("Empty '0x' prefix without hexadecimal digits.")
                }
                continue
            }

            guard let nibble = Self.hexNibble(for: scalar) else {
                throw DevEncodingError.invalidHex("Unexpected character '\(scalar)'.")
            }

            nibbles.append(nibble)
            atTokenBoundary = false
            index += 1
        }

        if nibbles.isEmpty {
            return Data()
        }

        guard nibbles.count % 2 == 0 else {
            throw DevEncodingError.invalidHex("Odd number of hexadecimal digits (\(nibbles.count)).")
        }

        var bytes = [UInt8]()
        bytes.reserveCapacity(nibbles.count / 2)

        var pairIndex = 0
        while pairIndex < nibbles.count {
            let byte = (nibbles[pairIndex] << 4) | nibbles[pairIndex + 1]
            bytes.append(byte)
            pairIndex += 2
        }

        return Data(bytes)
    }

    nonisolated func decodeHexToText(_ input: String) throws -> String {
        let data = try decodeHexToData(input)
        guard let text = String(data: data, encoding: .utf8) else {
            throw DevEncodingError.invalidUTF8
        }
        return text
    }

    nonisolated func formatHexDump(data: Data, bytesPerLine: Int = 16) -> String {
        guard !data.isEmpty else { return "" }

        let width = max(1, bytesPerLine)
        let hasMidGap = width >= 8 && width % 2 == 0
        let halfWidth = width / 2
        let fullHexColumnWidth = (width * 3 - 1) + (hasMidGap ? 1 : 0)

        let bytes = [UInt8](data)
        let table = Self.lowerHexDigits
        var lines = [String]()
        lines.reserveCapacity((bytes.count + width - 1) / width)

        var offset = 0
        while offset < bytes.count {
            let end = min(offset + width, bytes.count)
            let chunk = bytes[offset..<end]

            var line = Self.formatHexOffset(offset)
            line.append("  ")

            var hexColumn = String()
            hexColumn.reserveCapacity(fullHexColumnWidth)

            for (i, byte) in chunk.enumerated() {
                if i > 0 {
                    hexColumn.append(" ")
                }
                if hasMidGap && i == halfWidth {
                    hexColumn.append(" ")
                }
                hexColumn.append(Character(Unicode.Scalar(table[Int(byte >> 4)])))
                hexColumn.append(Character(Unicode.Scalar(table[Int(byte & 0x0F)])))
            }

            if hexColumn.count < fullHexColumnWidth {
                hexColumn.append(String(repeating: " ", count: fullHexColumnWidth - hexColumn.count))
            }

            line.append(hexColumn)
            line.append("  |")

            for byte in chunk {
                if byte >= 0x20 && byte <= 0x7E {
                    line.append(Character(Unicode.Scalar(byte)))
                } else {
                    line.append(".")
                }
            }

            line.append("|")
            lines.append(line)
            offset += width
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Private Helpers

    nonisolated private static func wrapLines(_ text: String, lineLength: Int) -> String {
        guard text.count > lineLength, lineLength > 0 else { return text }

        var lines = [Substring]()
        lines.reserveCapacity((text.count + lineLength - 1) / lineLength)

        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: lineLength, limitedBy: text.endIndex) ?? text.endIndex
            lines.append(text[start..<end])
            start = end
        }

        return lines.joined(separator: "\n")
    }

    nonisolated private static func decodePercentEncodedData(_ payload: String) throws -> Data {
        let utf8Bytes = Array(payload.utf8)
        var output = [UInt8]()
        output.reserveCapacity(utf8Bytes.count)

        var index = 0
        while index < utf8Bytes.count {
            let byte = utf8Bytes[index]
            if byte == 0x25 { // '%'
                guard index + 2 < utf8Bytes.count,
                      let high = hexNibble(forByte: utf8Bytes[index + 1]),
                      let low = hexNibble(forByte: utf8Bytes[index + 2]) else {
                    throw DevEncodingError.invalidDataURI("Malformed percent-encoding sequence in payload.")
                }
                output.append((high << 4) | low)
                index += 3
            } else {
                output.append(byte)
                index += 1
            }
        }

        return Data(output)
    }

    nonisolated private static func isHexDelimiter(_ scalar: Unicode.Scalar) -> Bool {
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            return true
        }
        switch scalar.value {
        case 0x3A, 0x2C, 0x2D: // ':', ',', '-'
            return true
        default:
            return false
        }
    }

    nonisolated private static func hexNibble(for scalar: Unicode.Scalar) -> UInt8? {
        guard scalar.value <= 0x7F else { return nil }
        return hexNibble(forByte: UInt8(scalar.value))
    }

    nonisolated private static func hexNibble(forByte byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30       // '0'...'9'
        case 0x41...0x46: return byte - 0x41 + 10  // 'A'...'F'
        case 0x61...0x66: return byte - 0x61 + 10  // 'a'...'f'
        default: return nil
        }
    }

    nonisolated private static func formatHexOffset(_ offset: Int) -> String {
        let raw = String(offset, radix: 16, uppercase: false)
        if raw.count >= 8 {
            return raw
        }
        return String(repeating: "0", count: 8 - raw.count) + raw
    }
}
