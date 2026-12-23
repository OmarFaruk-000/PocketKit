//
//  QRCodeViewModel+Undo.swift
//  PocketKit
//

import Foundation
import SwiftUI
import AppKit

// MARK: - Pure Design Undo/Redo Stack & Transaction Types

/// Single design-only undo or redo entry backed by `QRDesignSnapshot`.
struct QRStyleUndoEntry: Equatable, Sendable {
    let snapshot: QRDesignSnapshot
    let actionName: String
    let logoToken: UUID?
    let captionTextOverride: String?
    let targetMode: QRType?

    nonisolated init(
        snapshot: QRDesignSnapshot,
        actionName: String,
        logoToken: UUID? = nil,
        captionTextOverride: String? = nil,
        targetMode: QRType? = nil
    ) {
        self.snapshot = snapshot
        self.actionName = actionName
        self.logoToken = logoToken
        self.captionTextOverride = captionTextOverride
        self.targetMode = targetMode
    }
}

/// Deterministic, bounded undo/redo stack for QR visual styling.
struct QRStyleUndoStack: Equatable, Sendable {
    nonisolated static let defaultMaxDepth: Int = 50

    let maxDepth: Int
    private(set) var undoEntries: [QRStyleUndoEntry] = []
    private(set) var redoEntries: [QRStyleUndoEntry] = []

    nonisolated init(maxDepth: Int = QRStyleUndoStack.defaultMaxDepth) {
        self.maxDepth = max(1, maxDepth)
    }

    nonisolated var canUndo: Bool {
        !undoEntries.isEmpty
    }

    nonisolated var canRedo: Bool {
        !redoEntries.isEmpty
    }

    nonisolated var undoActionName: String? {
        undoEntries.last?.actionName
    }

    nonisolated var redoActionName: String? {
        redoEntries.last?.actionName
    }

    /// Pushes `snapshot` onto the undo stack, drops the oldest entry if `maxDepth`
    /// is exceeded, and clears the redo stack.
    nonisolated mutating func record(
        before snapshot: QRDesignSnapshot,
        actionName: String,
        logoToken: UUID? = nil,
        captionTextOverride: String? = nil,
        targetMode: QRType? = nil
    ) {
        undoEntries.append(
            QRStyleUndoEntry(
                snapshot: snapshot,
                actionName: actionName,
                logoToken: logoToken,
                captionTextOverride: captionTextOverride,
                targetMode: targetMode
            )
        )
        if undoEntries.count > maxDepth {
            undoEntries.removeFirst(undoEntries.count - maxDepth)
        }
        redoEntries.removeAll()
    }

    /// Pops the most recent undo entry and pushes `currentSnapshot` onto the redo stack.
    nonisolated mutating func popUndo(
        currentSnapshot: QRDesignSnapshot,
        currentLogoToken: UUID? = nil,
        currentCaptionText: String? = nil,
        targetMode: QRType? = nil
    ) -> QRStyleUndoEntry? {
        guard let entry = undoEntries.popLast() else { return nil }
        let redoCaptionOverride: String? = entry.captionTextOverride != nil ? currentCaptionText : nil
        redoEntries.append(
            QRStyleUndoEntry(
                snapshot: currentSnapshot,
                actionName: entry.actionName,
                logoToken: currentLogoToken,
                captionTextOverride: redoCaptionOverride,
                targetMode: targetMode ?? entry.targetMode
            )
        )
        if redoEntries.count > maxDepth {
            redoEntries.removeFirst(redoEntries.count - maxDepth)
        }
        return entry
    }

