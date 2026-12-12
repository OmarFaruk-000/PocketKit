//
//  TextToolViewModel.swift
//  PocketKit
//

import SwiftUI
import AppKit

@Observable @MainActor
final class TextToolViewModel {
    var inputText: String = "{\n  \"name\": \"PocketKit\",\n  \"platform\": \"macOS\",\n  \"features\": [\"QR Code\", \"Unit Converter\", \"Developer Tools\"]\n}" {
        didSet {
            calculateStats()
            // Single-line preview guard for INPUT: a pasted multi-MB
            // single-line minified payload would freeze AppKit the same
            // way the output does. The full `inputText` is kept here for
            // Format/Validate/Minify; the editor only shows the bounded
            // preview (see `inputPreviewText`).
            if inputText.utf8.count > 50_000 {
                let probe = inputText.utf8.prefix(50_000)
                isInputPreview = !probe.contains(10)
            } else {
                isInputPreview = false
            }
        }
    }

    var outputText: String = "" {
        didSet {
            // Check for single-line minified freeze condition (>50k chars, no \n)
            if outputText.utf8.count > 50_000 && outputText.prefix(50_000).firstIndex(of: "\n") == nil {
                isLongLinePreview = true
            } else {
                isLongLinePreview = false
            }
        }
    }

    var isLongLinePreview: Bool = false

    /// Single-line preview guard (constructor requirement):
    /// - when `outputText` is a >50,000-byte single-line minified
    ///   payload (no `\n` in the first 50,000 bytes), the bounded
    ///   `outputPreviewText` (first 50,000 chars) is what is shown to
    ///   `ReadOnlyCodeOutputView`; the full `outputText` stays intact
    ///   for Copy/Export so all 3.77 MB + is always copied/saved.
    /// - the same check applies to `inputText` (pasted single-line
    ///   mega-payloads): the full input stays in the view model for
    ///   Format/Minify/Validate, but the editor only receives the
    ///   bounded preview (see `inputPreviewText` / `isInputPreview`).
    var isInputPreview: Bool = false

    /// Preview text for OUTPUT: full text when not previewing, else
    /// bounded 50,000-char prefix. Copy/Export must always use the
    /// complete `outputText`, never this preview.
    var inputPreviewText: String {
        if isInputPreview {
            return String(inputText.prefix(50_000))
        }
        return inputText
    }

    var outputPreviewText: String {
        if isLongLinePreview {
            return String(outputText.prefix(50_000))
        }
        return outputText
    }

    /// Human-readable size for the preview banner, e.g. "3.77 MB".
    var outputPreviewBanner: String? {
        guard isLongLinePreview else { return nil }
        let totalBytes = outputText.utf8.count
        let totalLabel: String
        if totalBytes >= 1_000_000 {
            totalLabel = String(format: "%.2f MB", Double(totalBytes) / 1_000_000.0)
        } else {
            totalLabel = "\(totalBytes) bytes"
        }
        return "Showing 50 KB preview of \(totalLabel) single-line minified JSON • Copy/Export uses full output"
    }

    var stats: TextStatistics = .empty
    var alertMessage: String?
    var showAlert: Bool = false

    var validationStatus: (isValid: Bool, message: String, line: Int?, column: Int?) = (true, "", nil, nil)

