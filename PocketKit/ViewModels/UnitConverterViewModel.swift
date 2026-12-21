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
    var selectedCategory: ConversionCategory = .length {
        didSet { resetUnits() }
    }

    private var categoryFilters: [ConversionCategory: String] = [:]

    var searchText: String {
        get { categoryFilters[selectedCategory] ?? "" }
        set { categoryFilters[selectedCategory] = newValue; updateAllConversions() }
    }

    var fromUnitIndex: Int = 0 {
        didSet { convertFromSource() }
    }

    var toUnitIndex: Int = 1 {
        didSet { convertFromSource() }
    }

    var fromValueString: String = "1" {
        didSet {
            if isUpdatingSource || isUpdatingTarget { return }
            convertFromSource()
        }
    }

    var toValueString: String = "" {
        didSet {
            if isUpdatingSource || isUpdatingTarget { return }
            convertFromTarget()
        }
    }

    var allConversions: [ConvertedValue] = []

    var digitalStorageMode: DigitalStorageMode = .siDecimal {
        didSet { resetUnits() }
    }

    var decimalPrecision: Int = 2 {
        didSet { updateAllConversions() }
    }

    // New History State
    var isEditingHistory: Bool = false
    var selectedHistoryIDs: Set<UUID> = []

    // Smart Query & Cross-Category Search State
    var smartQueryText: String = ""

    private var isUpdatingSource: Bool = false
    private var isUpdatingTarget: Bool = false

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
        guard let value = sanitizeValue(fromValueString) else { return false }
        return UnitConversionService.shared.isBelowAbsoluteZero(value: value, unit: fromUnit)
    }

    var activeFormula: UnitFormulaInfo {
        UnitFormulaAndCompoundService.shared.formula(from: fromUnit, to: toUnit)
    }

    var activeCompoundReadout: CompoundMeasurement? {
        guard let value = sanitizeValue(fromValueString) else { return nil }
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
            preferredStorageMode: digitalStorageMode
        )
    }

    var crossCategorySearchResults: [UnitSearchResult] {
        UnitQueryParser.shared.searchUnits(
            matching: smartQueryText,
            preferredStorageMode: digitalStorageMode,
            limit: 12
        )
    }

    init() { resetUnits() }

    func resetUnits() {
        fromUnitIndex = 0
        toUnitIndex = currentUnits.count > 1 ? 1 : 0
        fromValueString = "1"
        convertFromSource()
    }

    private func sanitizeValue(_ string: String) -> Double? {
        UnitExpressionParser.parseValue(string)
    }

    func convertFromSource() {
        updateAllConversions()
        guard let value = sanitizeValue(fromValueString) else {
            isUpdatingTarget = true; toValueString = ""; isUpdatingTarget = false
            return
        }
        let result = UnitConversionService.shared.convert(value: value, from: fromUnit, to: toUnit)
        isUpdatingTarget = true; toValueString = formatValue(result); isUpdatingTarget = false
    }

    func convertFromTarget() {
        guard let value = sanitizeValue(toValueString) else {
            isUpdatingSource = true; fromValueString = ""; isUpdatingSource = false
            return
        }
        let result = UnitConversionService.shared.convert(value: value, from: toUnit, to: fromUnit)
        isUpdatingSource = true; fromValueString = formatValue(result); isUpdatingSource = false
        updateAllConversions()
    }

    func updateAllConversions() {
        guard let value = sanitizeValue(fromValueString) else {
            allConversions = []
            return
        }
        allConversions = currentUnits.map { namedUnit in
            let result = UnitConversionService.shared.convert(value: value, from: fromUnit, to: namedUnit)
            return ConvertedValue(name: namedUnit.name, value: formatValue(result))
        }
    }

    func formatValue(_ value: Double) -> String {
        if value.isNaN || value.isInfinite { return "" }
        if abs(value) >= 1e12 || (abs(value) > 0 && abs(value) < pow(10.0, -Double(decimalPrecision))) {
            let formatter = NumberFormatter()
            formatter.numberStyle = .scientific
            formatter.positiveFormat = "0.00e+00"
            formatter.maximumFractionDigits = decimalPrecision
            formatter.exponentSymbol = "e"
            return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
        }
        let formatter = NumberFormatter()
        formatter.maximumFractionDigits = decimalPrecision
        formatter.minimumFractionDigits = 0
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(decimalPrecision)f", value)
    }

    // MARK: - Smart Query & Cross-Category Search

    @discardableResult
    func applySmartQuery(_ query: String? = nil) -> Bool {
        let queryText = query ?? smartQueryText
        guard let match = UnitQueryParser.shared.parse(
            queryText,
            preferredStorageMode: digitalStorageMode
        ) else {
            return false
        }

        if selectedCategory != match.category {
            selectedCategory = match.category
        }

        if match.category == .digitalStorage, digitalStorageMode != match.storageMode {
            digitalStorageMode = match.storageMode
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
        convertFromSource()
        return true
    }

    func selectSearchResult(_ result: UnitSearchResult) {
        if selectedCategory != result.category {
            selectedCategory = result.category
        }

        if result.category == .digitalStorage, digitalStorageMode != result.storageMode {
            digitalStorageMode = result.storageMode
        }

        let units = currentUnits
        if let index = units.firstIndex(where: { $0.id == result.unit.id })
            ?? selectedCategory.unitIndex(matchingStoredName: result.unit.name, mode: digitalStorageMode) {
            fromUnitIndex = index
            if toUnitIndex == fromUnitIndex, units.count > 1 {
                toUnitIndex = (fromUnitIndex == 0) ? 1 : 0
            }
        }

        convertFromSource()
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

    func makeRecord() -> ConversionRecord? {
        guard !fromValueString.isEmpty, !toValueString.isEmpty else { return nil }
        guard let value = sanitizeValue(fromValueString),
              value.isFinite else { return nil }
        return ConversionRecord(category: selectedCategory.rawValue, fromValue: fromValueString, fromUnit: fromUnit.name, toValue: toValueString, toUnit: toUnit.name, timestamp: Date())
    }

    func loadFromHistory(_ record: ConversionRecord) {
        if let category = ConversionCategory(rawValue: record.category) {
            selectedCategory = category
        }
        if let fromIndex = selectedCategory.unitIndex(matchingStoredName: record.fromUnit, mode: digitalStorageMode) {
            fromUnitIndex = fromIndex
        }
        if let toIndex = selectedCategory.unitIndex(matchingStoredName: record.toUnit, mode: digitalStorageMode) {
            toUnitIndex = toIndex
        }
        fromValueString = record.fromValue
        convertFromSource()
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
