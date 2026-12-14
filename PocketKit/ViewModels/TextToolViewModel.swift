//
//  TextToolViewModel.swift
//  PocketKit
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

@Observable @MainActor
final class TextToolViewModel {
    typealias SearchMode = LargeFileManager.SearchMode
    typealias SearchMatch = LargeFileManager.SearchMatch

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
            // Stale Output Guard: mark output as stale when input changes after a prior transform
            if !outputText.isEmpty && hasPerformedTransform {
                isOutputStale = true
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
            // Clear stale flag when new output is generated
            if !outputText.isEmpty {
                isOutputStale = false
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

    // MARK: - Large-File Mode (>=25 MB or >500,000 lines) — Step 3/4
    // Standard Mode (<25 MB) never touches any of this state and behaves
    // exactly as before. In Large mode the full buffer is retained here
    // for Validate/Format/Minify/Search/Copy/Export, while the editor
    // only ever receives a dual-capped window (<=10,000 lines AND
    // <=250 KB).

    var largeFileBuffer: LargeFileManager.DocumentBuffer? = nil
    var isLargeFileMode: Bool = false
    var largeLineOffsets: [UInt32] = []
    var totalLineCount: Int = 0
    var importedFileName: String? = nil

    /// INPUT window currently shown in the editor (Large mode only).
    var windowText: String = ""
    var windowRange: Range<Int> = 0..<0        // UTF-8 byte range
    var windowStartLine: Int = 1                 // 1-based
    var windowEndLine: Int = 0                   // 1-based, inclusive
    /// Monotonic token: editor scrolls/selects only when it changes.
    var pendingSelectionToken: Int = 0
    var pendingSelectionUTF16: NSRange? = nil    // in windowText's UTF-16 space

    var isImporting: Bool = false
    var isExporting: Bool = false

    // MARK: - Search & Navigation (Step 4)
    var showFindBar: Bool = false
    var searchQuery: String = ""
    var searchMode: SearchMode = .all
    var searchMatches: [SearchMatch] = []
    var currentMatchIndex: Int = -1
    var jumpToLineInput: String = ""
    private var searchTask: Task<Void, Never>?

    var matchCountLabel: String {
        if searchMatches.isEmpty { return "0 matches" }
        return "\(currentMatchIndex + 1) of \(searchMatches.count) matches"
    }

    var effectiveInputByteCount: Int {
        largeFileBuffer?.byteCount ?? inputText.utf8.count
    }

    var windowLabel: String {
        "Lines \(windowStartLine)–\(windowEndLine) • \(windowRange.count) bytes"
    }

    var canGoPrevWindow: Bool { isLargeFileMode && windowStartLine > 1 }
    var canGoNextWindow: Bool { isLargeFileMode && windowEndLine < totalLineCount }

    var stats: TextStatistics = .empty
    var alertMessage: String?
    var showAlert: Bool = false
    var showClearConfirmation: Bool = false

    // Stale Output Guard
    var isOutputStale: Bool = false
    var hasPerformedTransform: Bool = false

    var validationStatus: (isValid: Bool, message: String, line: Int?, column: Int?) = (true, "", nil, nil)
    var isProcessing: Bool = false
    var processingLabel: String? = nil
    var lastElapsedMs: Int? = nil
    var lastOutputByteCount: Int? = nil

    private var validationTask: Task<Void, Never>?
    private var jsonGeneration: Int = 0

    private let service = DeveloperToolService.shared
    private let largeFiles = LargeFileManager.shared
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?

    init() {
        calculateStats()
        installMemoryPressureSource()
    }

    // MARK: - Memory pressure guard (Step 4)

    private func installMemoryPressureSource() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.releaseCachesUnderMemoryPressure()
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    /// Drops every non-essential cache. Never drops the retained document
    /// buffer, `inputText`, or `outputText` (Copy/Export source of truth).
    private func releaseCachesUnderMemoryPressure() {
        searchTask?.cancel()
        searchTask = nil
        searchMatches = []
        currentMatchIndex = -1
        // Line offsets are cheap to rebuild but expensive to keep for
        // 100 MB+; drop and rebuild lazily on next navigation/search.
        if isLargeFileMode { largeLineOffsets = [] }
    }

    // MARK: - Sample / stats (unchanged Standard Mode)

    func loadSample(for tool: DeveloperTool) {
        exitLargeFileMode()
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
        searchTask?.cancel()
        jsonGeneration += 1
        isProcessing = false
        processingLabel = nil
    }

    // MARK: - Output pipeline (off-main-thread, <25 MB unchanged)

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

    /// Large-mode variant: produces output from the retained `Data`
    /// buffer via the byte entry points — no duplicate `String` of the
    /// full input is materialized. Result lands in `outputText` (full,
    /// untruncated; the 50 KB preview guard still applies to display).
    private func runDetachedLarge(label: String, produce: @escaping (Data) throws -> String) {
        guard let buffer = largeFileBuffer else { return }
        jsonGeneration += 1
        let generation = jsonGeneration
        validationTask?.cancel()

        isProcessing = true
        processingLabel = label
        lastElapsedMs = nil

        let bytes = buffer.bytes
        validationTask = Task.detached(priority: .userInitiated) { [weak self] in
            let start = CFAbsoluteTimeGetCurrent()
            do {
                let result = try produce(bytes)
                let elapsed = CFAbsoluteTimeGetCurrent() - start
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.outputText = result
                    self.lastElapsedMs = Int(elapsed * 1000)
                    self.lastOutputByteCount = result.utf8.count
                    self.validationStatus = (true, "\(label) in \(Int(elapsed * 1000)) ms", nil, nil)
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
        }
    }

    func formatJSON() {
        if isLargeFileMode {
            let service = self.service
            runDetachedLarge(label: "Formatted") { try service.formatJSON(bytes: $0) }
        } else {
            let input = inputText
            let service = self.service
            runDetached(label: "Formatted") { try service.formatJSON(input) }
        }
        hasPerformedTransform = true
    }

    func minifyJSON() {
        if isLargeFileMode {
            let service = self.service
            runDetachedLarge(label: "Minified") { try service.minifyJSON(bytes: $0) }
        } else {
            let input = inputText
            let service = self.service
            runDetached(label: "Minified") { try service.minifyJSON(input) }
        }
        hasPerformedTransform = true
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

        // Large-File Mode: validate the retained byte buffer directly.
        if isLargeFileMode, let buffer = largeFileBuffer {
            let bytes = buffer.bytes
            let service = self.service
            isProcessing = true
            processingLabel = "Validating"
            validationTask = Task.detached(priority: .userInitiated) { [weak self] in
                if debounced { try? await Task.sleep(nanoseconds: 150_000_000) }
                if Task.isCancelled { return }
                let start = CFAbsoluteTimeGetCurrent()
                let result = service.validateJSONDetailed(bytes: bytes)
                let elapsed = CFAbsoluteTimeGetCurrent() - start
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.jsonGeneration == generation else { return }
                    self.isProcessing = false
                    self.processingLabel = nil
                    if result.isValid && result.message == "Valid JSON" {
                        self.lastElapsedMs = Int(elapsed * 1000)
                    }
                    if result.isValid {
                        self.validationStatus = (true, result.message, nil, nil)
                        self.alertMessage = nil
                    } else {
                        self.validationStatus = (false, result.message, result.line, result.column)
                        self.outputText = ""
                    }
                }
            }
            return
        }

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

    // MARK: - Base64 / URL (synchronous & cheap; Standard Mode inputs)

    func encodeBase64() {
        if isLargeFileMode {
            showError("Base64 Encode is not available in Large File Mode. Exit Large File Mode first.")
            return
        }
        if let result = service.encodeBase64(inputText) {
            outputText = result
        } else {
            outputText = ""
            showError("Invalid input for Base64 encoding.")
        }
    }

    func decodeBase64() {
        if isLargeFileMode {
            showError("Base64 Decode is not available in Large File Mode. Exit Large File Mode first.")
            return
        }
        if let result = service.decodeBase64(inputText) {
            outputText = result
        } else {
            outputText = ""
            showError("Invalid Base64 string.")
        }
    }

    var urlMode: URLCodingMode = .full {
        didSet {
            // Mirror to AppStorage so the sidebar checkmark stays in sync
            // without a shared @Observable reference to the view model.
            UserDefaults.standard.set(urlMode == .full ? "full" : "component", forKey: "pocketkit.urlCodingModeRaw")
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
        if isLargeFileMode {
            showError("URL Encode is not available in Large File Mode. Exit Large File Mode first.")
            return
        }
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
        if isLargeFileMode {
            showError("URL Decode is not available in Large File Mode. Exit Large File Mode first.")
            return
        }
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
        // Always the complete, untruncated processed output.
        PasteboardHelper.copy(text: outputText)
    }

    func pasteFromClipboard() {
        exitLargeFileMode()
        if let string = NSPasteboard.general.string(forType: .string) {
            inputText = string
        }
    }

    func requestClear() {
        if inputText.isEmpty && outputText.isEmpty && largeFileBuffer == nil {
            return
        }
        showClearConfirmation = true
    }

    func clear() {
        validationTask?.cancel()
        searchTask?.cancel()
        jsonGeneration += 1
        exitLargeFileMode()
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

    // MARK: - Step 3: Direct file import (NSOpenPanel / drag-and-drop)

    /// Loads `url` off-main-thread via `.mappedIfSafe`. Files >= 25 MB
    /// (or >500,000 lines once indexed) enter Large-File Mode: the full
    /// buffer is retained, the editor shows window 1. Smaller files take
    /// the existing Standard Mode `String` path byte-for-byte.
    func importFile(from url: URL) {
        guard !isImporting else { return }
        isImporting = true
        processingLabel = "Opening…"
        let manager = largeFiles
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let buffer = try manager.loadFile(at: url)
                // Quick line-count probe on the mapped bytes (no String copy).
                // Full [UInt32] index is built below only if needed.
                let newlineCount = buffer.bytes.reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) }
                let isLarge = buffer.byteCount >= LargeFileManager.threshold
                    || newlineCount + 1 > 500_000
                if isLarge {
                    let offsets = try await manager.generateLineOffsets(bytes: buffer.bytes)
                    let firstWindow = manager.windowSlice(bytes: buffer.bytes, lineOffsets: offsets, startingAtLine: 0)
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.largeFileBuffer = buffer
                        self.isLargeFileMode = true
                        self.largeLineOffsets = offsets
                        self.totalLineCount = offsets.count
                        self.importedFileName = url.lastPathComponent
                        self.inputText = ""
                        self.outputText = ""
                        self.searchMatches = []
                        self.currentMatchIndex = -1
                        self.windowText = firstWindow.text
                        self.windowRange = firstWindow.range
                        self.windowStartLine = firstWindow.startLine
                        self.windowEndLine = firstWindow.endLine
                        self.stats = TextStatistics(
                            characterCount: buffer.byteCount,
                            characterCountWithoutSpaces: 0,
                            wordCount: 0,
                            lineCount: offsets.count,
                            byteCount: buffer.byteCount)
                        self.isImporting = false
                        self.processingLabel = nil
                        self.validationStatus = (true, "Validating", nil, nil)
                        self.scheduleValidation(debounced: false)
                    }
                } else {
                    // Standard Mode: decode once (<=25 MB, same as paste path).
                    let text = String(decoding: buffer.bytes, as: UTF8.self)
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.exitLargeFileMode()
                        self.inputText = text
                        self.importedFileName = url.lastPathComponent
                        self.isImporting = false
                        self.processingLabel = nil
                        self.scheduleValidation(debounced: false)
                    }
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isImporting = false
                    self.processingLabel = nil
                    self.showError("Could not open \(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
    }

    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.title = "Open JSON File"
        panel.prompt = "Open"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.json, .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            importFile(from: url)
        }
    }

    private func exitLargeFileMode() {
        largeFileBuffer = nil
        isLargeFileMode = false
        largeLineOffsets = []
        totalLineCount = 0
        importedFileName = nil
        windowText = ""
        windowRange = 0..<0
        windowStartLine = 1
        windowEndLine = 0
        searchMatches = []
        currentMatchIndex = -1
        searchTask?.cancel()
        searchTask = nil
    }


    /// Drag-and-drop: first file URL provider wins; loaded off-main-thread.
    func handleDrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let u = item as? URL {
                    url = u
                } else if let str = item as? String,
                          let u = URL(string: str) {
                    url = u
                } else {
                    url = nil
                }
                guard let url else { return }
                Task { @MainActor [weak self] in self?.importFile(from: url) }
            }
            return true
        }
        return false
    }

    // MARK: - Step 3: Window navigation (Large-File Mode)

    private func ensureLineOffsets() async throws -> [UInt32] {
        if !largeLineOffsets.isEmpty { return largeLineOffsets }
        guard let buffer = largeFileBuffer else { return [] }
        let offsets = try await largeFiles.generateLineOffsets(bytes: buffer.bytes)
        largeLineOffsets = offsets
        totalLineCount = offsets.count
        return offsets
    }

    private func showWindow(startingAtLine0 lineIndex0: Int,
                            pendingUTF16: NSRange? = nil) {
        guard let buffer = largeFileBuffer else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let offsets = try await self.ensureLineOffsets()
                let slice = self.largeFiles.windowSlice(
                    bytes: buffer.bytes, lineOffsets: offsets, startingAtLine: lineIndex0)
                self.windowText = slice.text
                self.windowRange = slice.range
                self.windowStartLine = slice.startLine
                self.windowEndLine = slice.endLine
                if let pendingUTF16 {
                    self.pendingSelectionUTF16 = pendingUTF16
                    self.pendingSelectionToken += 1
                }
            } catch is CancellationError { return }
            catch { self.showError(error.localizedDescription) }
        }
    }

    func goToFirstWindow() { showWindow(startingAtLine0: 0) }
    func goToLastWindow() { showWindow(startingAtLine0: max(0, totalLineCount - 1)) }
    func goToPreviousWindow() { showWindow(startingAtLine0: max(0, windowStartLine - 1 - LargeFileManager.maxWindowLines)) }
    func goToNextWindow() { showWindow(startingAtLine0: windowEndLine) } // 0-based == endLine (1-based inclusive)

    // MARK: - Step 4: Search (off-main-thread, cooperative cancellation)

    func performSearch() {
        searchTask?.cancel()
        searchMatches = []
        currentMatchIndex = -1
        let query = searchQuery
        guard !query.isEmpty else { return }
        let queryBytes = Array(query.utf8)
        let mode = searchMode
        let manager = largeFiles

        // Bytes to search: Large mode uses the retained buffer; Standard
        // mode derives a byte copy once on the detached task (<=25 MB,
        // same cost class as Format/Minify snapshots today).
        let largeBuffer = largeFileBuffer
        let standardText = isLargeFileMode ? nil : inputText

        searchTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let (bytes, offsets): (Data, [UInt32])
                if let largeBuffer {
                    bytes = largeBuffer.bytes
                    offsets = try await manager.generateLineOffsets(bytes: bytes)
                } else if let standardText {
                    bytes = Data(standardText.utf8)
                    offsets = try await manager.generateLineOffsets(bytes: bytes)
                } else {
                    return
                }
                let found = try await manager.search(
                    bytes: bytes, queryBytes: queryBytes, mode: mode, lineOffsets: offsets)
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.searchMatches = found
                    if found.isEmpty {
                        self.currentMatchIndex = -1
                    } else {
                        self.navigate(toMatchIndex: 0)
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                await MainActor.run { [weak self] in
                    self?.showError(error.localizedDescription)
                }
            }
        }
    }

    func goToNextMatch() {
        guard !searchMatches.isEmpty else { return }
        let next = currentMatchIndex + 1 >= searchMatches.count ? 0 : currentMatchIndex + 1
        navigate(toMatchIndex: next)
    }

    func goToPreviousMatch() {
        guard !searchMatches.isEmpty else { return }
        let prev = currentMatchIndex - 1 < 0 ? searchMatches.count - 1 : currentMatchIndex - 1
        navigate(toMatchIndex: prev)
    }

    private func navigate(toMatchIndex index: Int) {
        guard searchMatches.indices.contains(index) else { return }
        currentMatchIndex = index
        let match = searchMatches[index]
        reveal(byteOffset: match.byteOffset, byteLength: match.length)
    }

    // MARK: - Step 4: Reveal (window shift + selection) & Jump-to-Line/Error

    /// Scrolls/selects the editor at a document byte offset.
    /// Large mode: shifts the window first when the offset is outside it,
    /// then selects the UTF-16 range inside `windowText`.
    /// Standard mode: selects directly in `inputText`'s UTF-16 space
    /// (byte offset == UTF-16 offset only for ASCII; converted properly).
    private func reveal(byteOffset: Int, byteLength: Int) {
        if isLargeFileMode, let buffer = largeFileBuffer {
            let needsShift = byteOffset < windowRange.lowerBound
                || byteOffset >= windowRange.upperBound
                || (byteOffset >= windowRange.lowerBound && byteOffset + byteLength > windowRange.upperBound)
            let localByte = byteOffset - windowRange.lowerBound
            let utf16Range = utf16Range(forLocalByteRange: localByte ..< localByte + byteLength,
                                        in: windowText)
            if needsShift {
                // Anchor the window at the match's line.
                let line0 = max(0, matchLine0(forByteOffset: byteOffset))
                // Recompute the UTF-16 range inside the NEW window after slicing.
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        let offsets = try await self.ensureLineOffsets()
                        let slice = self.largeFiles.windowSlice(
                            bytes: buffer.bytes, lineOffsets: offsets, startingAtLine: line0)
                        self.windowText = slice.text
                        self.windowRange = slice.range
                        self.windowStartLine = slice.startLine
                        self.windowEndLine = slice.endLine
                        let lb = byteOffset - slice.range.lowerBound
                        self.pendingSelectionUTF16 = self.utf16Range(
                            forLocalByteRange: lb ..< lb + byteLength, in: slice.text)
                        self.pendingSelectionToken += 1
                    } catch is CancellationError { return }
                    catch { self.showError(error.localizedDescription) }
                }
            } else if let utf16Range {
                pendingSelectionUTF16 = utf16Range
                pendingSelectionToken += 1
            }
        } else {
            // Standard Mode: convert UTF-8 byte range -> UTF-16 range.
            let ns = inputText as NSString
            let utf8 = inputText.utf8
            let startIdx = utf8.index(utf8.startIndex, offsetBy: min(byteOffset, utf8.count))
            let endIdx = utf8.index(startIdx, offsetBy: min(byteLength, utf8.distance(from: startIdx, to: utf8.endIndex)))
            let loc = inputText.distance(from: inputText.startIndex, to: startIdx) // Character units — convert below
            _ = loc
            // Correct conversion via NSString bounding ranges on a slice:
            let byteSlice = Data(utf8[startIdx ..< endIdx])
            let piece = String(decoding: byteSlice, as: UTF8.self)
            _ = piece
            // Use NSString length arithmetic on prefix/suffix byte counts:
            let prefixStr = String(decoding: utf8[..<startIdx], as: UTF8.self)
            let start16 = (prefixStr as NSString).length
            let len16 = (piece as NSString).length
            _ = ns
            pendingSelectionUTF16 = NSRange(location: start16, length: len16)
            pendingSelectionToken += 1
        }
    }

    private func matchLine0(forByteOffset offset: Int) -> Int {
        // largeLineOffsets may be empty after memory-pressure drop; rebuild lazily in caller path.
        guard !largeLineOffsets.isEmpty else { return 0 }
        return largeFiles.line(forByteOffset: offset, in: largeLineOffsets) - 1
    }

    /// Converts a UTF-8 byte subrange of `text` to a UTF-16 `NSRange`.
    private func utf16Range(forLocalByteRange byteRange: Range<Int>, in text: String) -> NSRange? {
        let utf8 = text.utf8
        guard byteRange.lowerBound >= 0, byteRange.upperBound <= utf8.count else { return nil }
        let startIdx = utf8.index(utf8.startIndex, offsetBy: byteRange.lowerBound)
        let endIdx = utf8.index(utf8.startIndex, offsetBy: byteRange.upperBound)
        let start16 = text.utf16.distance(from: text.utf16.startIndex,
                                          to: startIdx.samePosition(in: text.utf16) ?? text.utf16.startIndex)
        let end16 = text.utf16.distance(from: text.utf16.startIndex,
                                        to: endIdx.samePosition(in: text.utf16) ?? text.utf16.endIndex)
        return NSRange(location: start16, length: max(0, end16 - start16))
    }

    /// Jump to a 1-based line. Large mode shifts the window and selects the
    /// line; Standard mode selects the line in `inputText`.
    func jumpToLine(_ line: Int) {
        let target = max(1, line)
        if isLargeFileMode {
            let clamped = min(target, max(1, totalLineCount))
            reveal(line: clamped)
        } else {
            let ns = inputText as NSString
            let total = ns.length
            guard total > 0 else { return }
            var loc = 0
            var current = 1
            while current < target, loc < total {
                let r = ns.lineRange(for: NSRange(location: loc, length: 0))
                loc = NSMaxRange(r)
                current += 1
            }
            let lineRange = ns.lineRange(for: NSRange(location: min(loc, max(0, total - 1)), length: 0))
            // Trim trailing newline from selection for a clean highlight.
            var len = lineRange.length
            if lineRange.location + len <= total,
               ns.character(at: lineRange.location + len - 1) == 0x0A { len -= 1 }
            pendingSelectionUTF16 = NSRange(location: lineRange.location, length: max(0, len))
            pendingSelectionToken += 1
        }
    }

    private func reveal(line: Int) {
        guard let buffer = largeFileBuffer else { return }
        let line0 = max(0, line - 1)
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let offsets = try await self.ensureLineOffsets()
                let slice = self.largeFiles.windowSlice(
                    bytes: buffer.bytes, lineOffsets: offsets, startingAtLine: line0)
                self.windowText = slice.text
                self.windowRange = slice.range
                self.windowStartLine = slice.startLine
                self.windowEndLine = slice.endLine
                // Select the target line inside the new window.
                let localLine0 = line0 - (slice.startLine - 1)
                if localLine0 >= 0 {
                    let startByte = slice.range.lowerBound // window starts at slice.startLine
                    _ = startByte
                    // Local byte offset of the line within windowText:
                    let lines = slice.text.components(separatedBy: "\n")
                    var bytePos = 0
                    for idx in 0 ..< min(localLine0, lines.count) {
                        bytePos += lines[idx].utf8.count + 1 // + newline
                    }
                    let lineLen = (!lines.isEmpty && localLine0 < lines.count) ? lines[localLine0].utf8.count : 0
                    self.pendingSelectionUTF16 = self.utf16Range(
                        forLocalByteRange: bytePos ..< bytePos + lineLen, in: slice.text)
                    self.pendingSelectionToken += 1
                }
            } catch is CancellationError { return }
            catch { self.showError(error.localizedDescription) }
        }
    }

    func jumpToLineFromInput() {
        guard let value = Int(jumpToLineInput.trimmingCharacters(in: .whitespacesAndNewlines)),
              value >= 1 else { return }
        jumpToLine(value)
    }

    /// One-click jump to the current validation error location.
    func jumpToValidationError() {
        guard let line = validationStatus.line else { return }
        if isLargeFileMode {
            reveal(line: line)
        } else {
            jumpToLine(line)
            // Refine selection to the error column when available.
            if let column = validationStatus.column, column >= 1 {
                let ns = inputText as NSString
                if let sel = pendingSelectionUTF16 {
                    let loc = min(ns.length, sel.location + column - 1)
                    pendingSelectionUTF16 = NSRange(location: loc, length: min(1, max(0, ns.length - loc)))
                    pendingSelectionToken += 1
                }
            }
        }
    }

    // MARK: - Step 3: Streaming export (NSSavePanel -> 64 KB chunks)

    /// Exports the complete, untruncated `outputText` to `url` off
    /// `@MainActor`, streaming UTF-8 in 64 KB chunks. Falls back to
    /// formatting/minifying the INPUT when no output exists yet, so
    /// Export always reflects a full lossless transform.
    func exportToFile(at url: URL) {
        guard !isExporting else { return }
        isExporting = true
        processingLabel = "Exporting…"
        let manager = largeFiles
        let service = self.service

        // Snapshot what to write on the main actor, write off it.
        let existingOutput = outputText
        let largeBuffer = largeFileBuffer
        let inputSnapshot = inputText
        let inLargeMode = isLargeFileMode

        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let textToWrite: String
                if !existingOutput.isEmpty {
                    textToWrite = existingOutput
                } else if inLargeMode, let largeBuffer {
                    // No output yet: stream a Format transform of the buffer.
                    textToWrite = try service.formatJSON(bytes: largeBuffer.bytes)
                } else {
                    textToWrite = try service.formatJSON(inputSnapshot)
                }
                try manager.streamToDisk(string: textToWrite, to: url)
                let elapsedLabel = "\(textToWrite.utf8.count) bytes written"
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isExporting = false
                    self.processingLabel = nil
                    self.validationStatus = (true, "Exported \(elapsedLabel)", nil, nil)
                }
            } catch is CancellationError {
                await MainActor.run { [weak self] in
                    self?.isExporting = false
                    self?.processingLabel = nil
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isExporting = false
                    self.processingLabel = nil
                    self.showError("Export failed: \(error.localizedDescription)")
                }
            }
        }
    }

    func exportPanel() {
        if isOutputStale {
            let alert = NSAlert()
            alert.messageText = "Stale Output"
            alert.informativeText = "The input has been modified since the last transformation. Exporting will save the current output, which may not match the input. Continue?"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Export")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertSecondButtonReturn { return }
        }

        let panel = NSSavePanel()
        panel.title = "Save JSON"
        panel.prompt = "Save"
        panel.nameFieldStringValue = importedFileName ?? "output.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            exportToFile(at: url)
        }
    }
}
