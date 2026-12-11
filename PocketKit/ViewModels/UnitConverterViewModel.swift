//
//  UnitConverterViewModel.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import SwiftUI
import Observation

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
            if isUpdatingTarget { return }
            convertFromSource()
        }
    }

    var toValueString: String = "" {
        didSet {
            if isUpdatingSource { return }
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

    private var isUpdatingSource: Bool = false
    private var isUpdatingTarget: Bool = false

    var currentUnits: [NamedDimension] {
        selectedCategory.units(mode: digitalStorageMode)
    }

    var fromUnit: NamedDimension {
        guard fromUnitIndex < currentUnits.count else { return currentUnits[0] }
        return currentUnits[fromUnitIndex]
    }

    var toUnit: NamedDimension {
        guard toUnitIndex < currentUnits.count else { return currentUnits[min(1, currentUnits.count - 1)] }
        return currentUnits[toUnitIndex]
    }

    var isBelowAbsoluteZero: Bool {
        guard selectedCategory == .temperature,
              let value = Double(fromValueString.replacingOccurrences(of: ",", with: ".")) else { return false }
        let kelvin = UnitConversionService.shared.convert(value: value, from: fromUnit, to: currentUnits.first(where: { $0.name.contains("Kelvin") })!)
        return kelvin < -1e-9
    }

    init() { resetUnits() }

    func resetUnits() {
        fromUnitIndex = 0
        toUnitIndex = currentUnits.count > 1 ? 1 : 0
        fromValueString = "1"
        convertFromSource()
    }

    func convertFromSource() {
        updateAllConversions()
        guard let value = Double(fromValueString.replacingOccurrences(of: ",", with: ".")) else {
            isUpdatingTarget = true; toValueString = ""; isUpdatingTarget = false
            return
        }
        let result = UnitConversionService.shared.convert(value: value, from: fromUnit, to: toUnit)
        isUpdatingTarget = true; toValueString = formatValue(result); isUpdatingTarget = false
    }

    func convertFromTarget() {
        guard let value = Double(toValueString.replacingOccurrences(of: ",", with: ".")) else {
            isUpdatingSource = true; fromValueString = ""; isUpdatingSource = false
            return
        }
        let result = UnitConversionService.shared.convert(value: value, from: toUnit, to: fromUnit)
        isUpdatingSource = true; fromValueString = formatValue(result); isUpdatingSource = false
        updateAllConversions()
    }

    func updateAllConversions() {
        guard let value = Double(fromValueString.replacingOccurrences(of: ",", with: ".")) else {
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

    func makeRecord() -> ConversionRecord? {
        guard !fromValueString.isEmpty, !toValueString.isEmpty else { return nil }
        guard let value = Double(fromValueString.replacingOccurrences(of: ",", with: ".")),
              value.isFinite else { return nil }
        return ConversionRecord(category: selectedCategory.rawValue, fromValue: fromValueString, fromUnit: fromUnit.name, toValue: toValueString, toUnit: toUnit.name, timestamp: Date())
    }

    func loadFromHistory(_ record: ConversionRecord) {
        if let category = ConversionCategory(rawValue: record.category) { selectedCategory = category }
        if let index = currentUnits.firstIndex(where: { $0.name == record.fromUnit }) { fromUnitIndex = index }
        fromValueString = record.fromValue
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

struct ConvertedValue: Identifiable {
    var id: String { name }
    let name: String
    let value: String
}
