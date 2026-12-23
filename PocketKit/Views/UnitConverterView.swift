//
//  UnitConverterView.swift
//  PocketKit
//

import AppKit
import SwiftUI

// MARK: - Focused Scene Menu Bar Command Target

/// Stable scene-level reference target published via `.focusedSceneValue` while
/// `UnitConverterView` is active. Keeping object identity (`===`) constant across
/// view updates prevents macOS menu re-diffing and flickering while open.
@Observable
@MainActor
final class UnitConverterCommandTarget: Equatable {
    var canSave: Bool = false
    var canCopyResult: Bool = false
    var canSwap: Bool = false
    var canUndo: Bool = false
    var canRedo: Bool = false

    @ObservationIgnored var focusSmartBar: () -> Void = {}
    @ObservationIgnored var swapUnits: () -> Void = {}
    @ObservationIgnored var saveToHistory: () -> Void = {}
    @ObservationIgnored var copyResult: () -> Void = {}
    @ObservationIgnored var copyEquation: () -> Void = {}
    @ObservationIgnored var togglePin: () -> Void = {}
    @ObservationIgnored var toggleHistory: () -> Void = {}
    @ObservationIgnored var toggleFavorites: () -> Void = {}
    @ObservationIgnored var toggleGuide: () -> Void = {}
    @ObservationIgnored var undo: () -> Void = {}
    @ObservationIgnored var redo: () -> Void = {}

    nonisolated static func == (lhs: UnitConverterCommandTarget, rhs: UnitConverterCommandTarget) -> Bool {
        lhs === rhs
    }

    func clearHandlers() {
        focusSmartBar = {}
        swapUnits = {}
        saveToHistory = {}
        copyResult = {}
        copyEquation = {}
        togglePin = {}
        toggleHistory = {}
        toggleFavorites = {}
        toggleGuide = {}
        undo = {}
        redo = {}
    }
}

private struct UnitConverterCommandTargetKey: FocusedValueKey {
    typealias Value = UnitConverterCommandTarget
}

extension FocusedValues {
    var unitConverterCommandTarget: UnitConverterCommandTarget? {
        get { self[UnitConverterCommandTargetKey.self] }
        set { self[UnitConverterCommandTargetKey.self] = newValue }
    }
}

// MARK: - Text-Field-Safe Scoped Undo/Redo Key Monitor

/// Lifecycle-managed local key-down monitor that handles `⌘Z` / `⇧⌘Z` for
/// converter state undo/redo without intercepting native undo/redo inside text
/// controls or modal sheets.
@MainActor
private final class UnitConverterUndoKeyMonitor {
    nonisolated(unsafe) private var eventMonitor: Any?
    private var onUndo: (() -> Bool)?
    private var onRedo: (() -> Bool)?

    func start(
        onUndo: @escaping () -> Bool,
        onRedo: @escaping () -> Bool
    ) {
        self.onUndo = onUndo
        self.onRedo = onRedo
        guard eventMonitor == nil else { return }

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard Thread.isMainThread else { return event }
            let handled = MainActor.assumeIsolated {
                self?.handleKeyDown(event) ?? false
            }
            return handled ? nil : event
        }
    }

    func stop() {
        onUndo = nil
        onRedo = nil
        guard let monitor = eventMonitor else { return }
        NSEvent.removeMonitor(monitor)
        eventMonitor = nil
    }

    deinit {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard event.charactersIgnoringModifiers?.lowercased() == "z" else {
            return false
        }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isUndo = modifiers == .command
        let isRedo = modifiers == [.command, .shift]
        guard isUndo || isRedo else {
            return false
        }

        guard let keyWindow = NSApp.keyWindow,
              NSApp.modalWindow == nil,
              keyWindow.attachedSheet == nil,
              !Self.isTextInputResponder(keyWindow.firstResponder) else {
            return false
        }

        return isUndo ? (onUndo?() ?? false) : (onRedo?() ?? false)
    }

    private static func isTextInputResponder(_ responder: NSResponder?) -> Bool {
        responder is NSTextView || responder is NSTextField || responder is NSText
    }
}

struct UnitConverterView: View {
    private struct CommandSyncState: Equatable {
        let fromValueString: String
        let toValueString: String
        let fromUnitIndex: Int
        let toUnitIndex: Int
        let selectedCategory: ConversionCategory
        let activeInputSide: UnitConverterViewModel.ActiveInputSide
        let canUndo: Bool
        let canRedo: Bool
    }

