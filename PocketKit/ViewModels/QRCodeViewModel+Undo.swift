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

    nonisolated init(snapshot: QRDesignSnapshot, actionName: String) {
        self.snapshot = snapshot
        self.actionName = actionName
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
    nonisolated mutating func record(before snapshot: QRDesignSnapshot, actionName: String) {
        undoEntries.append(QRStyleUndoEntry(snapshot: snapshot, actionName: actionName))
        if undoEntries.count > maxDepth {
            undoEntries.removeFirst(undoEntries.count - maxDepth)
        }
        redoEntries.removeAll()
    }

    /// Pops the most recent undo entry and pushes `currentSnapshot` onto the redo stack.
    nonisolated mutating func popUndo(currentSnapshot: QRDesignSnapshot) -> QRStyleUndoEntry? {
        guard let entry = undoEntries.popLast() else { return nil }
        redoEntries.append(QRStyleUndoEntry(snapshot: currentSnapshot, actionName: entry.actionName))
        if redoEntries.count > maxDepth {
            redoEntries.removeFirst(redoEntries.count - maxDepth)
        }
        return entry
    }

    /// Pops the most recent redo entry and pushes `currentSnapshot` onto the undo stack.
    nonisolated mutating func popRedo(currentSnapshot: QRDesignSnapshot) -> QRStyleUndoEntry? {
        guard let entry = redoEntries.popLast() else { return nil }
        undoEntries.append(QRStyleUndoEntry(snapshot: currentSnapshot, actionName: entry.actionName))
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

    nonisolated init(startSnapshot: QRDesignSnapshot, actionName: String) {
        self.startSnapshot = startSnapshot
        self.actionName = actionName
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

    // MARK: - Discrete Style Mutations

    /// Executes a discrete QR style mutation, recording a single undo step when the
    /// captured `QRDesignSnapshot` changes.
    @MainActor
    func performUndoableStyleMutation(actionName: String, _ mutation: () -> Void) {
        if isApplyingUndoRedo {
            mutation()
            return
        }

        if activeStyleTransaction != nil {
            endStyleTransaction()
        }
        activeCoalescingState = nil
        resignActiveTextFieldFocusIfNeeded()

        let before = captureDesignSnapshot(includeCenterMark: true)
        mutation()
        let after = captureDesignSnapshot(includeCenterMark: true)

        guard before != after else { return }
        recordUndoStep(before: before, actionName: actionName)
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

        let startSnapshot = captureDesignSnapshot(includeCenterMark: true)
        activeStyleTransaction = QRStyleTransaction(
            startSnapshot: startSnapshot,
            actionName: actionName
        )
    }

    /// Finalizes an explicit slider drag transaction (`Slider(..., onEditingChanged: false)`),
    /// pushing strictly one undo step if the final snapshot differs from `startSnapshot`.
    @MainActor
    func endStyleTransaction() {
        guard let transaction = activeStyleTransaction else { return }
        activeStyleTransaction = nil

        guard !isApplyingUndoRedo else { return }
        let finalSnapshot = captureDesignSnapshot(includeCenterMark: true)
        guard transaction.startSnapshot != finalSnapshot else { return }

        recordUndoStep(before: transaction.startSnapshot, actionName: transaction.actionName)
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
            mutation()
            return
        }

        if activeStyleTransaction != nil {
            endStyleTransaction()
        }
        resignActiveTextFieldFocusIfNeeded()

        let before = captureDesignSnapshot(includeCenterMark: true)
        mutation()
        let after = captureDesignSnapshot(includeCenterMark: true)

        guard before != after else { return }

        if let active = activeCoalescingState,
           active.key == key {
            let elapsed = now.timeIntervalSince(active.lastMutationDate)
            if elapsed >= 0 && elapsed <= window {
                activeCoalescingState = QRStyleCoalescingState(key: key, lastMutationDate: now)
                return
            }
        }

        recordUndoStep(before: before, actionName: actionName)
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
    private func recordUndoStep(before snapshot: QRDesignSnapshot, actionName: String) {
        styleUndoStack.record(before: snapshot, actionName: actionName)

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

        let currentSnapshot = captureDesignSnapshot(includeCenterMark: true)
        guard let entry = styleUndoStack.popUndo(currentSnapshot: currentSnapshot) else {
            return nil
        }

        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }
        applyDesignSnapshot(entry.snapshot, includeCenterMark: true)
        return entry
    }

    @MainActor
    private func performRedoStyleStep() -> QRStyleUndoEntry? {
        activeStyleTransaction = nil
        activeCoalescingState = nil

        let currentSnapshot = captureDesignSnapshot(includeCenterMark: true)
        guard let entry = styleUndoStack.popRedo(currentSnapshot: currentSnapshot) else {
            return nil
        }

        isApplyingUndoRedo = true
        defer { isApplyingUndoRedo = false }
        applyDesignSnapshot(entry.snapshot, includeCenterMark: true)
        return entry
    }
}
