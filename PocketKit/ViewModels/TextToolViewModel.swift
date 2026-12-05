//
//  TextToolViewModel.swift
//  PocketKit
//

import SwiftUI
import AppKit

@Observable
final class TextToolViewModel {
    var text: String = "{\n  \"name\": \"PocketKit\",\n  \"platform\": \"macOS\",\n  \"features\": [\"QR Code\", \"Unit Converter\", \"Developer Tools\"]\n}" {
        didSet {
            calculateStats()
        }
    }

    var stats: TextStatistics = .empty
    var alertMessage: String?
    var showAlert: Bool = false

    init() {
        calculateStats()
    }

    func calculateStats() {
        let chars = text.count
        let charsNoSpaces = text.filter { !$0.isWhitespace }.count

        // Word count
        let words = text.split { $0.isWhitespace || $0.isPunctuation }.count

        // Line count
        let lines = text.isEmpty ? 0 : text.components(separatedBy: .newlines).count

        // Byte count
        let bytes = text.utf8.count

        stats = TextStatistics(
            characterCount: chars,
            characterCountWithoutSpaces: charsNoSpaces,
            wordCount: words,
            lineCount: lines,
            byteCount: bytes
        )
    }

    func encodeBase64() {
        guard let data = text.data(using: .utf8) else {
            showError("Failed to encode text to UTF-8.")
            return
        }
        text = data.base64EncodedString(options: .lineLength64Characters)
    }

    func decodeBase64() {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else {
            showError("Invalid Base64 string.")
            return
        }
        guard let decoded = String(data: data, encoding: .utf8) else {
            showError("Decoded data is not valid UTF-8 string.")
            return
        }
        text = decoded
    }

    func formatJSON() {
        guard let data = text.data(using: .utf8) else {
            showError("Invalid text encoding.")
            return
        }

        do {
            let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
            let prettyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys])
            if let prettyString = String(data: prettyData, encoding: .utf8) {
                text = prettyString
            }
        } catch {
            showError("JSON Parsing Error: \(error.localizedDescription)")
        }
    }

    func minifyJSON() {
        guard let data = text.data(using: .utf8) else {
            showError("Invalid text encoding.")
            return
        }

        do {
            let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
            let compactData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.sortedKeys])
            if let compactString = String(data: compactData, encoding: .utf8) {
                text = compactString
            }
        } catch {
            showError("JSON Parsing Error: \(error.localizedDescription)")
        }
    }

    func validateJSON() -> (isValid: Bool, message: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (false, "Text is empty")
        }

        guard let data = text.data(using: .utf8) else {
            return (false, "Cannot convert text to UTF-8")
        }

        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [])
            return (true, "Valid JSON structure")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func copyToClipboard() {
        PasteboardHelper.copy(text: text)
    }

    func pasteFromClipboard() {
        if let string = NSPasteboard.general.string(forType: .string) {
            text = string
        }
    }

    func clear() {
        text = ""
    }

    private func showError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}