    /// Pops the most recent redo entry and pushes `currentSnapshot` onto the undo stack.
    nonisolated mutating func popRedo(
        currentSnapshot: QRDesignSnapshot,
        currentLogoToken: UUID? = nil,
        currentCaptionText: String? = nil,
        targetMode: QRType? = nil
    ) -> QRStyleUndoEntry? {
        guard let entry = redoEntries.popLast() else { return nil }
        let undoCaptionOverride: String? = entry.captionTextOverride != nil ? currentCaptionText : nil
        undoEntries.append(
            QRStyleUndoEntry(
                snapshot: currentSnapshot,
                actionName: entry.actionName,
                logoToken: currentLogoToken,
                captionTextOverride: undoCaptionOverride,
                targetMode: targetMode ?? entry.targetMode
            )
        )
        if undoEntries.count > maxDepth {
            undoEntries.removeFirst(undoEntries.count - maxDepth)
        }
        return entry
    }

    nonisolated mutating func clear() {
        undoEntries.removeAll()
        redoEntries.removeAll()
    }
}

/// Captures the pre-drag design snapshot for an explicit `Slider` editing session.
struct QRStyleTransaction: Equatable, Sendable {
    let startSnapshot: QRDesignSnapshot
    let actionName: String
    let startLogoToken: UUID?
    let targetMode: QRType?

    nonisolated init(
        startSnapshot: QRDesignSnapshot,
        actionName: String,
        startLogoToken: UUID? = nil,
        targetMode: QRType? = nil
    ) {
        self.startSnapshot = startSnapshot
        self.actionName = actionName
        self.startLogoToken = startLogoToken
        self.targetMode = targetMode
    }
}

/// Tracks active time-windowed coalescing for continuous `ColorPicker` drags.
struct QRStyleCoalescingState: Equatable, Sendable {
    let key: String
    let lastMutationDate: Date

    nonisolated init(key: String, lastMutationDate: Date) {
        self.key = key
        self.lastMutationDate = lastMutationDate
    }
}

/// Dedicated `NSObject` registration token for `Foundation.UndoManager` so QR design
/// undo registrations can be cleanly removed on `QRCodeStudioView.onDisappear` without
/// affecting text field or other tool undo history.
@MainActor
final class QRUndoRegistrationTarget: NSObject {
    weak var viewModel: QRCodeViewModel?

    nonisolated override init() {
        super.init()
    }
}

// MARK: - QRCodeViewModel Design Undo/Redo & Coalescing Engine

extension QRCodeViewModel {
    // MARK: - Observable Undo/Redo & Reset State

    @MainActor
    var canUndoStyle: Bool {
        styleUndoStack.canUndo
    }

    @MainActor
    var canRedoStyle: Bool {
        styleUndoStack.canRedo
    }

    @MainActor
    var undoActionName: String? {
        styleUndoStack.undoActionName
    }

    @MainActor
    var redoActionName: String? {
        styleUndoStack.redoActionName
    }

    /// True when the active QR visual or caption styling differs from `QRDesignSnapshot.default`.
    @MainActor
    var canResetVisualStyle: Bool {
        !hasDefaultVisualStyle
    }

    // MARK: - Custom Logo Undo Token Management

    /// Registers a stable `UUID` token for an in-memory `NSImage` instance so logo swaps
    /// and removals participate in `Equatable, Sendable` undo entries while preserving exact
    /// `NSImage` reference identity across reset, undo, and redo.
    @MainActor
    func registerUndoLogoToken(for image: NSImage?) -> UUID? {
        guard let image else { return nil }
        let identity = ObjectIdentifier(image)
        if let existingToken = undoLogoTokensByIdentity[identity],
           undoLogoImagesByToken[existingToken] === image {
            return existingToken
        }
        let token = UUID()
        undoLogoTokensByIdentity[identity] = token
        undoLogoImagesByToken[token] = image
        return token
    }

    /// Releases cached undo/redo logo images no longer referenced by the undo stack,
    /// redo stack, active slider transaction, or any mode's active custom center image.
    @MainActor
    func pruneUnusedUndoLogos() {
        var retainedTokens = Set<UUID>()
        for entry in styleUndoStack.undoEntries {
            if let token = entry.logoToken {
                retainedTokens.insert(token)
            }
        }
        for entry in styleUndoStack.redoEntries {
            if let token = entry.logoToken {
                retainedTokens.insert(token)
            }
        }
        if let token = activeStyleTransaction?.startLogoToken {
            retainedTokens.insert(token)
        }
        for config in centerMarkByMode.values {
            if let image = config.customImage,
               let token = undoLogoTokensByIdentity[ObjectIdentifier(image)] {
                retainedTokens.insert(token)
            }
        }

        undoLogoImagesByToken = undoLogoImagesByToken.filter { retainedTokens.contains($0.key) }
        undoLogoTokensByIdentity = undoLogoTokensByIdentity.filter { _, token in
            undoLogoImagesByToken[token] != nil
        }
    }

