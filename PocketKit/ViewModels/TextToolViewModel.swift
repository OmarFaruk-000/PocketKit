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
            // Live JSON re-validation is driven from the View
            // (`.onChange(of: inputText)` while in .json mode) so the
            // ViewModel stays tool-agnostic. See debouncedValidate().
        }
    }

    /// Plain output string. Syntax highlighting is applied by the
    /// editor views over the visible viewport only (see
    /// `DeveloperToolService.highlightAttributes(for:range:isDark:)`,
    /// `LineNumberedJSONEditor` and `ReadOnlyCodeOutputView`), so no
    /// multi-megabyte `NSAttributedString` is ever built here and
    /// payloads of any size (1 KB – 10 MB+) stay responsive.
    var outputText: String = ""

    var stats: TextStatistics = .empty
    var alertMessage: String?
    var showAlert: Bool = false

    // JSON Validation
    var validationStatus: (isValid: Bool, message: String, line: Int?, column: Int?) = (true, "", nil, nil)

    private var validationTask: Task<Void, Never>?
    private var jsonGeneration: Int = 0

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
        executeAction(for: tool)
    }

    func calculateStats() {
        let chars = inputText.count
        let charsNoSpaces = inputText.filter { !$0.isWhitespace }.count
        let words = inputText.split { $0.isWhitespace || $0.isPunctuation }.count
        let lines = inputText.isEmpty ? 0 : inputText.components(separatedBy: .newlines).count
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

    // MARK: - Output pipeline (off-main-thread)

    /// Runs `produce()` (heavy work) detached, and only touches published
    /// state on the main actor. The generation counter drops stale results
    /// from superseded Format/Minify/Validate runs.
    private func runDetached(_ produce: @escaping () throws -> String) {
        jsonGeneration += 1
        let generation = jsonGeneration
        validationTask?.cancel()

        let inputSnapshot = inputText
        let service = self.service

        validationTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let result = try produce()
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.outputText = result
                    self.validationStatus = (true, "Valid JSON", nil, nil)
                }
            } catch let error as NSError {
                // Resolve the error location detached, against the exact
                // snapshot that failed to parse.
                let location = service.getErrorLocation(in: inputSnapshot, error: error)
                let message: String
                if let location {
                    message = "Invalid JSON at Line \(location.line), Column \(location.column): \(error.localizedDescription)"
                } else {
                    message = "Invalid JSON: \(error.localizedDescription)"
                }
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.outputText = ""
                    self.validationStatus = (false, message, location?.line, location?.column)
                }
            } catch {
                let message = "Invalid JSON: \(error.localizedDescription)"
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.outputText = ""
                    self.validationStatus = (false, message, nil, nil)
                }
            }
        }
    }

    func formatJSON() {
        let input = inputText
        let service = self.service
        runDetached { try service.formatJSON(input) }
    }

    func minifyJSON() {
        let input = inputText
        let service = self.service
        runDetached { try service.minifyJSON(input) }
    }

    // MARK: - Validation (live + manual)

    private func applyValidation(input: String, isValid: Bool, message: String, line: Int?, column: Int?) {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            validationStatus = (true, "Ready", nil, nil)
            outputText = ""
            alertMessage = nil
        } else if isValid {
            validationStatus = (true, "Valid JSON", nil, nil)
            alertMessage = nil
        } else {
            validationStatus = (false, message, line, column)
            outputText = ""
        }
    }

    /// Computes validity + exact line/column for `input` using only the
    /// (thread-safe) service. Safe to call from a detached task: it never
    /// touches MainActor-isolated state.
    nonisolated private static func computeValidation(
        service: DeveloperToolService,
        for input: String
    ) -> (isValid: Bool, message: String, line: Int?, column: Int?) {
        let (isValid, message) = service.validateJSON(input)
        var line: Int? = nil
        var column: Int? = nil
        var finalMessage = message
        if !isValid, let data = input.data(using: .utf8) {
            do {
                _ = try JSONSerialization.jsonObject(with: data, options: [])
            } catch let error as NSError {
                if let location = service.getErrorLocation(in: input, error: error) {
                    line = location.line
                    column = location.column
                    finalMessage = "Invalid JSON at Line \(location.line), Column \(location.column)"
                } else {
                    finalMessage = "Invalid JSON: \(error.localizedDescription)"
                }
            }
        }
        if isValid { finalMessage = "Valid JSON" }
        return (isValid, finalMessage, line, column)
    }

    private func scheduleValidation(debounced: Bool) {
        validationTask?.cancel()
        jsonGeneration += 1
        let generation = jsonGeneration

        let input = inputText
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            validationStatus = (true, "Ready", nil, nil)
            outputText = ""
            alertMessage = nil
            return
        }

        let service = self.service
        let isLarge = input.utf8.count > 50 * 1024
        validationTask = Task.detached(priority: .userInitiated) { [weak self] in
            // 150ms debounce for large inputs (>50 KB).
            if debounced && isLarge {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if Task.isCancelled { return }
            }
            let result = Self.computeValidation(service: service, for: input)
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                guard let self, self.jsonGeneration == generation else { return }
                self.applyValidation(input: input, isValid: result.isValid, message: result.message, line: result.line, column: result.column)
            }
        }
    }

    func validateJSON() {
        // Manual Validate: debounce large payloads exactly like the
        // live path so a huge parse never queues behind the main thread.
        scheduleValidation(debounced: true)
    }

    /// Live re-validation on every edit (called from the View's
    /// `.onChange(of: inputText)` while in .json mode).
    /// Immediate for normal inputs; 150ms-debounced for >50 KB inputs.
    /// All parsing happens detached with generation checking so a
    /// stale slow parse can never overwrite a newer result.
    func debouncedValidate() {
        scheduleValidation(debounced: true)
    }

    // MARK: - Base64 / URL (synchronous & cheap)

    func encodeBase64() {
        if let result = service.encodeBase64(inputText) {
            outputText = result
        } else {
            outputText = ""
            showError("Invalid input for Base64 encoding.")
        }
    }

    func decodeBase64() {
        if let result = service.decodeBase64(inputText) {
            outputText = result
        } else {
            outputText = ""
            showError("Invalid Base64 string.")
        }
    }

    /// URL percent-coding mode (see URLCodingMode). Changing it re-applies the
    /// last URL action so the output updates immediately, once the user has run one.
    var urlMode: URLCodingMode = .full {
        didSet {
            guard hasPerformedURLAction else {
                outputText = ""
                alertMessage = nil
                return
            }
            if inputText.isEmpty {
                outputText = ""
                alertMessage = nil
            } else {
                if lastURLActionWasDecode { urlDecode() } else { urlEncode() }
            }
        }
    }
    private var hasPerformedURLAction = false
    private var lastURLActionWasDecode = false

    func urlEncode() {
        hasPerformedURLAction = true
        lastURLActionWasDecode = false
        if let result = service.urlEncode(inputText, mode: urlMode) {
            outputText = result
        } else {
            outputText = ""
            showError("URL encoding failed.")
        }
    }

    func urlDecode() {
        hasPerformedURLAction = true
        lastURLActionWasDecode = true
        if let result = service.urlDecode(inputText) {
            outputText = result
        } else {
            outputText = ""
            showError("Invalid URL encoding.")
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
        validationTask?.cancel()
        jsonGeneration += 1
        inputText = ""
        outputText = ""
        validationStatus = (true, "Ready", nil, nil)
        alertMessage = nil
    }

    private func showError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}