    @State private var viewModel: UnitConverterViewModel
    @State private var commandTarget = UnitConverterCommandTarget()
    @State private var undoKeyMonitor = UnitConverterUndoKeyMonitor()
    @FocusState private var isSmartBarFocused: Bool

    @State private var isFavoritesPresented: Bool = false
    @State private var isHistoryPresented: Bool = false
    @State private var isGuidePresented: Bool = false

    @State private var showFeedback: Bool = false
    @State private var feedbackMessage: String = ""
    @State private var feedbackIsError: Bool = false
    @State private var feedbackTask: Task<Void, Never>?

    @State private var pendingDeleteEntry: ConversionRecord?
    @State private var showDeleteConfirmation: Bool = false
    @State private var showBulkDeleteConfirmation: Bool = false
    @State private var showClearConfirmation: Bool = false
    @State private var showInvalidInputAlert: Bool = false

    @MainActor
    init(viewModel: UnitConverterViewModel? = nil) {
        _viewModel = State(
            initialValue: viewModel ?? UnitConverterViewModel(storage: .shared, persistsChanges: true)
        )
    }

    private var bulkDeleteAlertTitle: String {
        let count = viewModel.selectedHistoryIDs.count
        return count == 1 ? "Delete 1 Selected Entry?" : "Delete \(count) Selected Entries?"
    }

    private var commandSyncState: CommandSyncState {
        CommandSyncState(
            fromValueString: viewModel.fromValueString,
            toValueString: viewModel.toValueString,
            fromUnitIndex: viewModel.fromUnitIndex,
            toUnitIndex: viewModel.toUnitIndex,
            selectedCategory: viewModel.selectedCategory,
            activeInputSide: viewModel.activeInputSide,
            canUndo: viewModel.canUndo,
            canRedo: viewModel.canRedo
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    UnitConverterSmartBarSection(
                        viewModel: viewModel,
                        smartBarFocus: $isSmartBarFocused,
                        isFavoritesPresented: $isFavoritesPresented,
                        isHistoryPresented: $isHistoryPresented,
                        isGuidePresented: $isGuidePresented,
                        onApplySmartQuery: handleApplySmartQuery,
                        onCopySmartResult: { value in
                            PasteboardHelper.copy(text: value)
                            triggerFeedback("Copied \(value)")
                        },
                        onSelectSearchResult: handleSelectSearchResult,
                        onUndo: handleUndo,
                        onRedo: handleRedo,
                        favoritesPopover: { favoritesPopoverContent },
                        historyPopover: { historyPopoverContent },
                        guidePopover: { UnitGuidePopoverView() }
                    )

                    UnitConverterHeroCard(
                        viewModel: viewModel,
                        onCopyValue: { value, label in
                            PasteboardHelper.copy(text: value)
                            triggerFeedback("Copied \(label)")
                        },
                        onSaveToHistory: handleSaveToHistory,
                        onTogglePin: handleTogglePin,
                        onInvalidInput: {
                            if !showInvalidInputAlert {
                                showInvalidInputAlert = true
                            }
                        },
                        onSwapUnits: handleSwapUnits
                    )

                    UnitCompareMatrixView(
                        viewModel: viewModel,
                        onCopyValue: { value, _ in
                            PasteboardHelper.copy(text: value)
                            triggerFeedback("Copied \(value)")
                        },
                        onSetAsSource: { index, _ in
                            viewModel.setSourceFromCompare(unitIndex: index)
                            triggerFeedback("Source set to \(viewModel.fromUnit.symbol)")
                        },
                        onSetAsTarget: { index in
                            viewModel.toUnitIndex = index
                            triggerFeedback("Target set to \(viewModel.toUnit.symbol)")
                        }
                    )
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .controlBackgroundColor))

