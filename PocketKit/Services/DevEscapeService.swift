//
//  DevEscapeService.swift
//  PocketKit
//

import Foundation

// MARK: - Models

enum DevEscapeFormat: String, CaseIterable, Identifiable, Sendable {
    case htmlEntities = "HTML Entities"
    case jsonString = "JSON String"
    case swiftString = "Swift String"
    case javascriptString = "JavaScript String"

    nonisolated var id: String { rawValue }
}

struct UnicodeScalarDetail: Identifiable, Equatable, Sendable {
    let id: Int
    let scalarText: String
    let codePoint: String
    let decimalValue: UInt32
    let utf8Hex: String
    let utf16Hex: String
    let swiftEscape: String
    let jsEscape: String
    let htmlDecimalEntity: String
    let htmlHexEntity: String
    let categoryLabel: String

    nonisolated init(
        id: Int,
        scalarText: String,
        codePoint: String,
        decimalValue: UInt32,
        utf8Hex: String,
        utf16Hex: String,
        swiftEscape: String,
        jsEscape: String,
        htmlDecimalEntity: String,
        htmlHexEntity: String,
        categoryLabel: String
    ) {
        self.id = id
        self.scalarText = scalarText
        self.codePoint = codePoint
        self.decimalValue = decimalValue
        self.utf8Hex = utf8Hex
        self.utf16Hex = utf16Hex
        self.swiftEscape = swiftEscape
        self.jsEscape = jsEscape
        self.htmlDecimalEntity = htmlDecimalEntity
        self.htmlHexEntity = htmlHexEntity
        self.categoryLabel = categoryLabel
    }
}

struct UnicodeInspectionSummary: Equatable, Sendable {
    let graphemeCount: Int
    let scalarCount: Int
    let utf8ByteCount: Int
    let utf16UnitCount: Int
    let scalars: [UnicodeScalarDetail]
    let isTruncated: Bool

    nonisolated init(
        graphemeCount: Int,
        scalarCount: Int,
        utf8ByteCount: Int,
        utf16UnitCount: Int,
        scalars: [UnicodeScalarDetail],
        isTruncated: Bool
    ) {
        self.graphemeCount = graphemeCount
        self.scalarCount = scalarCount
        self.utf8ByteCount = utf8ByteCount
        self.utf16UnitCount = utf16UnitCount
        self.scalars = scalars
        self.isTruncated = isTruncated
    }
}

// MARK: - Service

final class DevEscapeService: Sendable {
    nonisolated static let shared = DevEscapeService()

    nonisolated private static let htmlNamedEntities: [String: String] = [
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        "nbsp": "\u{00A0}",
        "copy": "\u{00A9}",
        "reg": "\u{00AE}",
        "trade": "\u{2122}",
        "mdash": "\u{2014}",
        "ndash": "\u{2013}",
        "hellip": "\u{2026}",
        "euro": "\u{20AC}",
        "pound": "\u{00A3}",
        "yen": "\u{00A5}",
        "times": "\u{00D7}",
        "divide": "\u{00F7}",
        "plusmn": "\u{00B1}",
        "laquo": "\u{00AB}",
        "raquo": "\u{00BB}",
        "bull": "\u{2022}",
        "deg": "\u{00B0}",
        "larr": "\u{2190}",
        "rarr": "\u{2192}",
        "uarr": "\u{2191}",
        "darr": "\u{2193}",
        "cent": "\u{00A2}",
        "sect": "\u{00A7}",
        "para": "\u{00B6}",
        "middot": "\u{00B7}",
        "lsquo": "\u{2018}",
        "rsquo": "\u{2019}",
        "ldquo": "\u{201C}",
        "rdquo": "\u{201D}"
    ]

