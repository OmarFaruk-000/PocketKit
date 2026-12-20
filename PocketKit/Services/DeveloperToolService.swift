//
//  DeveloperToolService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation
import AppKit

/// How a URL string is treated when percent-coding.
/// - fullURL: the whole string is one URL (query delimiters ?, &, = pass through).
/// - component: the string is a single query component (reserved delimiters are encoded).
enum URLCodingMode: Sendable {
    case full
    case component
}

/// Structured JSON syntax error from the byte-stream engine.
struct JSONSyntaxError: Error, LocalizedError, CustomStringConvertible, Sendable {
    let line: Int
    let column: Int
    let reason: String
    var description: String { "Invalid JSON at Line \(line), Column \(column): \(reason)" }
    var errorDescription: String? { description }
}

final class DeveloperToolService: @unchecked Sendable {
    nonisolated static let shared = DeveloperToolService()
    private nonisolated init() {}

    // MARK: - Legacy regex highlighter (kept for viewport use on small docs)

    private nonisolated static let keyRegex = try? NSRegularExpression(pattern: "\"[^\"]+\"(?=\\s*:)")
    private nonisolated static let stringRegex = try? NSRegularExpression(pattern: "\"[^\"]+\"(?!\\s*:)")
    private nonisolated static let numberRegex = try? NSRegularExpression(pattern: #"-?\d+(\.\d+)?([eE][+-]?\d+)?"#)
    private nonisolated static let boolNullRegex = try? NSRegularExpression(pattern: "\\b(true|false|null)\\b", options: .caseInsensitive)
    private nonisolated static let punctRegex = try? NSRegularExpression(pattern: "[{}\\[\\]:,]")

    nonisolated func highlightAttributes(for text: String, range: NSRange, isDark: Bool) -> [(range: NSRange, attributes: [NSAttributedString.Key: Any])] {
        let totalLength = (text as NSString).length
        guard totalLength > 0 else { return [] }
        let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: totalLength))
        guard safeRange.location != NSNotFound, safeRange.length > 0 else { return [] }

        var results: [(range: NSRange, attributes: [NSAttributedString.Key: Any])] = []
        let keyColor = (isDark ? NSColor(srgbRed: 0.45, green: 0.72, blue: 1.0, alpha: 1.0) : NSColor.systemBlue.usingColorSpace(.sRGB)) ?? NSColor.systemBlue
        let stringColor = (isDark ? NSColor(srgbRed: 0.35, green: 0.85, blue: 0.55, alpha: 1.0) : NSColor.systemGreen.usingColorSpace(.sRGB)) ?? NSColor.systemGreen
        let numberColor = (isDark ? NSColor(srgbRed: 1.0, green: 0.68, blue: 0.35, alpha: 1.0) : NSColor.systemOrange.usingColorSpace(.sRGB)) ?? NSColor.systemOrange
        let boolNullColor = (isDark ? NSColor(srgbRed: 0.85, green: 0.55, blue: 1.0, alpha: 1.0) : NSColor.systemPurple.usingColorSpace(.sRGB)) ?? NSColor.systemPurple
        let punctColor: NSColor = NSColor.secondaryLabelColor.usingColorSpace(.sRGB) ?? NSColor.secondaryLabelColor

        let regexPairs: [(NSRegularExpression?, NSColor)] = [
            (Self.punctRegex, punctColor),
            (Self.numberRegex, numberColor),
            (Self.boolNullRegex, boolNullColor),
            (Self.stringRegex, stringColor),
            (Self.keyRegex, keyColor)
        ]

