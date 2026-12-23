//
//  UnitConversionService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

final class UnitConversionService: Sendable {
    static let shared = UnitConversionService()
    private static let cssPixelInMeters: Double = 0.0254 / 96.0
    nonisolated private static let relativeIntegerSnapTolerance: Double = 1e-12
    private static let absoluteZeroToleranceKelvin: Double = -1e-9
    nonisolated private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private init() {}

    func convert(value: Double, from: NamedDimension, to: NamedDimension) -> Double {
        convert(value: value, from: from, to: to, typographyBasePx: 16.0)
    }

    func convert(
        value: Double,
        from: NamedDimension,
        to: NamedDimension,
        typographyBasePx: Double
    ) -> Double {
        // Zero floating-point identity drift when converting a unit to itself.
        if from.id == to.id {
            return value
        }

        switch (from.scale, to.scale) {
        case (.temperature(let fromScale), .temperature(let toScale)):
            let converted = convertTemperature(value: value, from: fromScale, to: toScale)
            return cleanFloatingPointNoise(converted)

        case (.linear(let fromFactor), .linear(let toFactor)):
            let effectiveFrom = effectiveLinearFactor(
                for: from,
                baseFactor: fromFactor,
                typographyBasePx: typographyBasePx
            )
            let effectiveTo = effectiveLinearFactor(
                for: to,
                baseFactor: toFactor,
                typographyBasePx: typographyBasePx
            )
            guard effectiveTo != 0.0 else { return .nan }
            let converted = (value * effectiveFrom) / effectiveTo
            return cleanFloatingPointNoise(converted)

        case (.temperature, .linear), (.linear, .temperature):
            return .nan
        }
    }

    nonisolated func cleanFloatingPointNoise(_ value: Double) -> Double {
        guard value.isFinite else { return value }

        if value == 0.0 {
            return 0.0
        }

        let rounded = value.rounded()
        if rounded != 0.0 {
            let tolerance = abs(rounded) * Self.relativeIntegerSnapTolerance
            if abs(value - rounded) <= tolerance {
                return rounded
            }
        }

        return value
    }

    nonisolated func formatValue(_ rawValue: Double, decimalPrecision: Int) -> String {
        if rawValue.isNaN || rawValue.isInfinite { return "" }

        let cleaned = cleanFloatingPointNoise(rawValue)
        let value = (cleaned == 0.0) ? 0.0 : cleaned
        let precision = max(0, decimalPrecision)

        if abs(value) >= 1e12 || (abs(value) > 0 && abs(value) < pow(10.0, -Double(precision))) {
            return formatScientific(value, precision: precision)
        }

        let formatter = NumberFormatter()
        formatter.locale = Self.posixLocale
        formatter.numberStyle = .decimal
        formatter.decimalSeparator = "."
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = precision
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(precision)f", locale: Self.posixLocale, value)
    }

    nonisolated private func formatScientific(_ value: Double, precision: Int) -> String {
        let raw = String(format: "%.\(precision)e", locale: Self.posixLocale, value).lowercased()
        guard precision > 2, let eIndex = raw.firstIndex(of: "e") else {
            return raw
        }

        var mantissa = String(raw[..<eIndex])
        let exponent = raw[raw.index(after: eIndex)...]
        if let dotIndex = mantissa.firstIndex(of: ".") {
            var fractionalDigits = mantissa.distance(from: mantissa.index(after: dotIndex), to: mantissa.endIndex)
            while fractionalDigits > 2 && mantissa.hasSuffix("0") {
                mantissa.removeLast()
                fractionalDigits -= 1
            }
        }
        return "\(mantissa)e\(exponent)"
    }

    func isBelowAbsoluteZero(value: Double, unit: NamedDimension) -> Bool {
        guard case .temperature(let scale) = unit.scale else {
            return false
        }
        guard !value.isNaN else {
            return false
        }
        return toKelvin(value: value, scale: scale) < Self.absoluteZeroToleranceKelvin
    }

    private func effectiveLinearFactor(
        for unit: NamedDimension,
        baseFactor: Double,
        typographyBasePx: Double
    ) -> Double {
        guard unit.id == "typo.rem" else {
            return baseFactor
        }
        let safeBasePx = (typographyBasePx.isFinite && typographyBasePx > 0.0) ? typographyBasePx : 16.0
        return safeBasePx * Self.cssPixelInMeters
    }

    private func convertTemperature(
        value: Double,
        from fromScale: TemperatureScale,
        to toScale: TemperatureScale
    ) -> Double {
        var kelvin = toKelvin(value: value, scale: fromScale)

        // Eliminate additive offset cancellation noise at absolute zero (e.g. -459.67 °F -> 0 K).
        if (fromScale == .celsius || fromScale == .fahrenheit), abs(kelvin) < 1e-12 {
            kelvin = 0.0
        }

        let result = fromKelvin(kelvin, to: toScale)

        // Eliminate additive offset cancellation noise at 0 °C / 0 °F (e.g. 491.67 °R -> 0 °C, 459.67 °R -> 0 °F).
        if (toScale == .celsius || toScale == .fahrenheit), abs(result) < 1e-12 {
            return 0.0
        }

        return result
    }

    private func toKelvin(value: Double, scale: TemperatureScale) -> Double {
        switch scale {
        case .celsius:
            return value + 273.15
        case .fahrenheit:
            return (value - 32.0) * 5.0 / 9.0 + 273.15
        case .kelvin:
            return value
        case .rankine:
            return value * 5.0 / 9.0
        }
    }

    private func fromKelvin(_ kelvin: Double, to scale: TemperatureScale) -> Double {
        switch scale {
        case .celsius:
            return kelvin - 273.15
        case .fahrenheit:
            return (kelvin - 273.15) * 9.0 / 5.0 + 32.0
        case .kelvin:
            return kelvin
        case .rankine:
            return kelvin * 9.0 / 5.0
        }
    }
}