    // MARK: - Discrete Style Mutations

    /// Executes a discrete QR style mutation, suppressing intermediate renders and
    /// recording a single undo step when the captured `QRDesignSnapshot`, active logo,
    /// or (when `trackCaptionText == true`) `captionText` changes.
    @MainActor
    func performUndoableStyleMutation(
        actionName: String,
        trackCaptionText: Bool = false,
        _ mutation: () -> Void
    ) {
        if isApplyingUndoRedo {
            let wasSuppressing = isSuppressingGeneration
            isSuppressingGeneration = true
            mutation()
            isSuppressingGeneration = wasSuppressing
            if !wasSuppressing {
                generateQRCode()
            }
            return
        }

        if activeStyleTransaction != nil {
            endStyleTransaction()
        }
        activeCoalescingState = nil
        resignActiveTextFieldFocusIfNeeded()

        let mutationMode = selectedType
        let before = captureDesignSnapshot(for: mutationMode, includeCenterMark: true)
        let beforeLogoToken = registerUndoLogoToken(for: activeCenterImage(for: mutationMode))
        let beforeCaption = trackCaptionText ? captionConfig(for: mutationMode).text : nil

        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true
        mutation()
        isSuppressingGeneration = wasSuppressing

        let after = captureDesignSnapshot(for: mutationMode, includeCenterMark: true)
        let afterLogoToken = registerUndoLogoToken(for: activeCenterImage(for: mutationMode))
        let afterCaption = trackCaptionText ? captionConfig(for: mutationMode).text : nil

        let didChange = before != after
            || beforeLogoToken != afterLogoToken
            || (trackCaptionText && beforeCaption != afterCaption)

        guard didChange else { return }

        recordUndoStep(
            before: before,
            actionName: actionName,
            logoToken: beforeLogoToken,
            captionTextOverride: trackCaptionText ? beforeCaption : nil,
            targetMode: mutationMode
        )

        if !wasSuppressing {
            generateQRCode()
        }
    }

    // MARK: - Explicit Slider Transactions

    /// Begins an explicit slider drag transaction (`Slider(..., onEditingChanged: true)`),
    /// capturing the pre-drag `QRDesignSnapshot` once while intermediate drag updates
    /// render smoothly at 60fps without pushing intermediate undo steps.
    @MainActor
    func beginStyleTransaction(actionName: String) {
        guard !isApplyingUndoRedo else { return }

        if let existing = activeStyleTransaction {
            if existing.actionName == actionName {
                return
            }
            endStyleTransaction()
        }

        activeCoalescingState = nil
        resignActiveTextFieldFocusIfNeeded()

        let mutationMode = selectedType
        let startSnapshot = captureDesignSnapshot(for: mutationMode, includeCenterMark: true)
        let startLogoToken = registerUndoLogoToken(for: activeCenterImage(for: mutationMode))
        activeStyleTransaction = QRStyleTransaction(
            startSnapshot: startSnapshot,
            actionName: actionName,
            startLogoToken: startLogoToken,
            targetMode: mutationMode
        )
    }

