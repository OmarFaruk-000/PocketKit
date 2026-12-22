//
//  UnitConverterViewModel.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import SwiftUI
import Observation

@MainActor
@Observable
final class UnitConverterViewModel {
    static let maxUndoDepth: Int = 50

    let storage: HistoryStorageService
    let persistsChanges: Bool

    var selectedCategory: ConversionCategory = .length {
        didSet {
            guard !isApplyingBatchState else { return }
            guard selectedCategory != oldValue else { return }

            let previousSnapshot = UnitConverterSnapshot(
                category: oldValue,
                digitalStorageMode: digitalStorageMode,
                fromUnitIndex: fromUnitIndex,
                toUnitIndex: toUnitIndex,
                fromValueString: fromValueString,
                decimalPrecision: decimalPrecision
            )
            recordUndoSnapshot(previousSnapshot)

            performBatchUpdate {
                applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: true)
            }

            preferences.lastSelectedCategoryRawValue = selectedCategory.rawValue
            persistPreferencesIfNeeded()
        }
    }

    private var categoryFilters: [ConversionCategory: String] = [:]

    var searchText: String {
        get { categoryFilters[selectedCategory] ?? "" }
        set { categoryFilters[selectedCategory] = newValue; updateAllConversions() }
    }

    var fromUnitIndex: Int = 0 {
        didSet {
            guard !isApplyingBatchState else { return }
            guard fromUnitIndex != oldValue else { return }

            let previousSnapshot = UnitConverterSnapshot(
                category: selectedCategory,
                digitalStorageMode: digitalStorageMode,
                fromUnitIndex: oldValue,
                toUnitIndex: toUnitIndex,
                fromValueString: fromValueString,
                decimalPrecision: decimalPrecision
            )
            recordUndoSnapshot(previousSnapshot)

            recordCurrentCategoryUnitPreference()
            convertFromSource()
        }
    }

    var toUnitIndex: Int = 1 {
        didSet {
            guard !isApplyingBatchState else { return }
            guard toUnitIndex != oldValue else { return }

            let previousSnapshot = UnitConverterSnapshot(
                category: selectedCategory,
                digitalStorageMode: digitalStorageMode,
                fromUnitIndex: fromUnitIndex,
                toUnitIndex: oldValue,
                fromValueString: fromValueString,
                decimalPrecision: decimalPrecision
            )
            recordUndoSnapshot(previousSnapshot)

            recordCurrentCategoryUnitPreference()
            convertFromSource()
        }
    }

    var fromValueString: String = "1" {
        didSet {
            if isApplyingBatchState || isUpdatingSource || isUpdatingTarget { return }
            convertFromSource()
        }
    }

    var toValueString: String = "" {
        didSet {
            if isApplyingBatchState || isUpdatingSource || isUpdatingTarget { return }
            convertFromTarget()
        }
    }

    var allConversions: [ConvertedValue] = []

    var digitalStorageMode: DigitalStorageMode = .siDecimal {
        didSet {
            guard !isApplyingBatchState else { return }
            guard digitalStorageMode != oldValue else { return }

            let previousSnapshot = UnitConverterSnapshot(
                category: selectedCategory,
                digitalStorageMode: oldValue,
                fromUnitIndex: fromUnitIndex,
                toUnitIndex: toUnitIndex,
                fromValueString: fromValueString,
                decimalPrecision: decimalPrecision
            )
            recordUndoSnapshot(previousSnapshot)

            performBatchUpdate {
                resetUnits()
            }

            preferences.digitalStorageModeRawValue = digitalStorageMode.rawValue
            persistPreferencesIfNeeded()
        }
    }

    var decimalPrecision: Int = 2 {
        didSet {
            let clamped = max(0, decimalPrecision)
            if decimalPrecision != clamped {
                let originalOldValue = oldValue
                performBatchUpdate {
                    decimalPrecision = clamped
                }
                if !isApplyingBatchState, decimalPrecision != originalOldValue {
                    let previousSnapshot = UnitConverterSnapshot(
                        category: selectedCategory,
                        digitalStorageMode: digitalStorageMode,
                        fromUnitIndex: fromUnitIndex,
                        toUnitIndex: toUnitIndex,
                        fromValueString: fromValueString,
                        decimalPrecision: max(0, originalOldValue)
                    )
                    recordUndoSnapshot(previousSnapshot)
                    preferences.decimalPrecision = decimalPrecision
                    persistPreferencesIfNeeded()
                    convertFromSource()
                }
                return
            }
            guard !isApplyingBatchState else { return }
            guard decimalPrecision != oldValue else { return }

            let previousSnapshot = UnitConverterSnapshot(
                category: selectedCategory,
                digitalStorageMode: digitalStorageMode,
                fromUnitIndex: fromUnitIndex,
                toUnitIndex: toUnitIndex,
                fromValueString: fromValueString,
                decimalPrecision: oldValue
            )
            recordUndoSnapshot(previousSnapshot)

            preferences.decimalPrecision = decimalPrecision
            persistPreferencesIfNeeded()
            convertFromSource()
        }
    }

    var typographyBasePx: Double = 16.0 {
        didSet {
            let clamped: Double = typographyBasePx.isFinite ? max(1.0, typographyBasePx) : 16.0
            if typographyBasePx != clamped {
                let originalOldValue = oldValue
                performBatchUpdate {
                    typographyBasePx = clamped
                }
                if !isApplyingBatchState, typographyBasePx != originalOldValue {
                    preferences.typographyBasePx = typographyBasePx
                    persistPreferencesIfNeeded()
                    convertFromSource()
                }
                return
            }
            guard !isApplyingBatchState else { return }
            guard typographyBasePx != oldValue else { return }

            preferences.typographyBasePx = typographyBasePx
            persistPreferencesIfNeeded()
            convertFromSource()
        }
    }

    // History, Favorites & Preferences State
    var history: [ConversionRecord] = []
    var historySearchText: String = ""
    var isEditingHistory: Bool = false
    var selectedHistoryIDs: Set<UUID> = []
    var pinnedPairs: [PinnedConversionPair] = []
    var preferences: UnitConverterPreferences = .default

    // Undo / Redo State
    var undoStack: [UnitConverterSnapshot] = []
    var redoStack: [UnitConverterSnapshot] = []

    // Smart Query & Cross-Category Search State
    var smartQueryText: String = ""

    @ObservationIgnored
    var isApplyingBatchState: Bool = false

    @ObservationIgnored
    nonisolated(unsafe) private var historyChangeObserver: NSObjectProtocol?

    private var isUpdatingSource: Bool = false
    private var isUpdatingTarget: Bool = false

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var currentUnits: [NamedDimension] {
        selectedCategory.units(mode: digitalStorageMode)
    }

    var fromUnit: NamedDimension {
        guard fromUnitIndex >= 0, fromUnitIndex < currentUnits.count else { return currentUnits[0] }
        return currentUnits[fromUnitIndex]
    }

    var toUnit: NamedDimension {
        guard toUnitIndex >= 0, toUnitIndex < currentUnits.count else { return currentUnits[min(1, currentUnits.count - 1)] }
        return currentUnits[toUnitIndex]
    }

    var isBelowAbsoluteZero: Bool {
        guard let value = sanitizeValue(fromValueString, for: fromUnit) else { return false }
        return UnitConversionService.shared.isBelowAbsoluteZero(value: value, unit: fromUnit)
    }

    var activeFormula: UnitFormulaInfo {
        UnitFormulaAndCompoundService.shared.formula(
            from: fromUnit,
            to: toUnit,
            typographyBasePx: typographyBasePx
        )
    }

    var activeCompoundReadout: CompoundMeasurement? {
        guard let value = sanitizeValue(fromValueString, for: fromUnit) else { return nil }
        return UnitFormulaAndCompoundService.shared.compoundReadout(
            value: value,
            unit: fromUnit,
            category: selectedCategory
        )
    }

    var isExpressionInput: Bool {
        UnitExpressionParser.isExpression(fromValueString)
    }

    var smartQueryMatch: UnitQueryMatch? {
        UnitQueryParser.shared.parse(
            smartQueryText,
            preferredStorageMode: digitalStorageMode,
            typographyBasePx: typographyBasePx
        )
    }

    var crossCategorySearchResults: [UnitSearchResult] {
        UnitQueryParser.shared.searchUnits(
            matching: smartQueryText,
            preferredStorageMode: digitalStorageMode,
            limit: 12
        )
    }

    init(storage: HistoryStorageService = .shared, persistsChanges: Bool = false) {
        self.storage = storage
        self.persistsChanges = persistsChanges

        if persistsChanges {
            loadPersistedState()
            observeExternalHistoryChanges()
        } else {
            performBatchUpdate {
                fromUnitIndex = 0
                toUnitIndex = currentUnits.count > 1 ? 1 : 0
                fromValueString = "1"
            }
            convertFromSource()
        }
    }

    deinit {
        if let observer = historyChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func observeExternalHistoryChanges() {
        let expectedStorePath = storage.baseDirectoryURL.path
        historyChangeObserver = NotificationCenter.default.addObserver(
            forName: HistoryStorageService.historyDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard notification.userInfo?[HistoryStorageService.storePathUserInfoKey] as? String == expectedStorePath else {
                return
            }
            MainActor.assumeIsolated {
                self?.reloadHistoryFromStorage()
            }
        }
    }

    func reloadHistoryFromStorage() {
        let diskHistory = storage.loadHistory()
        if history != diskHistory {
            history = diskHistory
        }
        let validIDs = Set(history.map(\.id))
        let prunedSelection = selectedHistoryIDs.intersection(validIDs)
        if selectedHistoryIDs != prunedSelection {
            selectedHistoryIDs = prunedSelection
        }
        if history.isEmpty && isEditingHistory {
            isEditingHistory = false
        }
    }

    // MARK: - Batch State & Persistence Helpers

    func performBatchUpdate(_ body: () -> Void) {
        let previousState = isApplyingBatchState
        isApplyingBatchState = true
        defer { isApplyingBatchState = previousState }
        body()
    }

    private func loadPersistedState() {
        performBatchUpdate {
            history = storage.loadHistory()
            pinnedPairs = storage.loadFavorites()
            preferences = storage.loadPreferences()

            if let rawCategory = preferences.lastSelectedCategoryRawValue,
               let category = ConversionCategory(rawValue: rawCategory) {
                selectedCategory = category
            } else {
                selectedCategory = .length
            }

            if let mode = DigitalStorageMode(rawValue: preferences.digitalStorageModeRawValue) {
                digitalStorageMode = mode
            } else {
                digitalStorageMode = .siDecimal
            }

            decimalPrecision = max(0, preferences.decimalPrecision)

            let clampedBasePx = preferences.typographyBasePx.isFinite
                ? max(1.0, preferences.typographyBasePx)
                : 16.0
            typographyBasePx = clampedBasePx
            preferences.typographyBasePx = clampedBasePx

            applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: true)
        }
        convertFromSource()
    }

    func applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: Bool) {
        let units = currentUnits
        if let savedPreference = preferences.categoryUnits[selectedCategory.rawValue],
           let savedFromIndex = units.firstIndex(where: { $0.id == savedPreference.fromUnitID }),
           let savedToIndex = units.firstIndex(where: { $0.id == savedPreference.toUnitID }) {
            fromUnitIndex = savedFromIndex
            toUnitIndex = savedToIndex
        } else {
            fromUnitIndex = 0
            toUnitIndex = units.count > 1 ? 1 : 0
        }

        if resetInputValue {
            fromValueString = "1"
        }
        convertFromSource()
    }

    func recordCurrentCategoryUnitPreference() {
        preferences.categoryUnits[selectedCategory.rawValue] = CategoryUnitPreference(
            fromUnitID: fromUnit.id,
            toUnitID: toUnit.id,
            storageModeRawValue: selectedCategory == .digitalStorage ? digitalStorageMode.rawValue : nil
        )
        preferences.lastSelectedCategoryRawValue = selectedCategory.rawValue
        persistPreferencesIfNeeded()
    }

    func syncPreferencesFromCurrentState() {
        preferences.lastSelectedCategoryRawValue = selectedCategory.rawValue
        preferences.digitalStorageModeRawValue = digitalStorageMode.rawValue
        preferences.decimalPrecision = decimalPrecision
        preferences.typographyBasePx = typographyBasePx
        preferences.categoryUnits[selectedCategory.rawValue] = CategoryUnitPreference(
            fromUnitID: fromUnit.id,
            toUnitID: toUnit.id,
            storageModeRawValue: selectedCategory == .digitalStorage ? digitalStorageMode.rawValue : nil
        )
        persistPreferencesIfNeeded()
    }

    func persistPreferencesIfNeeded() {
        guard persistsChanges else { return }
        storage.savePreferences(preferences)
    }

    // MARK: - Unit Swapping & Undo / Redo

    func swapUnits() {
        guard fromUnitIndex != toUnitIndex else { return }

        recordUndoSnapshot(currentSnapshot())

        performBatchUpdate {
            let previousFromIndex = fromUnitIndex
            fromUnitIndex = toUnitIndex
            toUnitIndex = previousFromIndex
        }

        convertFromSource()
        recordCurrentCategoryUnitPreference()
    }

    func currentSnapshot() -> UnitConverterSnapshot {
        UnitConverterSnapshot(
            category: selectedCategory,
            digitalStorageMode: digitalStorageMode,
            fromUnitIndex: fromUnitIndex,
            toUnitIndex: toUnitIndex,
            fromValueString: fromValueString,
            decimalPrecision: decimalPrecision
        )
    }

    func recordUndoSnapshot(_ snapshot: UnitConverterSnapshot) {
        if undoStack.last == snapshot {
            return
        }
        undoStack.append(snapshot)
        if undoStack.count > Self.maxUndoDepth {
            undoStack.removeFirst(undoStack.count - Self.maxUndoDepth)
        }
        redoStack.removeAll()
    }

    func undo() {
        guard let targetSnapshot = undoStack.popLast() else { return }

        let current = currentSnapshot()
        if redoStack.last != current {
            redoStack.append(current)
            if redoStack.count > Self.maxUndoDepth {
                redoStack.removeFirst(redoStack.count - Self.maxUndoDepth)
            }
        }

        applySnapshot(targetSnapshot)
    }

    func redo() {
        guard let targetSnapshot = redoStack.popLast() else { return }

        let current = currentSnapshot()
        if undoStack.last != current {
            undoStack.append(current)
            if undoStack.count > Self.maxUndoDepth {
                undoStack.removeFirst(undoStack.count - Self.maxUndoDepth)
            }
        }

        applySnapshot(targetSnapshot)
    }

    private func applySnapshot(_ snapshot: UnitConverterSnapshot) {
        performBatchUpdate {
            selectedCategory = snapshot.category
            digitalStorageMode = snapshot.digitalStorageMode

            let units = currentUnits
            if units.indices.contains(snapshot.fromUnitIndex) {
                fromUnitIndex = snapshot.fromUnitIndex
            } else {
                fromUnitIndex = 0
            }

            if units.indices.contains(snapshot.toUnitIndex) {
                toUnitIndex = snapshot.toUnitIndex
            } else {
                toUnitIndex = units.count > 1 ? 1 : 0
            }

            fromValueString = snapshot.fromValueString
            decimalPrecision = max(0, snapshot.decimalPrecision)
        }

        convertFromSource()
        syncPreferencesFromCurrentState()
    }

    // MARK: - Conversion Core

    func resetUnits() {
        performBatchUpdate {
            fromUnitIndex = 0
            toUnitIndex = currentUnits.count > 1 ? 1 : 0
            fromValueString = "1"
        }
        convertFromSource()
    }

    private func sanitizeValue(_ string: String) -> Double? {
        sanitizeValue(string, for: fromUnit)
    }

    private func sanitizeValue(_ string: String, for unit: NamedDimension) -> Double? {
        if selectedCategory == .length && unit.symbol == "ft" {
            let normalized = string
                .replacingOccurrences(of: "\u{2019}", with: "'")
                .replacingOccurrences(of: "\u{2018}", with: "'")
                .replacingOccurrences(of: "\u{2032}", with: "'")
                .replacingOccurrences(of: "\u{201D}", with: "\"")
                .replacingOccurrences(of: "\u{201C}", with: "\"")
                .replacingOccurrences(of: "\u{2033}", with: "\"")
            if let feetValue = UnitExpressionParser.parseFeetAndInches(normalized) {
                return feetValue
            }
        }
        return UnitExpressionParser.parseValue(string)
    }

    func convertFromSource() {
        updateAllConversions()
        guard let value = sanitizeValue(fromValueString, for: fromUnit) else {
            isUpdatingTarget = true; toValueString = ""; isUpdatingTarget = false
            return
        }
        let result = UnitConversionService.shared.convert(
            value: value,
            from: fromUnit,
            to: toUnit,
            typographyBasePx: typographyBasePx
        )
        isUpdatingTarget = true; toValueString = formatValue(result); isUpdatingTarget = false
    }

    func convertFromTarget() {
        guard let value = sanitizeValue(toValueString, for: toUnit) else {
            isUpdatingSource = true; fromValueString = ""; isUpdatingSource = false
            return
        }
        let result = UnitConversionService.shared.convert(
            value: value,
            from: toUnit,
            to: fromUnit,
            typographyBasePx: typographyBasePx
        )
        isUpdatingSource = true; fromValueString = formatValue(result); isUpdatingSource = false
        updateAllConversions()
    }

    func updateAllConversions() {
        guard let value = sanitizeValue(fromValueString, for: fromUnit) else {
            allConversions = []
            return
        }
        allConversions = currentUnits.map { namedUnit in
            let result = UnitConversionService.shared.convert(
                value: value,
                from: fromUnit,
                to: namedUnit,
                typographyBasePx: typographyBasePx
            )
            return ConvertedValue(name: namedUnit.name, value: formatValue(result))
        }
    }

    func formatValue(_ value: Double) -> String {
        UnitConversionService.shared.formatValue(value, decimalPrecision: decimalPrecision)
    }

    // MARK: - Smart Query & Cross-Category Search

    @discardableResult
    func applySmartQuery(_ query: String? = nil) -> Bool {
        let queryText = query ?? smartQueryText
        guard let match = UnitQueryParser.shared.parse(
            queryText,
            preferredStorageMode: digitalStorageMode,
            typographyBasePx: typographyBasePx
        ) else {
            return false
        }

        let preChangeSnapshot = currentSnapshot()

        performBatchUpdate {
            if selectedCategory != match.category {
                selectedCategory = match.category
                applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: false)
            }

            if match.category == .digitalStorage, digitalStorageMode != match.storageMode {
                digitalStorageMode = match.storageMode
                fromUnitIndex = 0
                toUnitIndex = currentUnits.count > 1 ? 1 : 0
            }

            let units = currentUnits
            if let fromIndex = units.firstIndex(where: { $0.id == match.fromUnit.id })
                ?? selectedCategory.unitIndex(matchingStoredName: match.fromUnit.name, mode: digitalStorageMode) {
                fromUnitIndex = fromIndex
            }

            if let target = match.toUnit {
                if let toIndex = units.firstIndex(where: { $0.id == target.id })
                    ?? selectedCategory.unitIndex(matchingStoredName: target.name, mode: digitalStorageMode) {
                    toUnitIndex = toIndex
                }
            } else if toUnitIndex == fromUnitIndex, units.count > 1 {
                toUnitIndex = (fromUnitIndex == 0) ? 1 : 0
            }

            fromValueString = formatSmartQueryInputValue(for: match)
        }

        if currentSnapshot() != preChangeSnapshot {
            recordUndoSnapshot(preChangeSnapshot)
        }

        convertFromSource()
        syncPreferencesFromCurrentState()
        return true
    }

    func selectSearchResult(_ result: UnitSearchResult) {
        let preChangeSnapshot = currentSnapshot()

        performBatchUpdate {
            if selectedCategory != result.category {
                selectedCategory = result.category
                applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: true)
            }

            if result.category == .digitalStorage, digitalStorageMode != result.storageMode {
                digitalStorageMode = result.storageMode
                fromUnitIndex = 0
                toUnitIndex = currentUnits.count > 1 ? 1 : 0
            }

            let units = currentUnits
            if let index = units.firstIndex(where: { $0.id == result.unit.id })
                ?? selectedCategory.unitIndex(matchingStoredName: result.unit.name, mode: digitalStorageMode) {
                fromUnitIndex = index
                if toUnitIndex == fromUnitIndex, units.count > 1 {
                    toUnitIndex = (fromUnitIndex == 0) ? 1 : 0
                }
            }
        }

        if currentSnapshot() != preChangeSnapshot {
            recordUndoSnapshot(preChangeSnapshot)
        }

        convertFromSource()
        syncPreferencesFromCurrentState()
    }

    func clearSmartQuery() {
        smartQueryText = ""
    }

    private func formatSmartQueryInputValue(for match: UnitQueryMatch) -> String {
        let rawExpression = match.rawValueExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        if UnitExpressionParser.isExpression(rawExpression),
           let evaluated = sanitizeValue(rawExpression),
           evaluated.isFinite {
            let tolerance = max(1e-12, abs(match.value) * 1e-12)
            if abs(evaluated - match.value) <= tolerance {
                return rawExpression
            }
        }

        let normalized = match.value == 0.0 ? 0.0 : match.value
        if normalized.truncatingRemainder(dividingBy: 1.0) == 0.0,
           abs(normalized) <= 9_007_199_254_740_992.0 {
            return String(Int64(normalized))
        }

        let formatted = String(normalized)
        if formatted.hasSuffix(".0") {
            return String(formatted.dropLast(2))
        }
        return formatted
    }

    // MARK: - History Record & Selection Helpers

    func makeRecord() -> ConversionRecord? {
        guard !fromValueString.isEmpty, !toValueString.isEmpty else { return nil }
        guard let value = sanitizeValue(fromValueString, for: fromUnit),
              value.isFinite else { return nil }
        return ConversionRecord(
            category: selectedCategory.rawValue,
            fromValue: fromValueString,
            fromUnit: fromUnit.name,
            toValue: toValueString,
            toUnit: toUnit.name,
            timestamp: Date(),
            fromUnitID: fromUnit.id,
            toUnitID: toUnit.id,
            storageModeRawValue: selectedCategory == .digitalStorage ? digitalStorageMode.rawValue : nil
        )
    }

    func loadFromHistory(_ record: ConversionRecord) {
        let preChangeSnapshot = currentSnapshot()

        performBatchUpdate {
            if let category = ConversionCategory(rawValue: record.category) {
                selectedCategory = category
            }

            if let rawMode = record.storageModeRawValue,
               let mode = DigitalStorageMode(rawValue: rawMode) {
                digitalStorageMode = mode
            }

            let units = currentUnits
            if let fromID = record.fromUnitID,
               let fromIndex = units.firstIndex(where: { $0.id == fromID }) {
                fromUnitIndex = fromIndex
            } else if let fromIndex = selectedCategory.unitIndex(
                matchingStoredName: record.fromUnit,
                mode: digitalStorageMode
            ) {
                fromUnitIndex = fromIndex
            } else {
                fromUnitIndex = 0
            }

            if let toID = record.toUnitID,
               let toIndex = units.firstIndex(where: { $0.id == toID }) {
                toUnitIndex = toIndex
            } else if let toIndex = selectedCategory.unitIndex(
                matchingStoredName: record.toUnit,
                mode: digitalStorageMode
            ) {
                toUnitIndex = toIndex
            } else {
                toUnitIndex = units.count > 1 ? 1 : 0
            }

            fromValueString = record.fromValue
        }

        if currentSnapshot() != preChangeSnapshot {
            recordUndoSnapshot(preChangeSnapshot)
        }

        convertFromSource()
        syncPreferencesFromCurrentState()
    }

    func toggleHistorySelection(_ id: UUID) {
        if selectedHistoryIDs.contains(id) { selectedHistoryIDs.remove(id) }
        else { selectedHistoryIDs.insert(id) }
    }

    func selectAllHistory(_ allIDs: [ConversionRecord]) { selectedHistoryIDs = Set(allIDs.map { $0.id }) }
    func deselectAllHistory() { selectedHistoryIDs.removeAll() }

    func deleteSelectedHistory(from history: inout [ConversionRecord]) {
        history.removeAll { selectedHistoryIDs.contains($0.id) }
        selectedHistoryIDs.removeAll()
        if history.isEmpty { isEditingHistory = false }
    }
}

struct ConvertedValue: Identifiable, Sendable {
    var id: String { name }
    let name: String
    let value: String
}