            if showFeedback {
                feedbackToastOverlay
            }
        }
        .focusedSceneValue(\.unitConverterCommandTarget, commandTarget)
        .onAppear {
            syncCommandTarget()
            startUndoKeyMonitor()
        }
        .onChange(of: commandSyncState) { _, _ in
            syncCommandTarget()
        }
        .onDisappear {
            undoKeyMonitor.stop()
            commandTarget.clearHandlers()
            feedbackTask?.cancel()
            feedbackTask = nil
        }
        .onChange(of: isHistoryPresented) { _, isPresented in
            if !isPresented && !showBulkDeleteConfirmation {
                viewModel.isEditingHistory = false
                viewModel.deselectAllHistory()
                viewModel.historySearchText = ""
            }
        }
        .alert("Numbers & Math Only", isPresented: $showInvalidInputAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Enter digits (0–9), decimal point (.), scientific notation (e), or math operators (+, −, ×, ÷, ^, parentheses). Use the Smart Bar above to type unit names.")
        }
        .alert("Delete History Entry?", isPresented: $showDeleteConfirmation, presenting: pendingDeleteEntry) { item in
            Button("Delete", role: .destructive) {
                viewModel.deleteHistoryItem(item)
                pendingDeleteEntry = nil
                triggerFeedback("Deleted history entry")
            }
            Button("Cancel", role: .cancel) { pendingDeleteEntry = nil }
        } message: { item in
            Text("Remove \"\(item.formattedEquation)\" from your conversion history?")
        }
        .alert(bulkDeleteAlertTitle, isPresented: $showBulkDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                let count = viewModel.selectedHistoryIDs.count
                viewModel.deleteSelectedHistory()
                if !isHistoryPresented {
                    viewModel.isEditingHistory = false
                    viewModel.deselectAllHistory()
                    viewModel.historySearchText = ""
                }
                triggerFeedback("Deleted \(count) \(count == 1 ? "entry" : "entries")")
            }
            Button("Cancel", role: .cancel) {
                if !isHistoryPresented {
                    viewModel.isEditingHistory = false
                    viewModel.deselectAllHistory()
                    viewModel.historySearchText = ""
                }
            }
        } message: {
            Text("This will permanently remove the selected conversions from your history.")
        }
        .alert("Clear All History?", isPresented: $showClearConfirmation) {
            Button("Clear All", role: .destructive) {
                viewModel.clearHistory()
                triggerFeedback("Cleared history")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently remove all saved conversions from your history.")
        }
    }

    // MARK: - Popovers

    private var favoritesPopoverContent: some View {
        UnitFavoritesPopoverView(
            viewModel: viewModel,
            onApply: { pair in
                viewModel.applyPinnedPair(pair)
                isFavoritesPresented = false
                triggerFeedback("Loaded \(pair.fromSymbol) ⇄ \(pair.toSymbol)")
            },
            onUnpin: { pair in
                viewModel.unpinPair(pair)
                triggerFeedback("Unpinned pair")
            },
            onMove: { sourceIndex, destinationIndex in
                viewModel.movePinnedPair(from: sourceIndex, to: destinationIndex)
            }
        )
    }

    private var historyPopoverContent: some View {
        UnitHistoryPopoverView(
            viewModel: viewModel,
            onRestore: { record in
                viewModel.loadFromHistory(record)
                isHistoryPresented = false
                triggerFeedback("Restored conversion")
            },
            onCopyValue: { record in
                PasteboardHelper.copy(text: viewModel.copyableValue(for: record))
                triggerFeedback("Copied \(record.toValue)")
            },
            onCopyEquation: { record in
                PasteboardHelper.copy(text: viewModel.copyableEquation(for: record))
                triggerFeedback("Copied equation")
            },
            onRequestDelete: { record in
                pendingDeleteEntry = record
                showDeleteConfirmation = true
            },
            onRequestBulkDelete: { showBulkDeleteConfirmation = true },
            onRequestClearAll: { showClearConfirmation = true }
        )
    }

    // MARK: - Toast Overlay

    private var feedbackToastOverlay: some View {
        HStack(spacing: 8) {
            Image(systemName: feedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(feedbackIsError ? Color.orange : Color.green)
            Text(feedbackMessage)
                .font(PocketTypography.controlMedium)
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(feedbackIsError ? Color.orange.opacity(0.45) : Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
        .padding(.top, 14)
        .transition(.move(edge: .top).combined(with: .opacity))
        .allowsHitTesting(false)
    }

    // MARK: - Command Synchronization & Undo Monitor

    private func syncCommandTarget() {
        commandTarget.canSave = viewModel.makeRecord() != nil
        commandTarget.canCopyResult = !viewModel.fromValueString.isEmpty && !viewModel.toValueString.isEmpty
        commandTarget.canSwap = viewModel.fromUnitIndex != viewModel.toUnitIndex
        commandTarget.canUndo = viewModel.canUndo
        commandTarget.canRedo = viewModel.canRedo

        commandTarget.focusSmartBar = { isSmartBarFocused = true }
        commandTarget.swapUnits = { handleSwapUnits() }
        commandTarget.saveToHistory = { handleSaveToHistory() }
        commandTarget.copyResult = { handleCopyResult() }
        commandTarget.copyEquation = { handleCopyEquation() }
        commandTarget.togglePin = { handleTogglePin() }
        commandTarget.toggleHistory = { isHistoryPresented.toggle() }
        commandTarget.toggleFavorites = { isFavoritesPresented.toggle() }
        commandTarget.toggleGuide = { isGuidePresented.toggle() }
        commandTarget.undo = { handleUndo() }
        commandTarget.redo = { handleRedo() }
    }

    private func startUndoKeyMonitor() {
        undoKeyMonitor.start(
            onUndo: {
                guard !isHistoryPresented && !isFavoritesPresented && !isGuidePresented else {
                    return false
                }
                guard viewModel.canUndo else { return false }
                handleUndo()
                return true
            },
            onRedo: {
                guard !isHistoryPresented && !isFavoritesPresented && !isGuidePresented else {
                    return false
                }
                guard viewModel.canRedo else { return false }
                handleRedo()
                return true
            }
        )
    }

    // MARK: - Actions & Feedback

    private func handleApplySmartQuery() {
        let trimmedQuery = viewModel.smartQueryText.trimmingCharacters(in: .whitespacesAndNewlines)
        if viewModel.applySmartQuery() {
            viewModel.clearSmartQuery()
            isSmartBarFocused = false
            triggerFeedback("Applied \(viewModel.fromUnit.symbol) → \(viewModel.toUnit.symbol)")
        } else if !trimmedQuery.isEmpty {
            triggerFeedback("Couldn't parse conversion query", isError: true)
        }
    }

    private func handleSelectSearchResult(_ result: UnitSearchResult) {
        viewModel.selectSearchResult(result)
        viewModel.clearSmartQuery()
        isSmartBarFocused = false
        triggerFeedback("Switched to \(result.unit.name)")
    }

    private func handleSwapUnits() {
        guard viewModel.fromUnitIndex != viewModel.toUnitIndex else { return }
        viewModel.swapUnits()
        triggerFeedback("Swapped \(viewModel.fromUnit.symbol) ⇄ \(viewModel.toUnit.symbol)")
    }

    private func handleSaveToHistory() {
        switch viewModel.saveCurrentToHistoryOutcome() {
        case .saved:
            triggerFeedback("Saved to history")
        case .duplicate:
            triggerFeedback("Already saved in history")
        case .invalid:
            triggerFeedback("Nothing to save", isError: true)
        }
    }

    private func handleCopyResult() {
        let resultText = viewModel.activeInputSide == .target
            ? viewModel.fromValueString
            : viewModel.toValueString
        guard !resultText.isEmpty else { return }
        PasteboardHelper.copy(text: resultText)
        triggerFeedback("Copied \(resultText)")
    }

    private func handleCopyEquation() {
        guard !viewModel.fromValueString.isEmpty, !viewModel.toValueString.isEmpty else { return }
        let equation: String
        if viewModel.activeInputSide == .target {
            equation = "\(viewModel.toValueString) \(viewModel.toUnit.symbol) = \(viewModel.fromValueString) \(viewModel.fromUnit.symbol)"
        } else {
            equation = "\(viewModel.fromValueString) \(viewModel.fromUnit.symbol) = \(viewModel.toValueString) \(viewModel.toUnit.symbol)"
        }
        PasteboardHelper.copy(text: equation)
        triggerFeedback("Copied equation")
    }

    private func handleTogglePin() {
        let wasPinned = viewModel.isCurrentPairPinned
        viewModel.togglePinCurrentPair()
        triggerFeedback(wasPinned ? "Unpinned pair" : "Pinned \(viewModel.fromUnit.symbol) ⇄ \(viewModel.toUnit.symbol)")
    }

    private func handleUndo() {
        guard viewModel.canUndo else { return }
        viewModel.undo()
        triggerFeedback("Undid change")
    }

    private func handleRedo() {
        guard viewModel.canRedo else { return }
        viewModel.redo()
        triggerFeedback("Redid change")
    }

    private func triggerFeedback(_ message: String, isError: Bool = false) {
        feedbackTask?.cancel()
        feedbackMessage = message
        feedbackIsError = isError
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            showFeedback = true
        }
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                showFeedback = false
            }
        }
    }
}

#Preview {
    UnitConverterView(viewModel: UnitConverterViewModel(persistsChanges: false))
        .frame(width: 900, height: 700)
}
