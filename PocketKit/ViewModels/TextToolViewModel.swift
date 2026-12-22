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
            if outputText.isEmpty {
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

    /// Explicit user override: load the full single-line payload into the
    /// editor for direct editing. Preview-only mode clears this.
    var isEditingFullInput: Bool = false

    /// Preview text for OUTPUT: full text when not previewing, else
    /// bounded 50,000-char prefix. Copy/Export must always use the
    /// complete `outputText`, never this preview.
    var inputPreviewText: String {
        if isInputPreview && !isEditingFullInput {
            return String(inputText.prefix(50_000))
        }
        return inputText
    }

    var inputPreviewBanner: String? {
        guard isInputPreview && !isEditingFullInput else { return nil }
        let totalBytes = inputText.utf8.count
        return "Showing 50 KB read-only preview of \(totalBytes) bytes • Full input preserved for Format/Minify"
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
    var searchTask: Task<Void, Never>?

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
    private var _isOutputStale: Bool = false
    var isOutputStale: Bool {
        get { _isOutputStale && !outputText.isEmpty && !inputText.isEmpty }
        set { _isOutputStale = newValue }
    }
    var hasPerformedTransform: Bool = false
    /// Snapshot of the input that produced the current output — cleared
    /// together with the stale flag so a cleared state can never read
    /// as stale on a later edit.
    var lastProcessedInput: String? = nil

    var validationStatus: (isValid: Bool, message: String, line: Int?, column: Int?) = (true, "", nil, nil)
    var isProcessing: Bool = false
    var processingLabel: String? = nil
    var lastElapsedMs: Int? = nil
    var lastOutputByteCount: Int? = nil

    var validationTask: Task<Void, Never>?
    var jsonGeneration: Int = 0

    let service = DeveloperToolService.shared
    let largeFiles = LargeFileManager.shared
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
        default:
            break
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
        default:
            break
        }
    }

    func cancelProcessing() {
        validationTask?.cancel()
        searchTask?.cancel()
        jsonGeneration += 1
        isProcessing = false
        processingLabel = nil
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
    var hasPerformedURLAction = false
    var lastURLActionWasDecode = false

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
        isOutputStale = false
        hasPerformedTransform = false
        lastProcessedInput = nil
        isInputPreview = false
        isEditingFullInput = false
    }

    func showError(_ message: String) {
        alertMessage = message
        showAlert = true
    }

}