    nonisolated private static let asciiControlLabels: [UInt32: String] = [
        0x00: "<NUL>", 0x01: "<SOH>", 0x02: "<STX>", 0x03: "<ETX>",
        0x04: "<EOT>", 0x05: "<ENQ>", 0x06: "<ACK>", 0x07: "<BEL>",
        0x08: "<BS>",  0x09: "<TAB>", 0x0A: "<LF>",  0x0B: "<VT>",
        0x0C: "<FF>",  0x0D: "<CR>",  0x0E: "<SO>",  0x0F: "<SI>",
        0x10: "<DLE>", 0x11: "<DC1>", 0x12: "<DC2>", 0x13: "<DC3>",
        0x14: "<DC4>", 0x15: "<NAK>", 0x16: "<SYN>", 0x17: "<ETB>",
        0x18: "<CAN>", 0x19: "<EM>",  0x1A: "<SUB>", 0x1B: "<ESC>",
        0x1C: "<FS>",  0x1D: "<GS>",  0x1E: "<RS>",  0x1F: "<US>",
        0x7F: "<DEL>"
    ]

    nonisolated init() {}

    // MARK: - Escape & Unescape

    nonisolated func escape(
        _ input: String,
        format: DevEscapeFormat,
        escapeNonASCII: Bool = false
    ) -> String {
        switch format {
        case .htmlEntities:
            return Self.escapeHTML(input, escapeNonASCII: escapeNonASCII)
        case .jsonString:
            return Self.escapeJSONString(input, escapeNonASCII: escapeNonASCII)
        case .swiftString:
            return Self.escapeSwiftString(input, escapeNonASCII: escapeNonASCII)
        case .javascriptString:
            return Self.escapeJavaScriptString(input, escapeNonASCII: escapeNonASCII)
        }
    }

    nonisolated func unescape(
        _ input: String,
        format: DevEscapeFormat
    ) -> String {
        switch format {
        case .htmlEntities:
            return Self.unescapeHTML(input)
        case .jsonString, .swiftString, .javascriptString:
            return Self.unescapeQuotedString(input)
        }
    }

    // MARK: - Unicode Inspector

    nonisolated func inspectUnicode(
        _ input: String,
        maxScalars: Int = 500
    ) -> UnicodeInspectionSummary {
        let graphemeCount = input.count
        let scalarView = input.unicodeScalars
        let scalarCount = scalarView.count
        let utf8ByteCount = input.utf8.count
        let utf16UnitCount = input.utf16.count

        let limit = max(0, maxScalars)
        let isTruncated = scalarCount > limit

        var details = [UnicodeScalarDetail]()
        details.reserveCapacity(min(scalarCount, limit))

        for (index, scalar) in scalarView.prefix(limit).enumerated() {
            let value = scalar.value
            let paddedHex = Self.hexString(value, minWidth: 4)
            let compactHex = String(value, radix: 16, uppercase: true)

            let utf8Hex = scalar.utf8
                .map { Self.hexString(UInt32($0), minWidth: 2) }
                .joined(separator: " ")

            let utf16Hex = scalar.utf16
                .map { Self.hexString(UInt32($0), minWidth: 4) }
                .joined(separator: " ")

            let swiftEscape = "\\u{\(paddedHex)}"
            let jsEscape = Self.formatUTF16Escapes(for: scalar)

            let detail = UnicodeScalarDetail(
                id: index,
                scalarText: Self.displayText(for: scalar),
                codePoint: "U+\(paddedHex)",
                decimalValue: value,
                utf8Hex: utf8Hex,
                utf16Hex: utf16Hex,
                swiftEscape: swiftEscape,
                jsEscape: jsEscape,
                htmlDecimalEntity: "&#\(value);",
                htmlHexEntity: "&#x\(compactHex);",
                categoryLabel: Self.classify(scalar)
            )
            details.append(detail)
        }

        return UnicodeInspectionSummary(
            graphemeCount: graphemeCount,
            scalarCount: scalarCount,
            utf8ByteCount: utf8ByteCount,
            utf16UnitCount: utf16UnitCount,
            scalars: details,
            isTruncated: isTruncated
        )
    }

    // MARK: - HTML Implementation

    nonisolated private static func escapeHTML(_ input: String, escapeNonASCII: Bool) -> String {
        var result = String()
        result.reserveCapacity(input.count)

        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x26: result.append("&amp;")  // &
            case 0x3C: result.append("&lt;")   // <
            case 0x3E: result.append("&gt;")   // >
            case 0x22: result.append("&quot;") // "
            case 0x27: result.append("&#39;")  // '
            default:
                if escapeNonASCII && scalar.value > 0x7F {
                    let hex = String(scalar.value, radix: 16, uppercase: true)
                    result.append("&#x\(hex);")
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }

        return result
    }

