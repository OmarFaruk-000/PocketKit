//
//  DeveloperToolService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

/// How a URL string is treated when percent-coding.
/// - fullURL: the whole string is one URL (query delimiters ?, &, = pass through).
/// - component: the string is a single query component (reserved delimiters are encoded).
enum URLCodingMode {
    case full
    case component
}

final class DeveloperToolService {
    static let shared = DeveloperToolService()
    private init() {}

    func formatJSON(_ input: String) throws -> String {
        guard let data = input.data(using: .utf8) else { throw NSError(domain: "Invalid Input", code: 0) }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let prettyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys])
        guard let prettyString = String(data: prettyData, encoding: .utf8) else { throw NSError(domain: "Encoding Error", code: 1) }
        return prettyString
    }

    func minifyJSON(_ input: String) throws -> String {
        guard let data = input.data(using: .utf8) else { throw NSError(domain: "Invalid Input", code: 0) }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let compactData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.sortedKeys])
        guard let compactString = String(data: compactData, encoding: .utf8) else { throw NSError(domain: "Encoding Error", code: 1) }
        return compactString
    }

    func encodeBase64(_ input: String) -> String? {
        guard let data = input.data(using: .utf8) else { return nil }
        return data.base64EncodedString()
    }

    func decodeBase64(_ input: String) -> String? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func urlEncode(_ input: String, mode: URLCodingMode = .full) -> String? {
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

    func urlDecode(_ input: String) -> String? {
        return input.removingPercentEncoding
    }

    func validateJSON(_ input: String) -> (isValid: Bool, message: String) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (false, "Text is empty")
        }

        guard let data = input.data(using: .utf8) else {
            return (false, "Cannot convert text to UTF-8")
        }

        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [])
            return (true, "Valid JSON structure")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func getErrorLocation(in input: String, error: NSError) -> (line: Int, column: Int)? {
        // Simple extraction for JSON error offset
        guard let offset = error.userInfo["NSJSONSerializationErrorIndex"] as? Int else { return nil }

        let substring = String(input.prefix(offset))
        let lines = substring.components(separatedBy: .newlines)
        let line = lines.count
        let column = (lines.last?.count ?? 0) + 1

        return (line, column)
    }
}