        for (regex, color) in regexPairs {
            if let regex = regex {
                regex.enumerateMatches(in: text, options: [], range: safeRange) { match, _, _ in
                    if let matchRange = match?.range,
                       matchRange.location != NSNotFound,
                       matchRange.length > 0,
                       NSMaxRange(matchRange) <= totalLength {
                        results.append((range: matchRange, attributes: [.foregroundColor: color]))
                    }
                }
            }
        }
        return results
    }

    // MARK: - Zero-tree UTF-8 byte-stream JSON engine

    @inline(__always) nonisolated private static func isWS(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09
    }
    @inline(__always) nonisolated private static func isHex(_ b: UInt8) -> Bool {
        (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
    }

    nonisolated private struct Cursor {
        let bytes: [UInt8]
        var pos = 0
        var line = 1
        var col = 1
        var lastCancelCheck = 0
        @inline(__always) mutating func advance() {
            guard pos < bytes.count else { return }
            let b = bytes[pos]
            pos += 1
            if b == 0x0A { line += 1; col = 1 }
            else if (b & 0xC0) != 0x80 { col += 1 } // Only increment on UTF-8 lead byte (not continuation bytes 10xxxxxx)
        }
        @inline(__always) func peek() -> UInt8? { pos < bytes.count ? bytes[pos] : nil }
        mutating func skipWS() {
            while let b = peek(), DeveloperToolService.isWS(b) { advance() }
        }
        mutating func checkCancel() throws {
            if pos - lastCancelCheck >= 32768 {
                lastCancelCheck = pos
                try Task.checkCancellation()
            }
        }
    }

    nonisolated private static func err(_ c: Cursor, _ reason: String) -> JSONSyntaxError {
        JSONSyntaxError(line: c.line, column: c.col, reason: reason)
    }

    nonisolated private func scanString(_ c: inout Cursor, into out: inout ContiguousArray<UInt8>) throws {
        out.append(0x22); c.advance()
        while true {
            guard let b = c.peek() else { throw Self.err(c, "Unterminated string") }
            if b == 0x22 { out.append(b); c.advance(); return }
            if b == 0x5C {
                out.append(b); c.advance()
                guard let e = c.peek() else { throw Self.err(c, "Unterminated string escape") }
                switch e {
                case 0x22, 0x5C, 0x2F, 0x62, 0x66, 0x6E, 0x72, 0x74:
                    out.append(e); c.advance()
                case 0x75:
                    out.append(e); c.advance()
                    for _ in 0..<4 {
                        guard let h = c.peek(), Self.isHex(h) else { throw Self.err(c, "Invalid \\u escape") }
                        out.append(h); c.advance()
                    }
                default:
                    throw Self.err(c, "Invalid escape sequence")
                }
                continue
            }
            if b < 0x20 { throw Self.err(c, "Control character in string") }
            out.append(b); c.advance()
        }
    }

    nonisolated private func scanStringValidateOnly(_ c: inout Cursor) throws {
        var sink = ContiguousArray<UInt8>()
        try scanString(&c, into: &sink)
    }

    nonisolated private func scanNumber(_ c: inout Cursor, into out: inout ContiguousArray<UInt8>) throws {
        if c.peek() == 0x2D { out.append(0x2D); c.advance() }
        guard let first = c.peek(), first >= 0x30, first <= 0x39 else { throw Self.err(c, "Invalid number") }
        if first == 0x30 {
            out.append(first); c.advance()
            if let n = c.peek(), n >= 0x30, n <= 0x39 { throw Self.err(c, "Leading zero in number") }
        } else {
            while let b = c.peek(), b >= 0x30, b <= 0x39 { out.append(b); c.advance() }
        }
        if c.peek() == 0x2E {
            out.append(0x2E); c.advance()
            guard let fc = c.peek(), fc >= 0x30, fc <= 0x39 else { throw Self.err(c, "Invalid number: expected digit after '.'") }
            while let b = c.peek(), b >= 0x30, b <= 0x39 { out.append(b); c.advance() }
        } else if let peek = c.peek(), peek >= 0x30, peek <= 0x39 {
            throw Self.err(c, "Invalid number: unexpected digit")
        }
        if let b = c.peek(), b == 0x65 || b == 0x45 {
            out.append(b); c.advance()
            if let sg = c.peek(), sg == 0x2B || sg == 0x2D { out.append(sg); c.advance() }
            guard let d = c.peek(), d >= 0x30, d <= 0x39 else { throw Self.err(c, "Invalid number: expected exponent digits") }
            while let d = c.peek(), d >= 0x30, d <= 0x39 { out.append(d); c.advance() }
        } else if let b = c.peek(), (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) {
            throw Self.err(c, "Invalid number: unexpected character in exponent or suffix")
        }
    }

    nonisolated private func scanLiteral(_ c: inout Cursor, word: [UInt8], into out: inout ContiguousArray<UInt8>) throws {
        for expected in word {
            guard let b = c.peek() else { throw Self.err(c, "Incomplete literal") }
            guard b == expected else { throw Self.err(c, "Invalid literal") }
            out.append(b); c.advance()
        }
    }

    nonisolated private enum Mode: Sendable { case validate, format, minify }

    nonisolated private static func nextState(stack: [Bool]) -> Int {
        // 0=end, 1=objectNext, 2=arrayNext  (avoid nested enum-in-func isolation issues)
        guard let top = stack.last else { return 0 }
        return top ? 1 : 2
    }

    nonisolated private func process(_ bytes: [UInt8], mode: Mode) throws -> ContiguousArray<UInt8> {
        var c = Cursor(bytes: bytes)
        var out = ContiguousArray<UInt8>()
        if mode == .format { out.reserveCapacity(bytes.count + bytes.count / 8 + 1024) }
        else if mode == .minify { out.reserveCapacity(bytes.count) }
        let collecting = (mode != .validate)
        var stack: [Bool] = []
        // states: 0=value 1=objectKeyOrEnd 2=objectColon 3=objectValue 4=objectNext 5=arrayValueOrEnd 6=arrayNext 7=end
        var state = 0
        var depth = 0
        func indent() {
            guard mode == .format else { return }
            out.append(0x0A)
            for _ in 0..<(depth * 2) { out.append(0x20) }
        }
        c.skipWS()
        guard c.peek() != nil else { return out }
        while state != 7 {
            try c.checkCancel()
            switch state {
            case 0: // value
                c.skipWS()
                guard let b = c.peek() else { throw Self.err(c, "Unexpected end of input") }
                switch b {
                case 0x7B:
                    if collecting { out.append(b) }; c.advance()
                    stack.append(true); depth += 1
                    let saved = c
                    c.skipWS()
                    if c.peek() == 0x7D {
                        if collecting { out.append(0x7D) }; c.advance(); stack.removeLast(); depth -= 1
                        let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                    } else {
                        c = saved; indent(); state = 1
                    }
                case 0x5B:
                    if collecting { out.append(b) }; c.advance()
                    stack.append(false); depth += 1
                    let saved = c
                    c.skipWS()
                    if c.peek() == 0x5D {
                        if collecting { out.append(0x5D) }; c.advance(); stack.removeLast(); depth -= 1
                        let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                    } else {
                        c = saved; indent(); state = 5
                    }
                case 0x22:
                    if collecting { try scanString(&c, into: &out) } else { try scanStringValidateOnly(&c) }
                    let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                case 0x74: // 't'
                    if collecting { try scanLiteral(&c, word: [0x74,0x72,0x75,0x65], into: &out) } else { var s = ContiguousArray<UInt8>(); try scanLiteral(&c, word: [0x74,0x72,0x75,0x65], into: &s) }
                    let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                case 0x66: // 'f'
                    if collecting { try scanLiteral(&c, word: [0x66,0x61,0x6C,0x73,0x65], into: &out) } else { var s = ContiguousArray<UInt8>(); try scanLiteral(&c, word: [0x66,0x61,0x6C,0x73,0x65], into: &s) }
                    let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                case 0x6E: // 'n'
                    if collecting { try scanLiteral(&c, word: [0x6E,0x75,0x6C,0x6C], into: &out) } else { var s = ContiguousArray<UInt8>(); try scanLiteral(&c, word: [0x6E,0x75,0x6C,0x6C], into: &s) }
                    let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                case 0x2D, 0x30...0x39: // '-', '0'-'9'
                    if collecting { try scanNumber(&c, into: &out) } else { var s = ContiguousArray<UInt8>(); try scanNumber(&c, into: &s) }
                    let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                default:
                    throw Self.err(c, "Invalid start of JSON value: unexpected byte 0x\(String(format: "%02X", b))")
                }
            case 1: // objectKeyOrEnd
                c.skipWS()
                guard let b = c.peek() else { throw Self.err(c, "Unexpected end of input in object") }
                if b == 0x7D { throw Self.err(c, "Unexpected '}' in object") }
                guard b == 0x22 else { throw Self.err(c, "Expected object key string") }
                if collecting { try scanString(&c, into: &out) } else { try scanStringValidateOnly(&c) }
                state = 2
            case 2: // objectColon
                c.skipWS()
                guard c.peek() == 0x3A else { throw Self.err(c, "Expected ':' after object key") }
                if collecting { out.append(0x3A) }; c.advance()
                if mode == .format { out.append(0x20) }
                state = 3
            case 3: // objectValue
                c.skipWS()
                if let b = c.peek(), b == 0x7D { throw Self.err(c, "Unexpected '}' in object") }
                state = 0
            case 5: // arrayValueOrEnd
                c.skipWS()
                if let b = c.peek(), b == 0x5D { throw Self.err(c, "Unexpected ']' in array") }
                state = 0
            case 4: // objectNext
                c.skipWS()
                guard let b = c.peek() else { throw Self.err(c, "Unexpected end of input in object") }
                if b == 0x2C {
                    if collecting { out.append(b) }; c.advance(); indent(); state = 1
                } else if b == 0x7D {
                    depth -= 1; stack.removeLast(); indent()
                    if collecting { out.append(b) }; c.advance()
                    let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                } else { throw Self.err(c, "Expected ',' or '}' in object") }
            case 6: // arrayNext
                c.skipWS()
                guard let b = c.peek() else { throw Self.err(c, "Unexpected end of input in array") }
                if b == 0x2C {
                    if collecting { out.append(b) }; c.advance(); indent(); state = 0
                } else if b == 0x5D {
                    depth -= 1; stack.removeLast(); indent()
                    if collecting { out.append(b) }; c.advance()
                    let ns = Self.nextState(stack: stack); state = (ns == 0 ? 7 : (ns == 1 ? 4 : 6))
                } else { throw Self.err(c, "Expected ',' or ']' in array") }
            default:
                state = 7
            }
        }
        c.skipWS()
        if c.peek() != nil { throw Self.err(c, "Trailing characters after top-level value") }
        if !stack.isEmpty { throw Self.err(c, "Unclosed container") }
        if mode == .format { out.append(0x0A) }
        return out
    }

    nonisolated func formatJSON(_ input: String) throws -> String {
        let bytes = Array(input.utf8)
        let out = try process(bytes, mode: .format)
        return String(decoding: out, as: UTF8.self)
    }

    nonisolated func minifyJSON(_ input: String) throws -> String {
        let bytes = Array(input.utf8)
        let out = try process(bytes, mode: .minify)
        return String(decoding: out, as: UTF8.self)
    }

    nonisolated func validateJSONDetailed(_ input: String) -> (isValid: Bool, message: String, line: Int?, column: Int?) {
        var hasNonWS = false
        for b in input.utf8 { if !Self.isWS(b) { hasNonWS = true; break } }
        if !hasNonWS { return (true, "Ready", nil, nil) }
        do {
            _ = try process(Array(input.utf8), mode: .validate)
            return (true, "Valid JSON", nil, nil)
        } catch let e as JSONSyntaxError {
            return (false, e.description, e.line, e.column)
        } catch is CancellationError {
            return (false, "Cancelled", nil, nil)
        } catch {
            return (false, "Invalid JSON: \\(error.localizedDescription)", nil, nil)
        }
    }

    nonisolated func validateJSON(_ input: String) -> (isValid: Bool, message: String) {
        let r = validateJSONDetailed(input)
        return (r.isValid, r.message)
    }

    nonisolated func getErrorLocation(in input: String, error: NSError) -> (line: Int, column: Int)? {
        // Legacy compat: byte-stream errors carry line/col directly in the VM path.
        // For NSError from other sources, fall back to JSONSerialization index parsing.
        var byteOffset: Int? = error.userInfo["NSJSONSerializationErrorIndex"] as? Int
        if byteOffset == nil, let debugDesc = error.userInfo["NSDebugDescription"] as? String {
            if let match = debugDesc.range(of: #"character (\\d+)"#, options: .regularExpression) {
                let numStr = debugDesc[match].replacingOccurrences(of: "character ", with: "")
                byteOffset = Int(numStr)
            }
        }
        guard let offset = byteOffset else { return nil }
        let data = input.data(using: .utf8) ?? Data()
        let substring = String(data: data.prefix(offset), encoding: .utf8) ?? ""
        let lines = substring.components(separatedBy: "\\n")
        let line = max(1, lines.count)
        let column = (lines.last?.count ?? 0) + 1
        return (line, column)
    }


    // MARK: - Byte-buffer entry points (Large-File Mode, >=25 MB)
    // These feed the exact same `process` state machine; the <25 MB
    // String entry points above are unchanged.

    nonisolated func formatJSON(bytes: Data) throws -> String {
        let out = try process(Array(bytes), mode: .format)
        return String(decoding: out, as: UTF8.self)
    }

    nonisolated func minifyJSON(bytes: Data) throws -> String {
        let out = try process(Array(bytes), mode: .minify)
        return String(decoding: out, as: UTF8.self)
    }

    nonisolated func validateJSONDetailed(bytes: Data) -> (isValid: Bool, message: String, line: Int?, column: Int?) {
        var hasNonWS = false
        for b in bytes { if !Self.isWS(b) { hasNonWS = true; break } }
        if !hasNonWS { return (true, "Ready", nil, nil) }
        do {
            _ = try process(Array(bytes), mode: .validate)
            return (true, "Valid JSON", nil, nil)
        } catch let e as JSONSyntaxError {
            return (false, e.description, e.line, e.column)
        } catch is CancellationError {
            return (false, "Cancelled", nil, nil)
        } catch {
            return (false, "Invalid JSON: \(error.localizedDescription)", nil, nil)
        }
    }

    /// Line-offset index over a raw byte buffer (Step 4): `[UInt32]`
    /// newline byte offsets, built by `LargeFileManager` off-main-thread
    /// in the view-model path; this synchronous variant serves callers
    /// that already hold `Data`.
    nonisolated func getNewlineOffsets(bytes: Data) -> [UInt32] {
        var offsets: [UInt32] = [0]
        for (index, byte) in bytes.enumerated() where byte == 0x0A {
            offsets.append(UInt32(index + 1))
        }
        return offsets
    }

    // MARK: - Non-JSON tools

    nonisolated func encodeBase64(_ input: String) -> String? {
        guard let data = input.data(using: .utf8) else { return nil }
        return data.base64EncodedString()
    }

    nonisolated func decodeBase64(_ input: String) -> String? {
        var cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)

        // Handle URL-safe modifications
        cleaned = cleaned.replacingOccurrences(of: "-", with: "+")
        cleaned = cleaned.replacingOccurrences(of: "_", with: "/")

        // Add padding if missing
        let remainder = cleaned.count % 4
        if remainder > 0 {
            cleaned.append(String(repeating: "=", count: 4 - remainder))
        }

        // Strictly check for invalid characters: [A-Za-z0-9+/=]
        let base64Charset = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        if !CharacterSet(charactersIn: cleaned).isSubset(of: base64Charset) {
            return nil
        }

        guard let data = Data(base64Encoded: cleaned) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    nonisolated func urlEncode(_ input: String, mode: URLCodingMode = .full) -> String? {
        switch mode {
        case .full:
            // For full URL mode, preserve # (fragment), ?, &, = as delimiters
            var allowed = CharacterSet.urlQueryAllowed
            allowed.insert("#") // Preserve fragment delimiter
            return input.addingPercentEncoding(withAllowedCharacters: allowed)
        case .component:
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+")
            return input.addingPercentEncoding(withAllowedCharacters: allowed)
        }
    }

    nonisolated func urlDecode(_ input: String) -> String? {
        return input.removingPercentEncoding
    }
}

