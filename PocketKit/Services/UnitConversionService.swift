//
//  UnitConversionService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

final class UnitConversionService {
    static let shared = UnitConversionService()
    private init() {}

    func convert(value: Double, from: NamedDimension, to: NamedDimension) -> Double {
        if from.isTemperature {
            return convertTemperature(value: value, from: from.name, to: to.name)
        }

        // Base value math
        let baseValue = value * from.baseValue
        return baseValue / to.baseValue
    }

    private func convertTemperature(value: Double, from: String, to: String) -> Double {
        var kelvin: Double = 0.0

        // Convert input to Kelvin
        if from.contains("Celsius") {
            kelvin = value + 273.15
        } else if from.contains("Fahrenheit") {
            kelvin = (value - 32.0) * 5.0 / 9.0 + 273.15
        } else {
            kelvin = value // Already Kelvin
        }

        // Convert Kelvin to target
        if to.contains("Celsius") {
            return kelvin - 273.15
        } else if to.contains("Fahrenheit") {
            return (kelvin - 273.15) * 9.0 / 5.0 + 32.0
        } else {
            return kelvin
        }
    }
}
