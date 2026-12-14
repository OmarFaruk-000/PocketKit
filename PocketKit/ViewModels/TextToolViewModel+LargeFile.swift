//
//  TextToolViewModel+LargeFile.swift
//  PocketKit
//
//  Large File Mode (import, windowed navigation, search, chunked
//  export), moved verbatim from TextToolViewModel.swift (Phase 06
//  modularize; behavior unchanged).
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension TextToolViewModel {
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

    func exitLargeFileMode() {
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

    func ensureLineOffsets() async throws -> [UInt32] {
        if !largeLineOffsets.isEmpty { return largeLineOffsets }
        guard let buffer = largeFileBuffer else { return [] }
        let offsets = try await largeFiles.generateLineOffsets(bytes: buffer.bytes)
        largeLineOffsets = offsets
        totalLineCount = offsets.count
        return offsets
    }

    func showWindow(startingAtLine0 lineIndex0: Int,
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

    func navigate(toMatchIndex index: Int) {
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
    func reveal(byteOffset: Int, byteLength: Int) {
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

    func matchLine0(forByteOffset offset: Int) -> Int {
        // largeLineOffsets may be empty after memory-pressure drop; rebuild lazily in caller path.
        guard !largeLineOffsets.isEmpty else { return 0 }
        return largeFiles.line(forByteOffset: offset, in: largeLineOffsets) - 1
    }

    /// Converts a UTF-8 byte subrange of `text` to a UTF-16 `NSRange`.
    func utf16Range(forLocalByteRange byteRange: Range<Int>, in text: String) -> NSRange? {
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

    func reveal(line: Int) {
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
