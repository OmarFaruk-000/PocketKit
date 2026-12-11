//
//  UnitConverterModel.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

enum DigitalStorageMode: String {
    case siDecimal = "SI (1000)"
    case binaryIEC = "IEC (1024)"
}

enum ConversionCategory: String, CaseIterable, Identifiable {
    case length = "Length"
    case weight = "Weight"
    case temperature = "Temperature"
    case digitalStorage = "Digital Storage"
    case area = "Area"
    case volume = "Volume"

    var id: String { rawValue }

    func units(mode: DigitalStorageMode = .siDecimal) -> [NamedDimension] {
        switch self {
        case .length:
            return [
                NamedDimension(name: "Nanometers (nm)", symbol: "nm", baseValue: 1e-9),
                NamedDimension(name: "Micrometers (µm)", symbol: "µm", baseValue: 1e-6),
                NamedDimension(name: "Millimeters (mm)", symbol: "mm", baseValue: 1e-3),
                NamedDimension(name: "Centimeters (cm)", symbol: "cm", baseValue: 1e-2),
                NamedDimension(name: "Meters (m)", symbol: "m", baseValue: 1.0),
                NamedDimension(name: "Kilometers (km)", symbol: "km", baseValue: 1e3),
                NamedDimension(name: "Inches (in)", symbol: "in", baseValue: 0.0254),
                NamedDimension(name: "Feet (ft)", symbol: "ft", baseValue: 0.3048),
                NamedDimension(name: "Yards (yd)", symbol: "yd", baseValue: 0.9144),
                NamedDimension(name: "Miles (mi)", symbol: "mi", baseValue: 1609.344),
                NamedDimension(name: "Nautical Miles (nmi)", symbol: "nmi", baseValue: 1852.0)
            ]
        case .weight:
            return [
                NamedDimension(name: "Micrograms (µg)", symbol: "µg", baseValue: 1e-9),
                NamedDimension(name: "Milligrams (mg)", symbol: "mg", baseValue: 1e-6),
                NamedDimension(name: "Grams (g)", symbol: "g", baseValue: 1e-3),
                NamedDimension(name: "Kilograms (kg)", symbol: "kg", baseValue: 1.0),
                NamedDimension(name: "Metric Tons (t)", symbol: "t", baseValue: 1e3),
                NamedDimension(name: "Ounces (oz)", symbol: "oz", baseValue: 0.028349523125),
                NamedDimension(name: "Pounds (lb)", symbol: "lb", baseValue: 0.45359237),
                NamedDimension(name: "Stones (st)", symbol: "st", baseValue: 6.35029318)
            ]
        case .temperature:
            return [
                NamedDimension(name: "Celsius (°C)", symbol: "°C", baseValue: 0.0, isTemperature: true),
                NamedDimension(name: "Fahrenheit (°F)", symbol: "°F", baseValue: 0.0, isTemperature: true),
                NamedDimension(name: "Kelvin (K)", symbol: "K", baseValue: 0.0, isTemperature: true)
            ]
        case .digitalStorage:
            let factor = mode == .siDecimal ? 1000.0 : 1024.0
            return [
                NamedDimension(name: "Bits (b)", symbol: "b", baseValue: 1.0 / 8.0),
                NamedDimension(name: "Bytes (B)", symbol: "B", baseValue: 1.0),
                NamedDimension(name: "Kilobytes/Kibibytes", symbol: mode == .siDecimal ? "KB" : "KiB", baseValue: factor),
                NamedDimension(name: "Megabytes/Mebibytes", symbol: mode == .siDecimal ? "MB" : "MiB", baseValue: pow(factor, 2)),
                NamedDimension(name: "Gigabytes/Gibibytes", symbol: mode == .siDecimal ? "GB" : "GiB", baseValue: pow(factor, 3)),
                NamedDimension(name: "Terabytes/Tebibytes", symbol: mode == .siDecimal ? "TB" : "TiB", baseValue: pow(factor, 4)),
                NamedDimension(name: "Petabytes/Pebibytes", symbol: mode == .siDecimal ? "PB" : "PiB", baseValue: pow(factor, 5))
            ]
        case .area:
            return [
                NamedDimension(name: "Square Millimeters (mm²)", symbol: "mm²", baseValue: 1e-6),
                NamedDimension(name: "Square Centimeters (cm²)", symbol: "cm²", baseValue: 1e-4),
                NamedDimension(name: "Square Meters (m²)", symbol: "m²", baseValue: 1.0),
                NamedDimension(name: "Hectares (ha)", symbol: "ha", baseValue: 1e4),
                NamedDimension(name: "Square Kilometers (km²)", symbol: "km²", baseValue: 1e6),
                NamedDimension(name: "Square Inches (in²)", symbol: "in²", baseValue: 0.00064516),
                NamedDimension(name: "Square Feet (ft²)", symbol: "ft²", baseValue: 0.09290304),
                NamedDimension(name: "Square Yards (yd²)", symbol: "yd²", baseValue: 0.83612736),
                NamedDimension(name: "Acres (ac)", symbol: "ac", baseValue: 4046.8564224),
                NamedDimension(name: "Square Miles (mi²)", symbol: "mi²", baseValue: 2589988.110336)
            ]
        case .volume:
            return [
                NamedDimension(name: "Milliliters (mL)", symbol: "mL", baseValue: 1e-3),
                NamedDimension(name: "Centiliters (cL)", symbol: "cL", baseValue: 1e-2),
                NamedDimension(name: "Liters (L)", symbol: "L", baseValue: 1.0),
                NamedDimension(name: "Cubic Meters (m³)", symbol: "m³", baseValue: 1000.0),
                NamedDimension(name: "Teaspoons (tsp)", symbol: "tsp", baseValue: 0.00492892159375),
                NamedDimension(name: "Tablespoons (tbsp)", symbol: "tbsp", baseValue: 0.01478676478125),
                NamedDimension(name: "Fluid Ounces (fl oz)", symbol: "fl oz", baseValue: 0.0295735295625),
                NamedDimension(name: "Cups (cup)", symbol: "cup", baseValue: 0.2365882365),
                NamedDimension(name: "Pints (pt)", symbol: "pt", baseValue: 0.473176473),
                NamedDimension(name: "Quarts (qt)", symbol: "qt", baseValue: 0.946352946),
                NamedDimension(name: "Gallons (gal)", symbol: "gal", baseValue: 3.785411784),
                NamedDimension(name: "Cubic Inches (in³)", symbol: "in³", baseValue: 0.016387064),
                NamedDimension(name: "Cubic Feet (ft³)", symbol: "ft³", baseValue: 28.316846592)
            ]
        }
    }
}

struct NamedDimension: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let symbol: String
    let baseValue: Double
    let isTemperature: Bool

    init(name: String, symbol: String, baseValue: Double, isTemperature: Bool = false) {
        self.name = name
        self.symbol = symbol
        self.baseValue = baseValue
        self.isTemperature = isTemperature
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(name)
    }

    static func == (lhs: NamedDimension, rhs: NamedDimension) -> Bool {
        lhs.name == rhs.name
    }
}

struct ConversionRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    let category: String
    let fromValue: String
    let fromUnit: String
    let toValue: String
    let toUnit: String
    let timestamp: Date
}
