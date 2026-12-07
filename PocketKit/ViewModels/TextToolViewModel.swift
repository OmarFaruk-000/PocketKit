//
//  TextToolViewModel.swift
//  PocketKit
//

import SwiftUI
import AppKit

@Observable
final class TextToolViewModel {
    var inputText: String = "{\n  \"name\": \"PocketKit\",\n  \"platform\": \"macOS\",\n  \"features\": [\"QR Code\", \"Unit Converter\", \"Developer Tools\"]\n}" {
        didSet {
            calculateStats()
        }
    }
    var outputText: String = ""

    var stats: TextStatistics = .empty
    var alertMessage: String?
    var showAlert: Bool = false

    init() {
        calculateStats()
    }

    func loadSample(for tool: DeveloperTool) {
        switch tool {
        case .json:
            inputText = "{\n  \"app\": \"PocketKit\",\n  \"version\": \"1.0.0\",\n  \"active\": true,\n  \"features\": [\n    \"QR Studio\",\n    \"Unit Converter\",\n    \"Dev Tools\"\n  ]\n}"
        case .base64:
            inputText = "PocketKit is an amazing macOS utility suite."
        case .url:
            inputText = "https://github.com/maruf/PocketKit?ref=claudecode&mode=pro"
        }
    }

    func calculateStats() {
        let chars = inputText.count
        let charsNoSpaces = inputText.filter { !$0.isWhitespace }.count

        // Word count
        let words = inputText.split { $0.isWhitespace || $0.isPunctuation }.count

        // Line count
        let lines = inputText.isEmpty ? 0 : inputText.components(separatedBy: .newlines).count

        // Byte count
        let bytes = inputText.utf8.count

        stats = TextStatistics(
            characterCount: chars,
            characterCountWithoutSpaces: charsNoSpaces,
            wordCount: words,
            lineCount: lines,
            byteCount: bytes
        )
    }

    func encodeBase64() {
        guard let data = inputText.data(using: .utf8) else {
            showError("Failed to encode text to UTF-8.")
            return
        }
        outputText = data.base64EncodedString(options: .lineLength64Characters)
    }

    func decodeBase64() {
        let cleaned = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else {
            showError("Invalid Base64 string.")
            return
        }
        guard let decoded = String(data: data, encoding: .utf8) else {
            showError("Decoded data is not valid UTF-8 string.")
            return
        }
        outputText = decoded
    }

    func formatJSON() {
        guard let data = inputText.data(using: .utf8) else {
            showError("Invalid text encoding.")
            return
        }

        do {
            let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
            let prettyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys])
            if let prettyString = String(data: prettyData, encoding: .utf8) {
                outputText = prettyString
            }
        } catch {
            showError("JSON Parsing Error: \(error.localizedDescription)")
        }
    }

    func minifyJSON() {
        guard let data = inputText.data(using: .utf8) else {
            showError("Invalid text encoding.")
            return
        }

        do {
            let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
            let compactData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.sortedKeys])
            if let compactString = String(data: compactData, encoding: .utf8) {
                outputText = compactString
            }
        } catch {
            showError("JSON Parsing Error: \(error.localizedDescription)")
        }
    }

    func urlEncode() {
        if let encoded = inputText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            outputText = encoded
        } else {
            showError("Failed to URL encode.")
        }
    }

    func urlDecode() {
        if let decoded = inputText.removingPercentEncoding {
            outputText = decoded
        } else {
            showError("Failed to URL decode.")
        }
    }

    func validateJSON() -> (isValid: Bool, message: String) {
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (false, "Text is empty")
        }

        guard let data = inputText.data(using: .utf8) else {
            return (false, "Cannot convert text to UTF-8")
        }

        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [])
            return (true, "Valid JSON structure")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func copyOutputToClipboard() {
        PasteboardHelper.copy(text: outputText)
    }

    func pasteFromClipboard() {
        if let string = NSPasteboard.general.string(forType: .string) {
            inputText = string
        }
    }

    func clear() {
        inputText = ""
        outputText = ""
    }

    private func showError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}
