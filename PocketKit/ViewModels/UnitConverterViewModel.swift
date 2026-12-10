//
//  UnitConverterViewModel.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import SwiftUI

@Observable
final class UnitConverterViewModel {
    var selectedCategory: UnitCategory = .length {
        didSet {
            resetUnits()
        }
    }

    var filterText: String = "" {
        didSet { updateAllConversions() }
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

    // NEW: Digital Storage Mode
    var digitalStorageMode: DigitalStorageMode = .siDecimal

    // NEW: Decimal Precision — fraction digits for displayed values.
    // Changing it re-renders all conversions from the current input.
    var decimalPrecision: Int = 2 {
        didSet { updateAllConversions() }
    }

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

    init() {
        resetUnits()
    }

    func resetUnits() {
        fromUnitIndex = 0
        toUnitIndex = currentUnits.count > 1 ? 1 : 0
        fromValueString = "1"
        convertFromSource()
    }

    func swapUnits() {
        let tempIndex = fromUnitIndex
        fromUnitIndex = toUnitIndex
        toUnitIndex = tempIndex

        // Swap values as well or recompute
        fromValueString = toValueString
        convertFromSource()
    }

    func convertFromSource() {
        updateAllConversions()

        guard let value = Double(fromValueString.replacingOccurrences(of: ",", with: ".")) else {
            isUpdatingTarget = true
            toValueString = ""
            isUpdatingTarget = false
            return
        }

        let result = UnitConversionService.shared.convert(value: value, from: fromUnit.unit, to: toUnit.unit)

        isUpdatingTarget = true
        toValueString = formatValue(result)
        isUpdatingTarget = false
    }

    func convertFromTarget() {
        guard let value = Double(toValueString.replacingOccurrences(of: ",", with: ".")) else {
            isUpdatingSource = true
            fromValueString = ""
            isUpdatingSource = false
            return
        }

        let result = UnitConversionService.shared.convert(value: value, from: toUnit.unit, to: fromUnit.unit)

        isUpdatingSource = true
        fromValueString = formatValue(result)
        isUpdatingSource = false

        updateAllConversions()
    }

    private func updateAllConversions() {
        guard let value = Double(fromValueString.replacingOccurrences(of: ",", with: ".")) else {
            allConversions = []
            return
        }

        allConversions = currentUnits.map { namedUnit in
            let result = UnitConversionService.shared.convert(value: value, from: fromUnit.unit, to: namedUnit.unit)
            return ConvertedValue(name: namedUnit.name, value: formatValue(result))
        }
    }

    private func formatValue(_ value: Double) -> String {
        if value.isNaN || value.isInfinite {
            return ""
        }
        let formatter = NumberFormatter()
        formatter.maximumFractionDigits = decimalPrecision
        formatter.minimumFractionDigits = 0
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    func makeRecord() -> ConversionRecord? {
        guard !fromValueString.isEmpty, !toValueString.isEmpty else { return nil }
        return ConversionRecord(
            category: selectedCategory.rawValue,
            fromValue: fromValueString,
            fromUnit: fromUnit.name,
            toValue: toValueString,
            toUnit: toUnit.name,
            timestamp: Date()
        )
    }

    /// Restores a saved conversion into the converter: category, source unit,
    /// and input value (which re-derives all conversions via the normal path).
    func loadFromHistory(_ record: ConversionRecord) {
        if let category = UnitCategory(rawValue: record.category) {
            selectedCategory = category
        }
        if let index = currentUnits.firstIndex(where: { $0.name == record.fromUnit }) {
            fromUnitIndex = index
        }
        fromValueString = record.fromValue
    }
}