    /// Finalizes an explicit slider drag transaction (`Slider(..., onEditingChanged: false)`),
    /// pushing strictly one undo step if the final snapshot differs from `startSnapshot`.
    @MainActor
    func endStyleTransaction() {
        guard let transaction = activeStyleTransaction else { return }
        activeStyleTransaction = nil

        guard !isApplyingUndoRedo else { return }
        let mutationMode = transaction.targetMode ?? selectedType
        let finalSnapshot = captureDesignSnapshot(for: mutationMode, includeCenterMark: true)
        let finalLogoToken = registerUndoLogoToken(for: activeCenterImage(for: mutationMode))
        guard transaction.startSnapshot != finalSnapshot
                || transaction.startLogoToken != finalLogoToken else {
            return
        }

        recordUndoStep(
            before: transaction.startSnapshot,
            actionName: transaction.actionName,
            logoToken: transaction.startLogoToken,
            targetMode: mutationMode
        )
    }

    // MARK: - Time-Windowed Coalescing (ColorPicker Continuous Dragging)

    /// Coalesces rapid continuous style mutations (such as `ColorPicker` dragging) sharing
    /// the same `key` within `window` seconds into a single undo entry.
    @MainActor
    func recordCoalescedStyleMutation(
        key: String,
        actionName: String,
        window: TimeInterval = 0.75,
        now: Date = Date(),
        _ mutation: () -> Void
    ) {
        if isApplyingUndoRedo {
            let wasSuppressing = isSuppressingGeneration
            isSuppressingGeneration = true
            mutation()
            isSuppressingGeneration = wasSuppressing
            if !wasSuppressing {
                generateQRCode()
            }
            return
        }

        if activeStyleTransaction != nil {
            endStyleTransaction()
        }
        resignActiveTextFieldFocusIfNeeded()

        let mutationMode = selectedType
        let before = captureDesignSnapshot(for: mutationMode, includeCenterMark: true)
        let beforeLogoToken = registerUndoLogoToken(for: activeCenterImage(for: mutationMode))

        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true
        mutation()
        isSuppressingGeneration = wasSuppressing

        let after = captureDesignSnapshot(for: mutationMode, includeCenterMark: true)
        let afterLogoToken = registerUndoLogoToken(for: activeCenterImage(for: mutationMode))

        guard before != after || beforeLogoToken != afterLogoToken else { return }

        if !wasSuppressing {
            generateQRCode()
        }

        if let active = activeCoalescingState,
           active.key == key {
            let elapsed = now.timeIntervalSince(active.lastMutationDate)
            if elapsed >= 0 && elapsed <= window {
                activeCoalescingState = QRStyleCoalescingState(key: key, lastMutationDate: now)
                return
            }
        }

        recordUndoStep(
            before: before,
            actionName: actionName,
            logoToken: beforeLogoToken,
            targetMode: mutationMode
        )
        activeCoalescingState = QRStyleCoalescingState(key: key, lastMutationDate: now)
    }

    // MARK: - Undo, Redo & Safe Visual Style Reset

    /// Restores the previous `QRDesignSnapshot` without erasing user QR payload,
    /// caption text, or in-memory custom center logo image.
    @MainActor
    func undoStyle() {
        guard !isApplyingUndoRedo else { return }
        if activeStyleTransaction != nil {
            endStyleTransaction()
        }
        activeCoalescingState = nil
        resignActiveTextFieldFocusIfNeeded()

        guard canUndoStyle else { return }

        if let undoManager = attachedUndoManager,
           !isPerformingUndoManagerCallback,
           !undoManager.isUndoing,
           !undoManager.isRedoing,
           registeredUndoManagerUndoCount > 0,
           undoManager.canUndo {
            let previousUndoCount = styleUndoStack.undoEntries.count
            undoManager.undo()
            if styleUndoStack.undoEntries.count < previousUndoCount {
                return
            }
        }

        _ = performUndoStyleStep()
    }

    /// Re-applies the most recently undone `QRDesignSnapshot`.
    @MainActor
    func redoStyle() {
        guard !isApplyingUndoRedo else { return }
        if activeStyleTransaction != nil {
            endStyleTransaction()
        }
        activeCoalescingState = nil
        resignActiveTextFieldFocusIfNeeded()

        guard canRedoStyle else { return }

        if let undoManager = attachedUndoManager,
           !isPerformingUndoManagerCallback,
           !undoManager.isUndoing,
           !undoManager.isRedoing,
           registeredUndoManagerRedoCount > 0,
           undoManager.canRedo {
            let previousRedoCount = styleUndoStack.redoEntries.count
            undoManager.redo()
            if styleUndoStack.redoEntries.count < previousRedoCount {
                return
            }
        }

        _ = performRedoStyleStep()
    }

