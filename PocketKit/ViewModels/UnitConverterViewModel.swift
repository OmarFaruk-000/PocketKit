//
//  UnitConverterViewModel.swift
//  PocketKit
//

import SwiftUI

@Observable
final class UnitConverterViewModel {
    var selectedCategory: UnitCategory = .length {
        didSet {
            resetUnits()
        }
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

    private var isUpdatingSource: Bool = false
    private var isUpdatingTarget: Bool = false

    var currentUnits: [NamedDimension] {
        selectedCategory.units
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

        let sourceMeasurement = Measurement(value: value, unit: fromUnit.unit)
        let converted = sourceMeasurement.converted(to: toUnit.unit)

        isUpdatingTarget = true
        toValueString = formatValue(converted.value)
        isUpdatingTarget = false
    }

    func convertFromTarget() {
        guard let value = Double(toValueString.replacingOccurrences(of: ",", with: ".")) else {
            isUpdatingSource = true
            fromValueString = ""
            isUpdatingSource = false
            return
        }

        let targetMeasurement = Measurement(value: value, unit: toUnit.unit)
        let converted = targetMeasurement.converted(to: fromUnit.unit)

        isUpdatingSource = true
        fromValueString = formatValue(converted.value)
        isUpdatingSource = false

        updateAllConversions()
    }

    private func updateAllConversions() {
        guard let value = Double(fromValueString.replacingOccurrences(of: ",", with: ".")) else {
            allConversions = []
            return
        }

        let sourceMeasurement = Measurement(value: value, unit: fromUnit.unit)

        allConversions = currentUnits.map { namedUnit in
            let converted = sourceMeasurement.converted(to: namedUnit.unit)
            return ConvertedValue(name: namedUnit.name, value: formatValue(converted.value))
        }
    }

    private func formatValue(_ value: Double) -> String {
        if value.isNaN || value.isInfinite {
            return ""
        }
        let formatter = NumberFormatter()
        formatter.maximumFractionDigits = 6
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
}
