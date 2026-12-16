//
//  TextToolViewModel+Operations.swift
//  PocketKit
//
//  In-memory JSON/Base64/URL operations, moved verbatim from
//  TextToolViewModel.swift (Phase 06 modularize; behavior unchanged).
//

import SwiftUI
import AppKit

extension TextToolViewModel {
    // MARK: - Output pipeline (off-main-thread, <25 MB unchanged)

    func runDetached(label: String, _ produce: @escaping @Sendable () throws -> String) {
        jsonGeneration += 1
        let generation = jsonGeneration
        validationTask?.cancel()

        let inputSnapshot = inputText
        lastProcessedInput = inputSnapshot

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
                    self.lastProcessedInput = inputSnapshot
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
    func runDetachedLarge(label: String, produce: @escaping @Sendable (Data) throws -> String) {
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

    func applyValidation(input: String, isValid: Bool, message: String, line: Int?, column: Int?) {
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

    func scheduleValidation(debounced: Bool) {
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

}