    /// Resets core visual styling and caption visual styling to `QRDesignSnapshot.default`
    /// as a single undoable action while strictly preserving user QR payload, `captionText`,
    /// and the active mode's center mark / uploaded custom logo.
    @MainActor
    func resetVisualStyle() {
        resignActiveTextFieldFocusIfNeeded()
        guard canResetVisualStyle else { return }

        performUndoableStyleMutation(actionName: "Reset Style") {
            resetVisualStyleToDefaults()
        }
        postFeedback("Visual style reset")
    }

    // MARK: - Window UndoManager Bridge & TextField Focus Routing

    /// Attaches the active window's native `UndoManager` while `QRCodeStudioView` is onscreen.
    @MainActor
    func attachUndoManager(_ undoManager: UndoManager?) {
        guard attachedUndoManager !== undoManager else { return }
        detachUndoManager()
        undoRegistrationTarget.viewModel = self
        attachedUndoManager = undoManager
    }

    /// Detaches from the window's `UndoManager` on disappear, scrubbing only QR design
    /// actions registered against `undoRegistrationTarget` while keeping `styleUndoStack`
    /// intact inside `QRCodeViewModel`.
    @MainActor
    func detachUndoManager() {
        if let undoManager = attachedUndoManager {
            undoManager.removeAllActions(withTarget: undoRegistrationTarget)
        }
        attachedUndoManager = nil
        registeredUndoManagerUndoCount = 0
        registeredUndoManagerRedoCount = 0
    }

    /// Resigns first responder when an `NSTextView` field editor is focused so subsequent
    /// `⌘Z` / `⇧⌘Z` shortcuts route natively to the QR design `UndoManager` rather than
    /// the previously focused text input.
    @MainActor
    func resignActiveTextFieldFocusIfNeeded() {
        guard let keyWindow = NSApp?.keyWindow,
              keyWindow.firstResponder is NSTextView else {
            return
        }
        keyWindow.makeFirstResponder(nil)
    }

    // MARK: - Internal Stack & UndoManager Helpers

    @MainActor
    private func recordUndoStep(
        before snapshot: QRDesignSnapshot,
        actionName: String,
        logoToken: UUID? = nil,
        captionTextOverride: String? = nil,
        targetMode: QRType? = nil
    ) {
        styleUndoStack.record(
            before: snapshot,
            actionName: actionName,
            logoToken: logoToken,
            captionTextOverride: captionTextOverride,
            targetMode: targetMode
        )
        pruneUnusedUndoLogos()

        guard let undoManager = attachedUndoManager else { return }
        registeredUndoManagerUndoCount = min(styleUndoStack.maxDepth, registeredUndoManagerUndoCount + 1)
        registeredUndoManagerRedoCount = 0
        registerUndoHandler(on: undoManager, actionName: actionName)
    }

    @MainActor
    private func registerUndoHandler(on undoManager: UndoManager, actionName: String) {
        undoRegistrationTarget.viewModel = self

        // Ensure an active undo group exists before calling `registerUndo` (required when
        // `groupsByEvent == false` or in headless `swift test` without an AppKit RunLoop event),
        // closing only the group we explicitly opened.
        let openedExplicitGroup = undoManager.isUndoRegistrationEnabled && undoManager.groupingLevel == 0
        if openedExplicitGroup {
            undoManager.beginUndoGrouping()
        }
        defer {
            if openedExplicitGroup, undoManager.groupingLevel > 0 {
                undoManager.endUndoGrouping()
            }
        }

        undoManager.registerUndo(withTarget: undoRegistrationTarget) { target in
            MainActor.assumeIsolated {
                target.viewModel?.handleUndoManagerInvocation()
            }
        }
        undoManager.setActionName(actionName)
    }