    nonisolated private static func unescapeHTML(_ input: String) -> String {
        guard input.contains("&") else { return input }

        let scalars = Array(input.unicodeScalars)
        var result = String()
        result.reserveCapacity(input.count)

        var index = 0
        while index < scalars.count {
            if scalars[index].value == 0x26 { // '&'
                if let (decoded, nextIndex) = parseHTMLEntity(in: scalars, startingAt: index) {
                    result.append(decoded)
                    index = nextIndex
                    continue
                }
            }

            result.unicodeScalars.append(scalars[index])
            index += 1
        }

        return result
    }

    nonisolated private static func parseHTMLEntity(
        in scalars: [Unicode.Scalar],
        startingAt start: Int
    ) -> (String, Int)? {
        let maxEntityLength = 16
        let searchLimit = min(scalars.count, start + maxEntityLength)
        var semiIndex: Int?

        var cursor = start + 1
        while cursor < searchLimit {
            let v = scalars[cursor].value
            if v == 0x3B { // ';'
                semiIndex = cursor
                break
            }
            if v == 0x26 || v <= 0x20 { // nested '&' or whitespace terminates candidate
                return nil
            }
            cursor += 1
        }

        guard let end = semiIndex, end > start + 1 else {
            return nil
        }

        let token = String(String.UnicodeScalarView(scalars[(start + 1)..<end]))

        // Numeric entity: &#123; or &#x1F680;
        if token.hasPrefix("#") {
            let body = token.dropFirst()
            guard !body.isEmpty else { return nil }

            let codePoint: UInt32?
            if body.hasPrefix("x") || body.hasPrefix("X") {
                let hexDigits = body.dropFirst()
                guard !hexDigits.isEmpty,
                      hexDigits.unicodeScalars.allSatisfy({ isASCIIHexDigit($0) }) else {
                    return nil
                }
                codePoint = UInt32(hexDigits, radix: 16)
            } else {
                guard body.unicodeScalars.allSatisfy({ (0x30...0x39).contains($0.value) }) else {
                    return nil
                }
                codePoint = UInt32(body, radix: 10)
            }

            guard let value = codePoint,
                  let scalar = Unicode.Scalar(value) else {
                return nil
            }

            return (String(scalar), end + 1)
        }

        // Named entity
        if let replacement = htmlNamedEntities[token] {
            return (replacement, end + 1)
        }

        return nil
    }

    // MARK: - String Literal Escape Implementations

    nonisolated private static func escapeJSONString(_ input: String, escapeNonASCII: Bool) -> String {
        var result = String()
        result.reserveCapacity(input.count)

        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x5C: result.append("\\\\") // \
            case 0x22: result.append("\\\"") // "
            case 0x0A: result.append("\\n")  // LF
            case 0x0D: result.append("\\r")  // CR
            case 0x09: result.append("\\t")  // TAB
            case 0x08: result.append("\\b")  // BS
            case 0x0C: result.append("\\f")  // FF
            case 0x00..<0x20:
                result.append("\\u\(hexString(scalar.value, minWidth: 4))")
            default:
                if escapeNonASCII && scalar.value > 0x7F {
                    result.append(formatUTF16Escapes(for: scalar))
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }

        return result
    }

    nonisolated private static func escapeSwiftString(_ input: String, escapeNonASCII: Bool) -> String {
        var result = String()
        result.reserveCapacity(input.count)

        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x5C: result.append("\\\\") // \
            case 0x22: result.append("\\\"") // "
            case 0x27: result.append("\\'")  // '
            case 0x00: result.append("\\0")  // NUL
            case 0x0A: result.append("\\n")  // LF
            case 0x0D: result.append("\\r")  // CR
            case 0x09: result.append("\\t")  // TAB
            case 0x01..<0x20:
                result.append("\\u{\(hexString(scalar.value, minWidth: 4))}")
            default:
                if escapeNonASCII && scalar.value > 0x7F {
                    result.append("\\u{\(hexString(scalar.value, minWidth: 4))}")
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }

        return result
    }

