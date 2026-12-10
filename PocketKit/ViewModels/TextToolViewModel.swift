//
//  TextToolViewModel.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import SwiftUI
import AppKit

@Observable @MainActor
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

    // JSON Validation
    var validationStatus: (isValid: Bool, message: String, line: Int?, column: Int?) = (true, "", nil, nil)

    // Debounce timer for JSON validation
    private var validationTask: Task<Void, Never>?

    private let service = DeveloperToolService.shared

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
        // Auto-run the operation for the loaded sample
        executeAction(for: tool)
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

    func executeAction(for tool: DeveloperTool) {
        switch tool {
        case .json:
            formatJSON()
        case .base64:
            encodeBase64()
        case .url:
            urlEncode()
        }
    }

    func formatJSON() {
        outputText = ""
        validationTask?.cancel()

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try service.formatJSON(self.inputText)
                await MainActor.run {
                    self.outputText = result
                    self.validationStatus = (true, "Valid JSON", nil, nil)
                }
            } catch let error as NSError {
                await MainActor.run {
                    self.outputText = ""
                    if let location = self.service.getErrorLocation(in: self.inputText, error: error) {
                        self.validationStatus = (false, error.localizedDescription, location.line, location.column)
                    } else {
                        self.validationStatus = (false, error.localizedDescription, nil, nil)
                    }
                }
            }
        }
    }

    func minifyJSON() {
        outputText = ""
        validationTask?.cancel()

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try service.minifyJSON(self.inputText)
                await MainActor.run {
                    self.outputText = result
                    self.validationStatus = (true, "Valid JSON", nil, nil)
                }
            } catch let error as NSError {
                await MainActor.run {
                    self.outputText = ""
                    if let location = self.service.getErrorLocation(in: self.inputText, error: error) {
                        self.validationStatus = (false, error.localizedDescription, location.line, location.column)
                    } else {
                        self.validationStatus = (false, error.localizedDescription, nil, nil)
                    }
                }
            }
        }
    }

    func validateJSON() {
        validationTask?.cancel()
        validationTask = Task { [weak self] in
            guard let self else { return }
            let (isValid, message) = self.service.validateJSON(self.inputText)

            var line: Int? = nil
            var column: Int? = nil
            if !isValid, let data = self.inputText.data(using: .utf8) {
                do {
                    _ = try JSONSerialization.jsonObject(with: data, options: [])
                } catch let error as NSError {
                    if let location = self.service.getErrorLocation(in: self.inputText, error: error) {
                        line = location.line
                        column = location.column
                    }
                }
            }

            await MainActor.run {
                self.validationStatus = (isValid, message, line, column)
            }
        }
    }

    func debouncedValidate() {
        validationTask?.cancel()
        validationTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 500_000_000) // 500ms debounce
            guard !Task.isCancelled else { return }

            let (isValid, message) = self.service.validateJSON(self.inputText)

            var line: Int? = nil
            var column: Int? = nil
            if !isValid, let data = self.inputText.data(using: .utf8) {
                do {
                    _ = try JSONSerialization.jsonObject(with: data, options: [])
                } catch let error as NSError {
                    if let location = self.service.getErrorLocation(in: self.inputText, error: error) {
                        line = location.line
                        column = location.column
                    }
                }
            }

            await MainActor.run {
                self.validationStatus = (isValid, message, line, column)
            }
        }
    }

    func encodeBase64() {
        outputText = service.encodeBase64(inputText) ?? ""
    }

    func decodeBase64() {
        if let result = service.decodeBase64(inputText) {
            outputText = result
        } else {
            showError("Invalid Base64 string.")
        }
    }

    /// URL percent-coding mode (see URLCodingMode). Changing it re-applies the
    /// last URL action so the output updates immediately, once the user has run one.
    var urlMode: URLCodingMode = .full {
        didSet {
            guard hasPerformedURLAction else { return }
            if lastURLActionWasDecode { urlDecode() } else { urlEncode() }
        }
    }
    private var hasPerformedURLAction = false
    private var lastURLActionWasDecode = false

    func urlEncode() {
        hasPerformedURLAction = true
        lastURLActionWasDecode = false
        outputText = service.urlEncode(inputText, mode: urlMode) ?? ""
    }

    func urlDecode() {
        hasPerformedURLAction = true
        lastURLActionWasDecode = true
        outputText = service.urlDecode(inputText) ?? ""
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
