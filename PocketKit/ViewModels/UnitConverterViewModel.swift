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
    enum ActiveInputSide: Equatable, Sendable {
        case source
        case target
    }

    static let maxUndoDepth: Int = 50
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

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
                decimalPrecision: decimalPrecision,
                typographyBasePx: typographyBasePx,
                toValueString: toValueString,
                activeInputSideIsTarget: activeInputSide == .target
            )
            recordUndoSnapshot(previousSnapshot)

            performBatchUpdate {
                applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: true)
            }

            preferences.lastSelectedCategoryRawValue = selectedCategory.rawValue
            if selectedCategory == .digitalStorage {
                preferences.digitalStorageModeRawValue = digitalStorageMode.rawValue
            }
            persistPreferencesIfNeeded()
        }
    }

    private var categoryFilters: [ConversionCategory: String] = [:]

    var searchText: String {
        get { categoryFilters[selectedCategory] ?? "" }
        set { categoryFilters[selectedCategory] = newValue }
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
                decimalPrecision: decimalPrecision,
                typographyBasePx: typographyBasePx,
                toValueString: toValueString,
                activeInputSideIsTarget: activeInputSide == .target
            )
            recordUndoSnapshot(previousSnapshot)

            if activeInputSide == .target {
                recordCurrentCategoryUnitPreference()
                convertFromTarget()
                return
            }

            let units = currentUnits
            if selectedCategory == .length,
               units.indices.contains(oldValue),
               units[oldValue].symbol == "ft",
               let normalized = normalizedValueIfLeavingFeetInches(
                   fromValueString,
                   newCategory: selectedCategory,
                   newFromUnit: fromUnit
               ) {
                performBatchUpdate {
                    fromValueString = normalized
                }
            }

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
                decimalPrecision: decimalPrecision,
                typographyBasePx: typographyBasePx,
                toValueString: toValueString,
                activeInputSideIsTarget: activeInputSide == .target
            )
            recordUndoSnapshot(previousSnapshot)

            if activeInputSide == .target {
                let units = currentUnits
                if selectedCategory == .length,
                   units.indices.contains(oldValue),
                   units[oldValue].symbol == "ft",
                   let normalized = normalizedValueIfLeavingFeetInches(
                       toValueString,
                       newCategory: selectedCategory,
                       newFromUnit: toUnit
                   ) {
                    performBatchUpdate {
                        toValueString = normalized
                    }
                }
                recordCurrentCategoryUnitPreference()
                convertFromTarget()
                return
            }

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
                decimalPrecision: decimalPrecision,
                typographyBasePx: typographyBasePx,
                toValueString: toValueString,
                activeInputSideIsTarget: activeInputSide == .target
            )
            recordUndoSnapshot(previousSnapshot)

            let oldUnits = selectedCategory.crossStandardUnits(primaryMode: oldValue)
            let previousFromID = oldUnits.indices.contains(fromUnitIndex) ? oldUnits[fromUnitIndex].id : nil
            let previousToID = oldUnits.indices.contains(toUnitIndex) ? oldUnits[toUnitIndex].id : nil

            performBatchUpdate {
                if selectedCategory == .digitalStorage {
                    let newUnits = currentUnits
                    fromUnitIndex = previousFromID.flatMap { id in
                        newUnits.firstIndex(where: { $0.id == id })
                    } ?? 0
                    toUnitIndex = previousToID.flatMap { id in
                        newUnits.firstIndex(where: { $0.id == id })
                    } ?? (newUnits.count > 1 ? 1 : 0)
                }
            }

            if selectedCategory == .digitalStorage {
                recomputeActiveConversion()
            }

            preferences.digitalStorageModeRawValue = digitalStorageMode.rawValue
            if selectedCategory == .digitalStorage {
                preferences.categoryUnits[ConversionCategory.digitalStorage.rawValue] = CategoryUnitPreference(
                    fromUnitID: fromUnit.id,
                    toUnitID: toUnit.id,
                    storageModeRawValue: digitalStorageMode.rawValue
                )
            }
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
                        decimalPrecision: max(0, originalOldValue),
                        typographyBasePx: typographyBasePx,
                        toValueString: toValueString,
                        activeInputSideIsTarget: activeInputSide == .target
                    )
                    recordUndoSnapshot(previousSnapshot)
                    preferences.decimalPrecision = decimalPrecision
                    persistPreferencesIfNeeded()
                    recomputeActiveConversion()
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
                decimalPrecision: oldValue,
                typographyBasePx: typographyBasePx,
                toValueString: toValueString,
                activeInputSideIsTarget: activeInputSide == .target
            )
            recordUndoSnapshot(previousSnapshot)

            preferences.decimalPrecision = decimalPrecision
            persistPreferencesIfNeeded()
            recomputeActiveConversion()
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
                    let safeOldValue: Double = originalOldValue.isFinite ? max(1.0, originalOldValue) : 16.0
                    let previousSnapshot = UnitConverterSnapshot(
                        category: selectedCategory,
                        digitalStorageMode: digitalStorageMode,
                        fromUnitIndex: fromUnitIndex,
                        toUnitIndex: toUnitIndex,
                        fromValueString: fromValueString,
                        decimalPrecision: decimalPrecision,
                        typographyBasePx: safeOldValue,
                        toValueString: toValueString,
                        activeInputSideIsTarget: activeInputSide == .target
                    )
                    recordUndoSnapshot(previousSnapshot)
                    preferences.typographyBasePx = typographyBasePx
                    persistPreferencesIfNeeded()
                    recomputeActiveConversion()
                }
                return
            }
            guard !isApplyingBatchState else { return }
            guard typographyBasePx != oldValue else { return }

            let previousSnapshot = UnitConverterSnapshot(
                category: selectedCategory,
                digitalStorageMode: digitalStorageMode,
                fromUnitIndex: fromUnitIndex,
                toUnitIndex: toUnitIndex,
                fromValueString: fromValueString,
                decimalPrecision: decimalPrecision,
                typographyBasePx: oldValue,
                toValueString: toValueString,
                activeInputSideIsTarget: activeInputSide == .target
            )
            recordUndoSnapshot(previousSnapshot)

            preferences.typographyBasePx = typographyBasePx
            persistPreferencesIfNeeded()
            recomputeActiveConversion()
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

    // Active Input Side & Exact Unrounded State
    private(set) var activeInputSide: ActiveInputSide = .source
    private var exactSourceValue: Double? = 1.0
    private var exactTargetValue: Double? = nil

    @ObservationIgnored
    var isApplyingBatchState: Bool = false

    @ObservationIgnored
    nonisolated(unsafe) private var historyChangeObserver: NSObjectProtocol?

    @ObservationIgnored
    nonisolated(unsafe) private var favoritesChangeObserver: NSObjectProtocol?

    @ObservationIgnored
    nonisolated(unsafe) private var preferencesChangeObserver: NSObjectProtocol?

    private var isUpdatingSource: Bool = false
    private var isUpdatingTarget: Bool = false

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var currentUnits: [NamedDimension] {
        selectedCategory.crossStandardUnits(primaryMode: digitalStorageMode)
    }

    var fromUnit: NamedDimension {
        guard fromUnitIndex >= 0, fromUnitIndex < currentUnits.count else { return currentUnits[0] }
        return currentUnits[fromUnitIndex]
    }

    var toUnit: NamedDimension {
        guard toUnitIndex >= 0, toUnitIndex < currentUnits.count else { return currentUnits[min(1, currentUnits.count - 1)] }
        return currentUnits[toUnitIndex]
    }

    private var effectiveSourceValue: Double? {
        if activeInputSide == .target {
            return exactSourceValue
        }
        return sanitizeValue(fromValueString, for: fromUnit)
    }

    var isBelowAbsoluteZero: Bool {
        guard let value = effectiveSourceValue else { return false }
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
        guard let value = effectiveSourceValue else { return nil }
        return UnitFormulaAndCompoundService.shared.compoundReadout(
            value: value,
            unit: fromUnit,
            category: selectedCategory
        )
    }

    var isExpressionInput: Bool {
        activeInputSide == .target
            ? UnitExpressionParser.isExpression(toValueString)
            : UnitExpressionParser.isExpression(fromValueString)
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
            observeExternalStorageChanges()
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
        if let observer = favoritesChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = preferencesChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func observeExternalStorageChanges() {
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

        favoritesChangeObserver = NotificationCenter.default.addObserver(
            forName: HistoryStorageService.favoritesDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard notification.userInfo?[HistoryStorageService.storePathUserInfoKey] as? String == expectedStorePath else {
                return
            }
            MainActor.assumeIsolated {
                self?.reloadFavoritesFromStorage()
            }
        }

        preferencesChangeObserver = NotificationCenter.default.addObserver(
            forName: HistoryStorageService.preferencesDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard notification.userInfo?[HistoryStorageService.storePathUserInfoKey] as? String == expectedStorePath else {
                return
            }
            MainActor.assumeIsolated {
                self?.reloadPreferencesFromStorage()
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

    func reloadFavoritesFromStorage() {
        let diskFavorites = storage.loadFavorites()
        if pinnedPairs != diskFavorites {
            pinnedPairs = diskFavorites
        }
    }

    func reloadPreferencesFromStorage() {
        let diskPreferences = storage.loadPreferences()
        let nextPrecision = max(0, diskPreferences.decimalPrecision)
        let nextBasePx = diskPreferences.typographyBasePx.isFinite
            ? max(1.0, diskPreferences.typographyBasePx)
            : 16.0
        let nextStorageMode = DigitalStorageMode(rawValue: diskPreferences.digitalStorageModeRawValue) ?? digitalStorageMode

        let precisionChanged = decimalPrecision != nextPrecision
        let basePxChanged = typographyBasePx != nextBasePx
        let storageModeChanged = digitalStorageMode != nextStorageMode

        guard preferences != diskPreferences || precisionChanged || basePxChanged || storageModeChanged else {
            return
        }

        performBatchUpdate {
            preferences = diskPreferences
            if precisionChanged {
                decimalPrecision = nextPrecision
            }
            if basePxChanged {
                typographyBasePx = nextBasePx
            }
            if storageModeChanged {
                let oldUnits = selectedCategory == .digitalStorage ? currentUnits : []
                let previousFromID = oldUnits.indices.contains(fromUnitIndex) ? oldUnits[fromUnitIndex].id : nil
                let previousToID = oldUnits.indices.contains(toUnitIndex) ? oldUnits[toUnitIndex].id : nil

                digitalStorageMode = nextStorageMode

                if selectedCategory == .digitalStorage {
                    let newUnits = currentUnits
                    fromUnitIndex = previousFromID.flatMap { id in
                        newUnits.firstIndex(where: { $0.id == id })
                    } ?? 0
                    toUnitIndex = previousToID.flatMap { id in
                        newUnits.firstIndex(where: { $0.id == id })
                    } ?? (newUnits.count > 1 ? 1 : 0)
                }
            }
        }

        if precisionChanged || basePxChanged || (storageModeChanged && selectedCategory == .digitalStorage) {
            recomputeActiveConversion()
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

            applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: true, recompute: false)
        }
        convertFromSource()
    }

    func applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: Bool, recompute: Bool = true) {
        performBatchUpdate {
            if selectedCategory == .digitalStorage,
               let savedPreference = preferences.categoryUnits[selectedCategory.rawValue],
               let rawMode = savedPreference.storageModeRawValue,
               let savedMode = DigitalStorageMode(rawValue: rawMode) {
                digitalStorageMode = savedMode
            }

            let units = currentUnits
            if let savedPreference = preferences.categoryUnits[selectedCategory.rawValue],
               let savedFromIndex = units.firstIndex(where: { $0.id == savedPreference.fromUnitID })
                   ?? selectedCategory.unitIndex(
                       matchingStoredName: savedPreference.fromUnitID,
                       mode: digitalStorageMode,
                       includeCrossStandard: true
                   ),
               let savedToIndex = units.firstIndex(where: { $0.id == savedPreference.toUnitID })
                   ?? selectedCategory.unitIndex(
                       matchingStoredName: savedPreference.toUnitID,
                       mode: digitalStorageMode,
                       includeCrossStandard: true
                   ) {
                fromUnitIndex = savedFromIndex
                toUnitIndex = savedToIndex
            } else {
                fromUnitIndex = 0
                toUnitIndex = units.count > 1 ? 1 : 0
            }

            if resetInputValue {
                fromValueString = "1"
            }
        }
        if recompute {
            convertFromSource()
        }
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

    // MARK: - Unit Swapping, Compare Actions & Undo / Redo

    func swapUnits() {
        guard fromUnitIndex != toUnitIndex else { return }

        recordUndoSnapshot(currentSnapshot())

        let wasTargetSide = (activeInputSide == .target)
        let exactSrcForTargetSwap = exactSourceValue
        let wasLengthFeetSource = (selectedCategory == .length && fromUnit.symbol == "ft")

        performBatchUpdate {
            if wasTargetSide, let exactSrc = exactSrcForTargetSwap, exactSrc.isFinite {
                fromValueString = formatEditableNumericValue(exactSrc)
            }

            let previousFromIndex = fromUnitIndex
            fromUnitIndex = toUnitIndex
            toUnitIndex = previousFromIndex

            if !wasTargetSide, wasLengthFeetSource,
               let normalized = normalizedValueIfLeavingFeetInches(
                   fromValueString,
                   newCategory: selectedCategory,
                   newFromUnit: fromUnit
               ) {
                fromValueString = normalized
            }
        }

        activeInputSide = .source
        convertFromSource()
        recordCurrentCategoryUnitPreference()
    }

    func clearSourceToZero() {
        guard fromValueString != "0" || activeInputSide == .target else { return }
        recordUndoSnapshot(currentSnapshot())
        performBatchUpdate {
            activeInputSide = .source
            fromValueString = "0"
        }
        convertFromSource()
    }

    func resetActiveInputSideToSource() {
        activeInputSide = .source
    }

    func normalizedValueIfLeavingFeetInches(
        _ text: String,
        newCategory: ConversionCategory,
        newFromUnit: NamedDimension
    ) -> String? {
        guard newCategory != .length || newFromUnit.symbol != "ft" else {
            return nil
        }
        if let feetValue = parsedFeetInchesValue(from: text) {
            return formatEditableNumericValue(feetValue)
        }

        let feetInchesQuotes: Set<Character> = [
            "'", "\"", "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "\u{2032}", "\u{2033}"
        ]
        guard text.contains(where: { feetInchesQuotes.contains($0) }) else {
            return nil
        }

        let stripped = String(text.filter { !feetInchesQuotes.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = UnitExpressionParser.parseValue(stripped), value.isFinite {
            return formatEditableNumericValue(value)
        }
        return stripped
    }

    func setSourceFromCompare(unitIndex: Int) {
        guard currentUnits.indices.contains(unitIndex),
              unitIndex != fromUnitIndex,
              let currentSource = effectiveSourceValue,
              currentSource.isFinite else {
            return
        }

        let converted = UnitConversionService.shared.convert(
            value: currentSource,
            from: fromUnit,
            to: currentUnits[unitIndex],
            typographyBasePx: typographyBasePx
        )
        guard converted.isFinite else { return }

        recordUndoSnapshot(currentSnapshot())

        performBatchUpdate {
            fromUnitIndex = unitIndex
            fromValueString = formatEditableNumericValue(converted)
        }

        activeInputSide = .source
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
            decimalPrecision: decimalPrecision,
            typographyBasePx: typographyBasePx,
            toValueString: toValueString,
            activeInputSideIsTarget: activeInputSide == .target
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
            toValueString = snapshot.toValueString
            activeInputSide = snapshot.activeInputSideIsTarget ? .target : .source
            decimalPrecision = max(0, snapshot.decimalPrecision)
            typographyBasePx = snapshot.typographyBasePx.isFinite
                ? max(1.0, snapshot.typographyBasePx)
                : 16.0
        }

        recomputeActiveConversion()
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

    private func parsedFeetInchesValue(from text: String) -> Double? {
        let normalized = text
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2032}", with: "'")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{2033}", with: "\"")
        return UnitExpressionParser.parseFeetAndInches(normalized)
    }

    private func formatEditableNumericValue(_ rawValue: Double) -> String {
        guard rawValue.isFinite else { return "" }

        let cleaned = UnitConversionService.shared.cleanFloatingPointNoise(rawValue)
        let value = (cleaned == 0.0) ? 0.0 : cleaned

        if abs(value) >= 1e12 || (abs(value) > 0 && abs(value) < 1e-6) {
            let raw = String(format: "%.8e", locale: Self.posixLocale, value).lowercased()
            guard let eIndex = raw.firstIndex(of: "e") else { return raw }
            var mantissa = String(raw[..<eIndex])
            let exponent = raw[raw.index(after: eIndex)...]
            if mantissa.contains(".") {
                while mantissa.hasSuffix("0") {
                    mantissa.removeLast()
                }
                if mantissa.hasSuffix(".") {
                    mantissa.removeLast()
                }
            }
            return "\(mantissa)e\(exponent)"
        }

        let formatter = NumberFormatter()
        formatter.locale = Self.posixLocale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.decimalSeparator = "."
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 8

        let formatted = formatter.string(from: NSNumber(value: value)) ?? String(value)
        if formatted.hasSuffix(".0") {
            return String(formatted.dropLast(2))
        }
        return formatted
    }

    private func sanitizeValue(_ string: String) -> Double? {
        sanitizeValue(string, for: fromUnit)
    }

    private func sanitizeValue(_ string: String, for unit: NamedDimension) -> Double? {
        if selectedCategory == .length && unit.symbol == "ft",
           let feetValue = parsedFeetInchesValue(from: string) {
            return feetValue
        }
        return UnitExpressionParser.parseValue(string)
    }

    private func recomputeActiveConversion() {
        if activeInputSide == .target {
            convertFromTarget()
        } else {
            convertFromSource()
        }
    }

    func convertFromSource() {
        activeInputSide = .source
        guard let value = sanitizeValue(fromValueString, for: fromUnit) else {
            exactSourceValue = nil
            exactTargetValue = nil
            isUpdatingTarget = true; toValueString = ""; isUpdatingTarget = false
            updateAllConversions()
            return
        }
        exactSourceValue = value
        let result = UnitConversionService.shared.convert(
            value: value,
            from: fromUnit,
            to: toUnit,
            typographyBasePx: typographyBasePx
        )
        exactTargetValue = result
        isUpdatingTarget = true; toValueString = formatValue(result); isUpdatingTarget = false
        updateAllConversions()
    }

    func convertFromTarget() {
        activeInputSide = .target
        guard let targetVal = sanitizeValue(toValueString, for: toUnit) else {
            exactSourceValue = nil
            exactTargetValue = nil
            isUpdatingSource = true; fromValueString = ""; isUpdatingSource = false
            allConversions = []
            return
        }
        let sourceVal = UnitConversionService.shared.convert(
            value: targetVal,
            from: toUnit,
            to: fromUnit,
            typographyBasePx: typographyBasePx
        )
        exactTargetValue = targetVal
        exactSourceValue = sourceVal
        isUpdatingSource = true; fromValueString = formatValue(sourceVal); isUpdatingSource = false
        updateAllConversions()
    }

    func updateAllConversions() {
        guard let value = effectiveSourceValue else {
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
            return ConvertedValue(unitID: namedUnit.id, name: namedUnit.name, value: formatValue(result))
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
                applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: false, recompute: false)
            }

            if match.category == .digitalStorage, digitalStorageMode != match.storageMode {
                digitalStorageMode = match.storageMode
                fromUnitIndex = 0
                toUnitIndex = currentUnits.count > 1 ? 1 : 0
            }

            let units = currentUnits
            if let fromIndex = units.firstIndex(where: { $0.id == match.fromUnit.id })
                ?? selectedCategory.unitIndex(
                    matchingStoredName: match.fromUnit.name,
                    mode: digitalStorageMode,
                    includeCrossStandard: true
                ) {
                fromUnitIndex = fromIndex
            }

            if let target = match.toUnit {
                if let toIndex = units.firstIndex(where: { $0.id == target.id })
                    ?? selectedCategory.unitIndex(
                        matchingStoredName: target.name,
                        mode: digitalStorageMode,
                        includeCrossStandard: true
                    ) {
                    toUnitIndex = toIndex
                }
            } else if toUnitIndex == fromUnitIndex, units.count > 1 {
                toUnitIndex = (fromUnitIndex == 0) ? 1 : 0
            }

            fromValueString = formatSmartQueryInputValue(for: match)
            resetActiveInputSideToSource()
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
        let wasLengthFeetSource = (selectedCategory == .length && fromUnit.symbol == "ft")

        performBatchUpdate {
            if selectedCategory != result.category {
                selectedCategory = result.category
                applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: true, recompute: false)
            }

            if result.category == .digitalStorage, digitalStorageMode != result.storageMode {
                digitalStorageMode = result.storageMode
                fromUnitIndex = 0
                toUnitIndex = currentUnits.count > 1 ? 1 : 0
            }

            let units = currentUnits
            if let index = units.firstIndex(where: { $0.id == result.unit.id })
                ?? selectedCategory.unitIndex(
                    matchingStoredName: result.unit.name,
                    mode: digitalStorageMode,
                    includeCrossStandard: true
                ) {
                fromUnitIndex = index
                if toUnitIndex == fromUnitIndex, units.count > 1 {
                    toUnitIndex = (fromUnitIndex == 0) ? 1 : 0
                }
            }

            if wasLengthFeetSource,
               let normalized = normalizedValueIfLeavingFeetInches(
                   fromValueString,
                   newCategory: selectedCategory,
                   newFromUnit: fromUnit
               ) {
                fromValueString = normalized
            }

            resetActiveInputSideToSource()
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
                if match.category == .length && match.fromUnit.symbol == "ft",
                   rawExpression.contains(where: \.isLetter),
                   let canonicalQuote = UnitExpressionParser.canonicalFeetAndInchesQuoteString(rawExpression) {
                    return canonicalQuote
                }
                return rawExpression
            }
        }

        let normalized = match.value == 0.0 ? 0.0 : match.value
        if normalized.truncatingRemainder(dividingBy: 1.0) == 0.0,
           abs(normalized) <= 9_007_199_254_740_992.0 {
            return String(Int64(normalized))
        }

        return formatEditableNumericValue(match.value)
    }

    // MARK: - History Record & Selection Helpers

    func makeRecord() -> ConversionRecord? {
        let trimmedFrom = fromValueString.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTo = toValueString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFrom.isEmpty, !trimmedTo.isEmpty else { return nil }
        if activeInputSide == .target {
            guard let exactTarget = sanitizeValue(trimmedTo, for: toUnit),
                  exactTarget.isFinite else { return nil }
            return ConversionRecord(
                category: selectedCategory.rawValue,
                fromValue: trimmedTo,
                fromUnit: toUnit.name,
                toValue: trimmedFrom,
                toUnit: fromUnit.name,
                timestamp: Date(),
                fromUnitID: toUnit.id,
                toUnitID: fromUnit.id,
                storageModeRawValue: selectedCategory == .digitalStorage ? digitalStorageMode.rawValue : nil
            )
        }

        guard let value = sanitizeValue(trimmedFrom, for: fromUnit),
              value.isFinite else { return nil }
        return ConversionRecord(
            category: selectedCategory.rawValue,
            fromValue: trimmedFrom,
            fromUnit: fromUnit.name,
            toValue: trimmedTo,
            toUnit: toUnit.name,
            timestamp: Date(),
            fromUnitID: fromUnit.id,
            toUnitID: toUnit.id,
            storageModeRawValue: selectedCategory == .digitalStorage ? digitalStorageMode.rawValue : nil
        )
    }

    func loadFromHistory(_ record: ConversionRecord) {
        guard let category = ConversionCategory(rawValue: record.category) else { return }

        let preChangeSnapshot = currentSnapshot()

        performBatchUpdate {
            selectedCategory = category

            if selectedCategory == .digitalStorage,
               let rawMode = record.storageModeRawValue,
               let mode = DigitalStorageMode(rawValue: rawMode) {
                digitalStorageMode = mode
            }

            let units = currentUnits
            if let fromID = record.fromUnitID,
               let fromIndex = units.firstIndex(where: { $0.id == fromID }) {
                fromUnitIndex = fromIndex
            } else if let fromIndex = selectedCategory.unitIndex(
                matchingStoredName: record.fromUnit,
                mode: digitalStorageMode,
                includeCrossStandard: true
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
                mode: digitalStorageMode,
                includeCrossStandard: true
            ) {
                toUnitIndex = toIndex
            } else {
                toUnitIndex = units.count > 1 ? 1 : 0
            }

            if selectedCategory == .length && fromUnit.symbol == "ft",
               record.fromValue.contains(where: \.isLetter),
               let canonicalQuote = UnitExpressionParser.canonicalFeetAndInchesQuoteString(record.fromValue) {
                fromValueString = canonicalQuote
            } else {
                fromValueString = record.fromValue
            }

            resetActiveInputSideToSource()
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
    var id: String { unitID ?? name }
    let unitID: String?
    let name: String
    let value: String

    nonisolated init(unitID: String? = nil, name: String, value: String) {
        self.unitID = unitID
        self.name = name
        self.value = value
    }
}