    @MainActor
    fileprivate func handleUndoManagerInvocation() {
        guard let undoManager = attachedUndoManager else { return }

        isPerformingUndoManagerCallback = true
        defer { isPerformingUndoManagerCallback = false }

        if undoManager.isUndoing {
            registeredUndoManagerUndoCount = max(0, registeredUndoManagerUndoCount - 1)
            guard let entry = performUndoStyleStep() else { return }
            registeredUndoManagerRedoCount = min(styleUndoStack.maxDepth, registeredUndoManagerRedoCount + 1)
            registerUndoHandler(on: undoManager, actionName: entry.actionName)
        } else if undoManager.isRedoing {
            registeredUndoManagerRedoCount = max(0, registeredUndoManagerRedoCount - 1)
            guard let entry = performRedoStyleStep() else { return }
            registeredUndoManagerUndoCount = min(styleUndoStack.maxDepth, registeredUndoManagerUndoCount + 1)
            registerUndoHandler(on: undoManager, actionName: entry.actionName)
        }
    }

    @MainActor
    private func performUndoStyleStep() -> QRStyleUndoEntry? {
        activeStyleTransaction = nil
        activeCoalescingState = nil

        let destinationMode = styleUndoStack.undoEntries.last?.targetMode ?? selectedType
        let currentSnapshot = captureDesignSnapshot(for: destinationMode, includeCenterMark: true)
        let currentLogoToken = registerUndoLogoToken(for: activeCenterImage(for: destinationMode))
        let currentCaption = captionConfig(for: destinationMode).text
        guard let entry = styleUndoStack.popUndo(
            currentSnapshot: currentSnapshot,
            currentLogoToken: currentLogoToken,
            currentCaptionText: currentCaption,
            targetMode: destinationMode
        ) else {
            return nil
        }

        applyUndoRedoEntry(entry, previousLogoToken: currentLogoToken)
        pruneUnusedUndoLogos()
        return entry
    }

    @MainActor
    private func performRedoStyleStep() -> QRStyleUndoEntry? {
        activeStyleTransaction = nil
        activeCoalescingState = nil

        let destinationMode = styleUndoStack.redoEntries.last?.targetMode ?? selectedType
        let currentSnapshot = captureDesignSnapshot(for: destinationMode, includeCenterMark: true)
        let currentLogoToken = registerUndoLogoToken(for: activeCenterImage(for: destinationMode))
        let currentCaption = captionConfig(for: destinationMode).text
        guard let entry = styleUndoStack.popRedo(
            currentSnapshot: currentSnapshot,
            currentLogoToken: currentLogoToken,
            currentCaptionText: currentCaption,
            targetMode: destinationMode
        ) else {
            return nil
        }

        applyUndoRedoEntry(entry, previousLogoToken: currentLogoToken)
        pruneUnusedUndoLogos()
        return entry
    }

    @MainActor
    private func applyUndoRedoEntry(_ entry: QRStyleUndoEntry, previousLogoToken: UUID?) {
        let destinationMode = entry.targetMode ?? selectedType
        let restoredLogo = entry.logoToken.flatMap { undoLogoImagesByToken[$0] }

        isApplyingUndoRedo = true
        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true
        applyDesignSnapshot(
            entry.snapshot,
            for: destinationMode,
            includeCenterMark: true,
            resolvedLogoImage: restoredLogo
        )
        if entry.snapshot.centerMark.type == .image,
           entry.logoToken == nil,
           previousLogoToken != nil {
            var mark = centerMarkConfig(for: destinationMode)
            mark.customImage = nil
            centerMarkByMode[destinationMode] = mark
        }
        if let restoredCaption = entry.captionTextOverride {
            var caption = captionConfig(for: destinationMode)
            caption.text = restoredCaption
            captionByMode[destinationMode] = caption
        }
        isSuppressingGeneration = wasSuppressing
        isApplyingUndoRedo = false
        if !wasSuppressing {
            generateQRCode()
        }
    }
}
