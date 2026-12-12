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

final class DeveloperToolService: @unchecked Sendable {
    nonisolated static let shared = DeveloperToolService()
    private init() {}

    private nonisolated static let keyRegex = try? NSRegularExpression(pattern: "\"[^\"]+\"(?=\\s*:)")
    private nonisolated static let stringRegex = try? NSRegularExpression(pattern: "\"[^\"]+\"(?!\\s*:)")
    private nonisolated static let numberRegex = try? NSRegularExpression(pattern: #"-?\d+(\.\d+)?([eE][+-]?\d+)?"#)
    private nonisolated static let boolNullRegex = try? NSRegularExpression(pattern: "\\b(true|false|null)\\b", options: .caseInsensitive)
    private nonisolated static let punctRegex = try? NSRegularExpression(pattern: "[{}\\[\\]:,]")

    /// Returns attributes for JSON tokens in a specific range.
    nonisolated func highlightAttributes(for text: String, range: NSRange, isDark: Bool) -> [(range: NSRange, attributes: [NSAttributedString.Key: Any])] {
        // Clamp the requested range to the actual string first. Passing an
        // NSRange beyond (or on an empty) string to NSRegularExpression
        // throws NSRangeException, which aborts the app under AppKit.
        let totalLength = (text as NSString).length
        guard totalLength > 0 else { return [] }
        let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: totalLength))
        guard safeRange.location != NSNotFound, safeRange.length > 0 else { return [] }

        var results: [(range: NSRange, attributes: [NSAttributedString.Key: Any])] = []

        // Use dynamic colors so they adapt to Light/Dark automatically, but we also respect isDark for custom tones
        let keyColor = (isDark ? NSColor(srgbRed: 0.45, green: 0.72, blue: 1.0, alpha: 1.0) : NSColor.systemBlue.usingColorSpace(.sRGB)) ?? NSColor.systemBlue
        let stringColor = (isDark ? NSColor(srgbRed: 0.35, green: 0.85, blue: 0.55, alpha: 1.0) : NSColor.systemGreen.usingColorSpace(.sRGB)) ?? NSColor.systemGreen
        let numberColor = (isDark ? NSColor(srgbRed: 1.0, green: 0.68, blue: 0.35, alpha: 1.0) : NSColor.systemOrange.usingColorSpace(.sRGB)) ?? NSColor.systemOrange
        let boolNullColor = (isDark ? NSColor(srgbRed: 0.85, green: 0.55, blue: 1.0, alpha: 1.0) : NSColor.systemPurple.usingColorSpace(.sRGB)) ?? NSColor.systemPurple
        let punctColor: NSColor = NSColor.secondaryLabelColor.usingColorSpace(.sRGB) ?? NSColor.secondaryLabelColor

        // Order matters: later temporary attributes win for the same key.
        // Punctuation/numbers/booleans go first so digits or braces inside a
        // quoted string are not recolored; strings next; keys last so a
        // `"key"` (which also matches the string pattern) stays key-colored.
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

    nonisolated func formatJSON(_ input: String) throws -> String {
        guard let data = input.data(using: .utf8) else { throw NSError(domain: "Invalid Input", code: 0) }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let prettyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        guard let prettyString = String(data: prettyData, encoding: .utf8) else { throw NSError(domain: "Encoding Error", code: 1) }
        return prettyString
    }

    nonisolated func minifyJSON(_ input: String) throws -> String {
        guard let data = input.data(using: .utf8) else { throw NSError(domain: "Invalid Input", code: 0) }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let compactData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.sortedKeys, .withoutEscapingSlashes])
        guard let compactString = String(data: compactData, encoding: .utf8) else { throw NSError(domain: "Encoding Error", code: 1) }
        return compactString
    }

    nonisolated func encodeBase64(_ input: String) -> String? {
        guard let data = input.data(using: .utf8) else { return nil }
        return data.base64EncodedString()
    }

    nonisolated func decodeBase64(_ input: String) -> String? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    nonisolated func urlEncode(_ input: String, mode: URLCodingMode = .full) -> String? {
        switch mode {
        case .full:
            return input.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        case .component:
            // Single query component: also encode the query delimiters & and =
            // (and +, which decoders read as a space), leaving only unreserved
            // characters and percent-escapes intact.
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+")
            return input.addingPercentEncoding(withAllowedCharacters: allowed)
        }
    }

    nonisolated func urlDecode(_ input: String) -> String? {
        return input.removingPercentEncoding
    }

    nonisolated func validateJSON(_ input: String) -> (isValid: Bool, message: String) {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (true, "Ready")
        }

        guard let data = input.data(using: .utf8) else {
            return (false, "Cannot convert text to UTF-8")
        }

        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [])
            return (true, "Valid JSON")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    nonisolated func getErrorLocation(in input: String, error: NSError) -> (line: Int, column: Int)? {
        var byteOffset: Int? = error.userInfo["NSJSONSerializationErrorIndex"] as? Int

        if byteOffset == nil, let debugDesc = error.userInfo["NSDebugDescription"] as? String {
            if let match = debugDesc.range(of: #"character (\d+)"#, options: .regularExpression) {
                let numStr = debugDesc[match].replacingOccurrences(of: "character ", with: "")
                byteOffset = Int(numStr)
            }
        }

        guard let offset = byteOffset else { return nil }

        let data = input.data(using: .utf8) ?? Data()
        let substring = String(data: data.prefix(offset), encoding: .utf8) ?? ""
        let lines = substring.components(separatedBy: "\n")
        let line = max(1, lines.count)
        let column = (lines.last?.count ?? 0) + 1

        return (line, column)
    }
}