    nonisolated private static func escapeJavaScriptString(_ input: String, escapeNonASCII: Bool) -> String {
        var result = String()
        result.reserveCapacity(input.count)

        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x5C: result.append("\\\\") // \
            case 0x22: result.append("\\\"") // "
            case 0x27: result.append("\\'")  // '
            case 0x0A: result.append("\\n")  // LF
            case 0x0D: result.append("\\r")  // CR
            case 0x09: result.append("\\t")  // TAB
            case 0x08: result.append("\\b")  // BS
            case 0x0C: result.append("\\f")  // FF
            case 0x00..<0x20:
                result.append("\\u\(hexString(scalar.value, minWidth: 4))")
            default:
                if escapeNonASCII && scalar.value > 0x7F {
                    result.append(formatUTF16Escapes(for: scalar))
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }

        return result
    }

    nonisolated private static func unescapeQuotedString(_ input: String) -> String {
        guard input.contains("\\") else { return input }

        let scalars = Array(input.unicodeScalars)
        var result = String()
        result.reserveCapacity(input.count)

        var index = 0
        while index < scalars.count {
            let current = scalars[index]
            guard current.value == 0x5C, index + 1 < scalars.count else { // '\'
                result.unicodeScalars.append(current)
                index += 1
                continue
            }

            let next = scalars[index + 1]
            switch next.value {
            case 0x22: // \"
                result.append("\"")
                index += 2
            case 0x27: // \'
                result.append("'")
                index += 2
            case 0x5C: // \\
                result.append("\\")
                index += 2
            case 0x2F: // \/
                result.append("/")
                index += 2
            case 0x6E: // \n
                result.append("\n")
                index += 2
            case 0x72: // \r
                result.append("\r")
                index += 2
            case 0x74: // \t
                result.append("\t")
                index += 2
            case 0x62: // \b
                result.unicodeScalars.append(Unicode.Scalar(0x08))
                index += 2
            case 0x66: // \f
                result.unicodeScalars.append(Unicode.Scalar(0x0C))
                index += 2
            case 0x30: // \0
                result.unicodeScalars.append(Unicode.Scalar(0x00))
                index += 2
            case 0x78: // \xXX
                if let (scalar, newIndex) = parseHexEscape(in: scalars, startingAt: index + 2, count: 2) {
                    result.unicodeScalars.append(scalar)
                    index = newIndex
                } else {
                    result.unicodeScalars.append(current)
                    index += 1
                }
            case 0x75: // \uXXXX or \u{...}
                if index + 2 < scalars.count, scalars[index + 2].value == 0x7B { // '{'
                    if let (scalar, newIndex) = parseBracedUnicodeEscape(in: scalars, openBraceAt: index + 2) {
                        result.unicodeScalars.append(scalar)
                        index = newIndex
                    } else {
                        result.unicodeScalars.append(current)
                        index += 1
                    }
                } else if let (scalar, newIndex) = parseUTF16UnicodeEscape(in: scalars, digitsAt: index + 2) {
                    result.unicodeScalars.append(scalar)
                    index = newIndex
                } else {
                    result.unicodeScalars.append(current)
                    index += 1
                }
            default:
                // Leave unrecognized escape sequences intact.
                result.unicodeScalars.append(current)
                index += 1
            }
        }

        return result
    }

    // MARK: - Escape Parsing Helpers

    nonisolated private static func parseHexEscape(
        in scalars: [Unicode.Scalar],
        startingAt start: Int,
        count: Int
    ) -> (Unicode.Scalar, Int)? {
        guard start + count <= scalars.count else { return nil }
        var value: UInt32 = 0
        for offset in 0..<count {
            guard let digit = hexValue(scalars[start + offset]) else { return nil }
            value = (value << 4) | digit
        }
        guard let scalar = Unicode.Scalar(value) else { return nil }
        return (scalar, start + count)
    }

    nonisolated private static func parseBracedUnicodeEscape(
        in scalars: [Unicode.Scalar],
        openBraceAt braceIndex: Int
    ) -> (Unicode.Scalar, Int)? {
        var cursor = braceIndex + 1
        var value: UInt32 = 0
        var digitCount = 0

        while cursor < scalars.count {
            let scalar = scalars[cursor]
            if scalar.value == 0x7D { // '}'
                guard digitCount >= 1, digitCount <= 8,
                      let resolved = Unicode.Scalar(value) else {
                    return nil
                }
                return (resolved, cursor + 1)
            }
            guard digitCount < 8, let digit = hexValue(scalar) else {
                return nil
            }
            value = (value << 4) | digit
            digitCount += 1
            cursor += 1
        }

        return nil
    }

