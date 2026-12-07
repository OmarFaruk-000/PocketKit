//
//  UnitConverterModel.swift
//  PocketKit
//

import Foundation

enum UnitCategory: String, CaseIterable, Identifiable {
    case length = "Length"
    case weight = "Weight"
    case temperature = "Temperature"
    case digitalStorage = "Digital Storage"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .length: return "ruler"
        case .weight: return "scalemass"
        case .temperature: return "thermometer.medium"
        case .digitalStorage: return "internaldrive"
        }
    }

    var units: [NamedDimension] {
        switch self {
        case .length:
            return [
                NamedDimension(name: "Meters (m)", unit: UnitLength.meters),
                NamedDimension(name: "Kilometers (km)", unit: UnitLength.kilometers),
                NamedDimension(name: "Centimeters (cm)", unit: UnitLength.centimeters),
                NamedDimension(name: "Millimeters (mm)", unit: UnitLength.millimeters),
                NamedDimension(name: "Inches (in)", unit: UnitLength.inches),
                NamedDimension(name: "Feet (ft)", unit: UnitLength.feet),
                NamedDimension(name: "Yards (yd)", unit: UnitLength.yards),
                NamedDimension(name: "Miles (mi)", unit: UnitLength.miles)
            ]
        case .weight:
            return [
                NamedDimension(name: "Kilograms (kg)", unit: UnitMass.kilograms),
                NamedDimension(name: "Grams (g)", unit: UnitMass.grams),
                NamedDimension(name: "Milligrams (mg)", unit: UnitMass.milligrams),
                NamedDimension(name: "Pounds (lb)", unit: UnitMass.pounds),
                NamedDimension(name: "Ounces (oz)", unit: UnitMass.ounces),
                NamedDimension(name: "Stones (st)", unit: UnitMass.stones)
            ]
        case .temperature:
            return [
                NamedDimension(name: "Celsius (°C)", unit: UnitTemperature.celsius),
                NamedDimension(name: "Fahrenheit (°F)", unit: UnitTemperature.fahrenheit),
                NamedDimension(name: "Kelvin (K)", unit: UnitTemperature.kelvin)
            ]
        case .digitalStorage:
            return [
                NamedDimension(name: "Bytes (B)", unit: UnitInformationStorage.bytes),
                NamedDimension(name: "Kilobytes (KB)", unit: UnitInformationStorage.kilobytes),
                NamedDimension(name: "Megabytes (MB)", unit: UnitInformationStorage.megabytes),
                NamedDimension(name: "Gigabytes (GB)", unit: UnitInformationStorage.gigabytes),
                NamedDimension(name: "Terabytes (TB)", unit: UnitInformationStorage.terabytes),
                NamedDimension(name: "Bits (b)", unit: UnitInformationStorage.bits)
            ]
        }
    }
}

struct NamedDimension: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let unit: Dimension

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

struct ConvertedValue: Identifiable {
    var id: String { name }
    let name: String
    let value: String
}