    var isProcessing: Bool = false
    var processingLabel: String? = nil
    var lastElapsedMs: Int? = nil
    var lastOutputByteCount: Int? = nil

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
        let t = inputText
        // Fast path for huge documents: avoid O(n) Character grapheme traversal multiple times.
        // utf8.count is O(n) but single byte pass; still needed only for stats display.
        let byteCount = t.utf8.count
        // For very large inputs, approximate character/word counts without multiple full scans.
        if byteCount > 2_000_000 {
            var lines = 1
            var words = 0
            var inWord = false
            var charsNoSpaces = 0
            for b in t.utf8 {
                if b == 10 { lines += 1 }
                let isWS = b == 32 || b == 10 || b == 13 || b == 9
                if !isWS { charsNoSpaces += 1 }
                // word split heuristic on bytes (whitespace + punctuation)
                let isPunct = (b >= 33 && b <= 47) || (b >= 58 && b <= 64) || (b >= 91 && b <= 96) || (b >= 123 && b <= 126)
                let isSep = isWS || isPunct
                if isSep {
                    inWord = false
                } else if !inWord {
                    inWord = true
                    words += 1
                }
            }
            if t.isEmpty { lines = 0 }
            stats = TextStatistics(characterCount: byteCount, characterCountWithoutSpaces: charsNoSpaces, wordCount: words, lineCount: t.isEmpty ? 0 : lines, byteCount: byteCount)
            return
        }
        let chars = t.count
        let charsNoSpaces = t.filter { !$0.isWhitespace }.count
        let words = t.split { $0.isWhitespace || $0.isPunctuation }.count
        let lines = t.isEmpty ? 0 : t.utf8.reduce(0) { $0 + ($1 == 10 ? 1 : 0) } + 1
        stats = TextStatistics(
            characterCount: chars,
            characterCountWithoutSpaces: charsNoSpaces,
            wordCount: words,
            lineCount: lines,
            byteCount: byteCount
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

    func cancelProcessing() {
        validationTask?.cancel()
        jsonGeneration += 1
        isProcessing = false
        processingLabel = nil
    }

    // MARK: - Output pipeline (off-main-thread)

    private func runDetached(label: String, _ produce: @escaping () throws -> String) {
        jsonGeneration += 1
        let generation = jsonGeneration
        validationTask?.cancel()

        let inputSnapshot = inputText

        let service = self.service
        let labelCopy = label

        isProcessing = true
        processingLabel = labelCopy
        lastElapsedMs = nil

        validationTask = Task.detached(priority: .userInitiated) { [weak self] in
            let start = CFAbsoluteTimeGetCurrent()
            do {
                let result = try produce()
                let elapsed = CFAbsoluteTimeGetCurrent() - start
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.outputText = result
                    self.lastElapsedMs = Int(elapsed * 1000)
                    self.lastOutputByteCount = result.utf8.count
                    self.validationStatus = (true, "\(labelCopy) in \(Int(elapsed * 1000)) ms", nil, nil)
                    self.isProcessing = false
                    self.processingLabel = nil
                }
            } catch let error as JSONSyntaxError {
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.outputText = ""
                    self.validationStatus = (false, error.description, error.line, error.column)
                    self.isProcessing = false
                    self.processingLabel = nil
                }
            } catch is CancellationError {
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.isProcessing = false
                    self.processingLabel = nil
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.outputText = ""
                    self.validationStatus = (false, "Invalid JSON: \(error.localizedDescription)", nil, nil)
                    self.isProcessing = false
                    self.processingLabel = nil
                }
            }
            _ = service
            _ = inputSnapshot
        }
    }

    func formatJSON() {
        let input = inputText
        let service = self.service
        runDetached(label: "Formatted") { try service.formatJSON(input) }
    }

    func minifyJSON() {
        let input = inputText
        let service = self.service
        runDetached(label: "Minified") { try service.minifyJSON(input) }
    }

    private func applyValidation(input: String, isValid: Bool, message: String, line: Int?, column: Int?) {
        if input.isEmpty || input.allSatisfy({ $0.isWhitespace }) {
            validationStatus = (true, "Ready", nil, nil)
            outputText = ""
            alertMessage = nil
        } else if isValid {
            validationStatus = (true, message, nil, nil)
            alertMessage = nil
        } else {
            validationStatus = (false, message, line, column)
            outputText = ""
        }
    }

    private func scheduleValidation(debounced: Bool) {
        validationTask?.cancel()
        jsonGeneration += 1
        let generation = jsonGeneration
        isProcessing = false
        processingLabel = nil

        let input = inputText
        if input.allSatisfy({ $0.isWhitespace }) {
            validationStatus = (true, "Ready", nil, nil)
            outputText = ""
            alertMessage = nil
            return
        }

        let service = self.service
        let isLarge = input.utf8.count > 500_000
        isProcessing = true
        processingLabel = "Validating"
        validationTask = Task.detached(priority: .userInitiated) { [weak self] in
            if debounced && isLarge {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if Task.isCancelled { return }
            }
            let start = CFAbsoluteTimeGetCurrent()
            let result = service.validateJSONDetailed(input)
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                guard let self, self.jsonGeneration == generation else { return }
                self.isProcessing = false
                self.processingLabel = nil
                if result.isValid && result.message == "Valid JSON" {
                    self.lastElapsedMs = Int(elapsed * 1000)
                }
                self.applyValidation(input: input, isValid: result.isValid, message: result.message, line: result.line, column: result.column)
            }
        }
    }

    func validateJSON() {
        scheduleValidation(debounced: true)
    }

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
        isProcessing = false
        processingLabel = nil
        lastElapsedMs = nil
        lastOutputByteCount = nil
    }

    private func showError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}