    nonisolated private static func parseUTF16UnicodeEscape(
        in scalars: [Unicode.Scalar],
        digitsAt start: Int
    ) -> (Unicode.Scalar, Int)? {
        guard let firstUnit = parse4HexDigits(in: scalars, startingAt: start) else {
            return nil
        }

        // High surrogate (0xD800...0xDBFF) must pair with trailing \uYYYY low surrogate (0xDC00...0xDFFF).
        if (0xD800...0xDBFF).contains(firstUnit) {
            let nextEscapeStart = start + 4
            guard nextEscapeStart + 5 < scalars.count,
                  scalars[nextEscapeStart].value == 0x5C,     // '\'
                  scalars[nextEscapeStart + 1].value == 0x75, // 'u'
                  let secondUnit = parse4HexDigits(in: scalars, startingAt: nextEscapeStart + 2),
                  (0xDC00...0xDFFF).contains(secondUnit) else {
                return nil
            }

            let combined = 0x10000
                + ((UInt32(firstUnit) - 0xD800) << 10)
                + (UInt32(secondUnit) - 0xDC00)

            guard let scalar = Unicode.Scalar(combined) else { return nil }
            return (scalar, nextEscapeStart + 6)
        }

        guard let scalar = Unicode.Scalar(UInt32(firstUnit)) else {
            return nil
        }
        return (scalar, start + 4)
    }

    nonisolated private static func parse4HexDigits(
        in scalars: [Unicode.Scalar],
        startingAt start: Int
    ) -> UInt16? {
        guard start + 4 <= scalars.count else { return nil }
        var value: UInt16 = 0
        for offset in 0..<4 {
            guard let digit = hexValue(scalars[start + offset]) else { return nil }
            value = (value << 4) | UInt16(digit)
        }
        return value
    }

    // MARK: - Formatting & Classification Helpers

    nonisolated private static func formatUTF16Escapes(for scalar: Unicode.Scalar) -> String {
        scalar.utf16
            .map { "\\u\(hexString(UInt32($0), minWidth: 4))" }
            .joined()
    }

    nonisolated private static func hexString(_ value: UInt32, minWidth: Int) -> String {
        let raw = String(value, radix: 16, uppercase: true)
        if raw.count >= minWidth {
            return raw
        }
        return String(repeating: "0", count: minWidth - raw.count) + raw
    }

    nonisolated private static func displayText(for scalar: Unicode.Scalar) -> String {
        if let label = asciiControlLabels[scalar.value] {
            return label
        }
        if (0x80...0x9F).contains(scalar.value) {
            return "<C1 0x\(hexString(scalar.value, minWidth: 2))>"
        }
        return String(scalar)
    }

    nonisolated private static func classify(_ scalar: Unicode.Scalar) -> String {
        let v = scalar.value
        if v < 0x20 || v == 0x7F {
            return "ASCII Control"
        }
        if v <= 0x7E {
            return "ASCII Printable"
        }
        if (0x0980...0x09FF).contains(v) {
            return "Bengali"
        }
        if (0x00C0...0x024F).contains(v) || (0x1E00...0x1EFF).contains(v) {
            return "Latin / Extended"
        }
        if scalar.properties.isEmojiPresentation
            || scalar.properties.isEmoji
            || (0x2000...0x2BFF).contains(v)
            || (0x1F000...0x1FAFF).contains(v)
            || (0xFE00...0xFE0F).contains(v)
            || v == 0x200D {
            return "Emoji / Symbol"
        }
        if (0x00A0...0x00BF).contains(v) {
            return "Latin / Extended"
        }
        return "Unicode"
    }

    nonisolated private static func isASCIIHexDigit(_ scalar: Unicode.Scalar) -> Bool {
        hexValue(scalar) != nil
    }

    nonisolated private static func hexValue(_ scalar: Unicode.Scalar) -> UInt32? {
        let v = scalar.value
        switch v {
        case 0x30...0x39: return v - 0x30
        case 0x41...0x46: return v - 0x41 + 10
        case 0x61...0x66: return v - 0x61 + 10
        default: return nil
        }
    }
}
