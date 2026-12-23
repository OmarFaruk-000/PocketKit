//
//  UnitConverterModel.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

enum ConversionCategoryGroup: String, CaseIterable, Identifiable, Hashable, Sendable {
    case everyday = "Everyday"
    case science = "Science & Engineering"
    case computing = "Computing & Design"

    var id: String { rawValue }
}

enum DigitalStorageMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case siDecimal = "SI (1000)"
    case binaryIEC = "IEC (1024)"

    var id: String { rawValue }
}

enum TemperatureScale: String, Sendable, Hashable {
    case celsius
    case fahrenheit
    case kelvin
    case rankine
}

enum UnitScale: Sendable, Hashable {
    case linear(Double)
    case temperature(TemperatureScale)
}

enum ConversionCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    // Original 6 categories (raw values preserved for backward compatibility)
    case length = "Length"
    case weight = "Weight"
    case temperature = "Temperature"
    case digitalStorage = "Digital Storage"
    case area = "Area"
    case volume = "Volume"

    // 9 additional offline categories
    case time = "Time"
    case speed = "Speed"
    case dataTransfer = "Data Rate"
    case pressure = "Pressure"
    case energy = "Energy"
    case power = "Power"
    case angle = "Angle"
    case frequency = "Frequency"
    case typography = "CSS & Print"

    var id: String { rawValue }

    var group: ConversionCategoryGroup {
        switch self {
        case .length, .weight, .temperature, .area, .volume, .time, .speed:
            return .everyday
        case .pressure, .energy, .power, .angle, .frequency:
            return .science
        case .digitalStorage, .dataTransfer, .typography:
            return .computing
        }
    }

    var icon: String {
        switch self {
        case .length:
            return "ruler"
        case .weight:
            return "scalemass"
        case .temperature:
            return "thermometer.medium"
        case .digitalStorage:
            return "internaldrive"
        case .area:
            return "square.dashed"
        case .volume:
            return "cube"
        case .time:
            return "clock"
        case .speed:
            return "speedometer"
        case .dataTransfer:
            return "network"
        case .pressure:
            return "barometer"
        case .energy:
            return "flame"
        case .power:
            return "bolt"
        case .angle:
            return "angle"
        case .frequency:
            return "waveform"
        case .typography:
            return "textformat.size"
        }
    }

    func units(mode: DigitalStorageMode = .siDecimal) -> [NamedDimension] {
        switch self {
        case .length:
            // Preserve exact order of first 11 units (index 4 = m, 5 = km, 7 = ft)
            return [
                NamedDimension(
                    id: "length.nm",
                    name: "Nanometers (nm)",
                    symbol: "nm",
                    scale: .linear(1e-9),
                    aliases: ["nm", "nanometer", "nanometers", "nanometre", "nanometres"]
                ),
                NamedDimension(
                    id: "length.um",
                    name: "Micrometers (µm)",
                    symbol: "µm",
                    scale: .linear(1e-6),
                    aliases: ["µm", "um", "micron", "microns", "micrometer", "micrometers", "micrometre", "micrometres"]
                ),
                NamedDimension(
                    id: "length.mm",
                    name: "Millimeters (mm)",
                    symbol: "mm",
                    scale: .linear(1e-3),
                    aliases: ["mm", "millimeter", "millimeters", "millimetre", "millimetres"]
                ),
                NamedDimension(
                    id: "length.cm",
                    name: "Centimeters (cm)",
                    symbol: "cm",
                    scale: .linear(1e-2),
                    aliases: ["cm", "centimeter", "centimeters", "centimetre", "centimetres"]
                ),
                NamedDimension(
                    id: "length.m",
                    name: "Meters (m)",
                    symbol: "m",
                    scale: .linear(1.0),
                    aliases: ["m", "meter", "meters", "metre", "metres"]
                ),
                NamedDimension(
                    id: "length.km",
                    name: "Kilometers (km)",
                    symbol: "km",
                    scale: .linear(1e3),
                    aliases: ["km", "kilometer", "kilometers", "kilometre", "kilometres"]
                ),
                NamedDimension(
                    id: "length.in",
                    name: "Inches (in)",
                    symbol: "in",
                    scale: .linear(0.0254),
                    aliases: ["in", "inch", "inches", "\""]
                ),
                NamedDimension(
                    id: "length.ft",
                    name: "Feet (ft)",
                    symbol: "ft",
                    scale: .linear(0.3048),
                    aliases: ["ft", "foot", "feet", "'"]
                ),
                NamedDimension(
                    id: "length.yd",
                    name: "Yards (yd)",
                    symbol: "yd",
                    scale: .linear(0.9144),
                    aliases: ["yd", "yds", "yard", "yards"]
                ),
                NamedDimension(
                    id: "length.mi",
                    name: "Miles (mi)",
                    symbol: "mi",
                    scale: .linear(1609.344),
                    aliases: ["mi", "mile", "miles"]
                ),
                NamedDimension(
                    id: "length.nmi",
                    name: "Nautical Miles (nmi)",
                    symbol: "nmi",
                    scale: .linear(1852.0),
                    aliases: ["nmi", "nmile", "nautical mile", "nautical miles"]
                )
            ]

        case .weight:
            return [
                NamedDimension(
                    id: "weight.ug",
                    name: "Micrograms (µg)",
                    symbol: "µg",
                    scale: .linear(1e-9),
                    aliases: ["µg", "ug", "mcg", "microgram", "micrograms"]
                ),
                NamedDimension(
                    id: "weight.mg",
                    name: "Milligrams (mg)",
                    symbol: "mg",
                    scale: .linear(1e-6),
                    aliases: ["mg", "milligram", "milligrams"]
                ),
                NamedDimension(
                    id: "weight.g",
                    name: "Grams (g)",
                    symbol: "g",
                    scale: .linear(1e-3),
                    aliases: ["g", "gram", "grams"]
                ),
                NamedDimension(
                    id: "weight.kg",
                    name: "Kilograms (kg)",
                    symbol: "kg",
                    scale: .linear(1.0),
                    aliases: ["kg", "kgs", "kilo", "kilos", "kilogram", "kilograms"]
                ),
                NamedDimension(
                    id: "weight.t",
                    name: "Metric Tons (t)",
                    symbol: "t",
                    scale: .linear(1e3),
                    aliases: ["t", "tonne", "tonnes", "metric ton", "metric tons"]
                ),
                NamedDimension(
                    id: "weight.oz",
                    name: "Ounces (oz)",
                    symbol: "oz",
                    scale: .linear(0.028349523125),
                    aliases: ["oz", "ounce", "ounces"]
                ),
                NamedDimension(
                    id: "weight.lb",
                    name: "Pounds (lb)",
                    symbol: "lb",
                    scale: .linear(0.45359237),
                    aliases: ["lb", "lbs", "pound", "pounds"]
                ),
                NamedDimension(
                    id: "weight.st",
                    name: "Stones (st)",
                    symbol: "st",
                    scale: .linear(6.35029318),
                    aliases: ["st", "stone", "stones"]
                ),
                NamedDimension(
                    id: "weight.ton",
                    name: "US Short Tons (ton)",
                    symbol: "ton",
                    scale: .linear(907.18474),
                    aliases: ["ton", "tons", "short ton", "short tons", "us ton", "us tons"]
                )
            ]

        case .temperature:
            return [
                NamedDimension(
                    id: "temp.c",
                    name: "Celsius (°C)",
                    symbol: "°C",
                    scale: .temperature(.celsius),
                    aliases: ["c", "°c", "celsius", "centigrade"]
                ),
                NamedDimension(
                    id: "temp.f",
                    name: "Fahrenheit (°F)",
                    symbol: "°F",
                    scale: .temperature(.fahrenheit),
                    aliases: ["f", "°f", "fahrenheit"]
                ),
                NamedDimension(
                    id: "temp.k",
                    name: "Kelvin (K)",
                    symbol: "K",
                    scale: .temperature(.kelvin),
                    aliases: ["k", "kelvin", "kelvins"]
                ),
                NamedDimension(
                    id: "temp.r",
                    name: "Rankine (°R)",
                    symbol: "°R",
                    scale: .temperature(.rankine),
                    aliases: ["r", "°r", "rankine"]
                )
            ]

        case .digitalStorage:
            switch mode {
            case .siDecimal:
                return [
                    NamedDimension(
                        id: "storage.b",
                        name: "Bits (b)",
                        symbol: "b",
                        scale: .linear(1.0 / 8.0),
                        aliases: ["b", "bit", "bits"]
                    ),
                    NamedDimension(
                        id: "storage.B",
                        name: "Bytes (B)",
                        symbol: "B",
                        scale: .linear(1.0),
                        aliases: ["byte", "bytes"]
                    ),
                    NamedDimension(
                        id: "storage.kb_si",
                        name: "Kilobytes (KB)",
                        symbol: "KB",
                        scale: .linear(1e3),
                        aliases: ["kb", "kilobyte", "kilobytes"]
                    ),
                    NamedDimension(
                        id: "storage.mb_si",
                        name: "Megabytes (MB)",
                        symbol: "MB",
                        scale: .linear(1e6),
                        aliases: ["mb", "megabyte", "megabytes"]
                    ),
                    NamedDimension(
                        id: "storage.gb_si",
                        name: "Gigabytes (GB)",
                        symbol: "GB",
                        scale: .linear(1e9),
                        aliases: ["gb", "gigabyte", "gigabytes"]
                    ),
                    NamedDimension(
                        id: "storage.tb_si",
                        name: "Terabytes (TB)",
                        symbol: "TB",
                        scale: .linear(1e12),
                        aliases: ["tb", "terabyte", "terabytes"]
                    ),
                    NamedDimension(
                        id: "storage.pb_si",
                        name: "Petabytes (PB)",
                        symbol: "PB",
                        scale: .linear(1e15),
                        aliases: ["pb", "petabyte", "petabytes"]
                    )
                ]

            case .binaryIEC:
                return [
                    NamedDimension(
                        id: "storage.b",
                        name: "Bits (b)",
                        symbol: "b",
                        scale: .linear(1.0 / 8.0),
                        aliases: ["b", "bit", "bits"]
                    ),
                    NamedDimension(
                        id: "storage.B",
                        name: "Bytes (B)",
                        symbol: "B",
                        scale: .linear(1.0),
                        aliases: ["byte", "bytes"]
                    ),
                    NamedDimension(
                        id: "storage.kib_iec",
                        name: "Kibibytes (KiB)",
                        symbol: "KiB",
                        scale: .linear(1_024.0),
                        aliases: ["kib", "kibibyte", "kibibytes"]
                    ),
                    NamedDimension(
                        id: "storage.mib_iec",
                        name: "Mebibytes (MiB)",
                        symbol: "MiB",
                        scale: .linear(1_048_576.0),
                        aliases: ["mib", "mebibyte", "mebibytes"]
                    ),
                    NamedDimension(
                        id: "storage.gib_iec",
                        name: "Gibibytes (GiB)",
                        symbol: "GiB",
                        scale: .linear(1_073_741_824.0),
                        aliases: ["gib", "gibibyte", "gibibytes"]
                    ),
                    NamedDimension(
                        id: "storage.tib_iec",
                        name: "Tebibytes (TiB)",
                        symbol: "TiB",
                        scale: .linear(1_099_511_627_776.0),
                        aliases: ["tib", "tebibyte", "tebibytes"]
                    ),
                    NamedDimension(
                        id: "storage.pib_iec",
                        name: "Pebibytes (PiB)",
                        symbol: "PiB",
                        scale: .linear(1_125_899_906_842_624.0),
                        aliases: ["pib", "pebibyte", "pebibytes"]
                    )
                ]
            }

        case .area:
            return [
                NamedDimension(
                    id: "area.mm2",
                    name: "Square Millimeters (mm²)",
                    symbol: "mm²",
                    scale: .linear(1e-6),
                    aliases: ["mm2", "mm²", "sq mm", "square millimeter", "square millimeters"]
                ),
                NamedDimension(
                    id: "area.cm2",
                    name: "Square Centimeters (cm²)",
                    symbol: "cm²",
                    scale: .linear(1e-4),
                    aliases: ["cm2", "cm²", "sq cm", "square centimeter", "square centimeters"]
                ),
                NamedDimension(
                    id: "area.m2",
                    name: "Square Meters (m²)",
                    symbol: "m²",
                    scale: .linear(1.0),
                    aliases: ["m2", "m²", "sqm", "sq m", "square meter", "square meters"]
                ),
                NamedDimension(
                    id: "area.ha",
                    name: "Hectares (ha)",
                    symbol: "ha",
                    scale: .linear(1e4),
                    aliases: ["ha", "hectare", "hectares"]
                ),
                NamedDimension(
                    id: "area.km2",
                    name: "Square Kilometers (km²)",
                    symbol: "km²",
                    scale: .linear(1e6),
                    aliases: ["km2", "km²", "sq km", "square kilometer", "square kilometers"]
                ),
                NamedDimension(
                    id: "area.in2",
                    name: "Square Inches (in²)",
                    symbol: "in²",
                    scale: .linear(0.00064516),
                    aliases: ["in2", "in²", "sq in", "square inch", "square inches"]
                ),
                NamedDimension(
                    id: "area.ft2",
                    name: "Square Feet (ft²)",
                    symbol: "ft²",
                    scale: .linear(0.09290304),
                    aliases: ["ft2", "ft²", "sqft", "sq ft", "square foot", "square feet"]
                ),
                NamedDimension(
                    id: "area.yd2",
                    name: "Square Yards (yd²)",
                    symbol: "yd²",
                    scale: .linear(0.83612736),
                    aliases: ["yd2", "yd²", "sq yd", "square yard", "square yards"]
                ),
                NamedDimension(
                    id: "area.ac",
                    name: "Acres (ac)",
                    symbol: "ac",
                    scale: .linear(4046.8564224),
                    aliases: ["ac", "acre", "acres"]
                ),
                NamedDimension(
                    id: "area.mi2",
                    name: "Square Miles (mi²)",
                    symbol: "mi²",
                    scale: .linear(2589988.110336),
                    aliases: ["mi2", "mi²", "sq mi", "square mile", "square miles"]
                )
            ]

        case .volume:
            return [
                NamedDimension(
                    id: "volume.ml",
                    name: "Milliliters (mL)",
                    symbol: "mL",
                    scale: .linear(1e-3),
                    aliases: ["ml", "milliliter", "milliliters", "millilitre", "millilitres", "cc", "cm3", "cm³"]
                ),
                NamedDimension(
                    id: "volume.cl",
                    name: "Centiliters (cL)",
                    symbol: "cL",
                    scale: .linear(1e-2),
                    aliases: ["cl", "centiliter", "centiliters", "centilitre", "centilitres"]
                ),
                NamedDimension(
                    id: "volume.l",
                    name: "Liters (L)",
                    symbol: "L",
                    scale: .linear(1.0),
                    aliases: ["l", "liter", "liters", "litre", "litres"]
                ),
                NamedDimension(
                    id: "volume.m3",
                    name: "Cubic Meters (m³)",
                    symbol: "m³",
                    scale: .linear(1000.0),
                    aliases: ["m3", "m³", "cbm", "cubic meter", "cubic meters"]
                ),
                NamedDimension(
                    id: "volume.tsp",
                    name: "Teaspoons (tsp)",
                    symbol: "tsp",
                    scale: .linear(0.00492892159375),
                    aliases: ["tsp", "teaspoon", "teaspoons"]
                ),
                NamedDimension(
                    id: "volume.tbsp",
                    name: "Tablespoons (tbsp)",
                    symbol: "tbsp",
                    scale: .linear(0.01478676478125),
                    aliases: ["tbsp", "tablespoon", "tablespoons"]
                ),
                NamedDimension(
                    id: "volume.floz",
                    name: "Fluid Ounces (fl oz)",
                    symbol: "fl oz",
                    scale: .linear(0.0295735295625),
                    aliases: ["fl oz", "floz", "fluid ounce", "fluid ounces"]
                ),
                NamedDimension(
                    id: "volume.cup",
                    name: "Cups (cup)",
                    symbol: "cup",
                    scale: .linear(0.2365882365),
                    aliases: ["cup", "cups"]
                ),
                NamedDimension(
                    id: "volume.pt",
                    name: "Pints (pt)",
                    symbol: "pt",
                    scale: .linear(0.473176473),
                    aliases: ["pt", "pint", "pints", "us pt", "us pint"]
                ),
                NamedDimension(
                    id: "volume.qt",
                    name: "Quarts (qt)",
                    symbol: "qt",
                    scale: .linear(0.946352946),
                    aliases: ["qt", "quart", "quarts"]
                ),
                NamedDimension(
                    id: "volume.gal",
                    name: "Gallons (gal)",
                    symbol: "gal",
                    scale: .linear(3.785411784),
                    aliases: ["gal", "gallon", "gallons", "us gal", "us gallon"]
                ),
                NamedDimension(
                    id: "volume.in3",
                    name: "Cubic Inches (in³)",
                    symbol: "in³",
                    scale: .linear(0.016387064),
                    aliases: ["in3", "in³", "cu in", "cubic inch", "cubic inches"]
                ),
                NamedDimension(
                    id: "volume.ft3",
                    name: "Cubic Feet (ft³)",
                    symbol: "ft³",
                    scale: .linear(28.316846592),
                    aliases: ["ft3", "ft³", "cu ft", "cubic foot", "cubic feet"]
                ),
                NamedDimension(
                    id: "volume.imp_pt",
                    name: "Imperial Pints (imp pt)",
                    symbol: "imp pt",
                    scale: .linear(0.56826125),
                    aliases: ["imp pt", "uk pt", "imperial pint", "imperial pints"]
                ),
                NamedDimension(
                    id: "volume.imp_gal",
                    name: "Imperial Gallons (imp gal)",
                    symbol: "imp gal",
                    scale: .linear(4.54609),
                    aliases: ["imp gal", "uk gal", "imperial gallon", "imperial gallons"]
                )
            ]

        case .time:
            return [
                NamedDimension(
                    id: "time.ns",
                    name: "Nanoseconds (ns)",
                    symbol: "ns",
                    scale: .linear(1e-9),
                    aliases: ["ns", "nanosecond", "nanoseconds"]
                ),
                NamedDimension(
                    id: "time.us",
                    name: "Microseconds (µs)",
                    symbol: "µs",
                    scale: .linear(1e-6),
                    aliases: ["µs", "us", "microsecond", "microseconds"]
                ),
                NamedDimension(
                    id: "time.ms",
                    name: "Milliseconds (ms)",
                    symbol: "ms",
                    scale: .linear(1e-3),
                    aliases: ["ms", "millisecond", "milliseconds"]
                ),
                NamedDimension(
                    id: "time.s",
                    name: "Seconds (s)",
                    symbol: "s",
                    scale: .linear(1.0),
                    aliases: ["s", "sec", "secs", "second", "seconds"]
                ),
                NamedDimension(
                    id: "time.min",
                    name: "Minutes (min)",
                    symbol: "min",
                    scale: .linear(60.0),
                    aliases: ["min", "mins", "minute", "minutes"]
                ),
                NamedDimension(
                    id: "time.hr",
                    name: "Hours (hr)",
                    symbol: "hr",
                    scale: .linear(3600.0),
                    aliases: ["h", "hr", "hrs", "hour", "hours"]
                ),
                NamedDimension(
                    id: "time.day",
                    name: "Days (day)",
                    symbol: "day",
                    scale: .linear(86400.0),
                    aliases: ["d", "day", "days"]
                ),
                NamedDimension(
                    id: "time.wk",
                    name: "Weeks (wk)",
                    symbol: "wk",
                    scale: .linear(604800.0),
                    aliases: ["wk", "wks", "week", "weeks"]
                ),
                NamedDimension(
                    id: "time.mo",
                    name: "Months (mo)",
                    symbol: "mo",
                    scale: .linear(30.436875 * 86400.0),
                    aliases: ["mo", "mos", "month", "months"]
                ),
                NamedDimension(
                    id: "time.yr",
                    name: "Years (yr)",
                    symbol: "yr",
                    scale: .linear(365.2425 * 86400.0),
                    aliases: ["y", "yr", "yrs", "year", "years"]
                )
            ]

        case .speed:
            return [
                NamedDimension(
                    id: "speed.ms",
                    name: "Meters per Second (m/s)",
                    symbol: "m/s",
                    scale: .linear(1.0),
                    aliases: ["m/s", "mps", "meters per second", "metres per second"]
                ),
                NamedDimension(
                    id: "speed.kmh",
                    name: "Kilometers per Hour (km/h)",
                    symbol: "km/h",
                    scale: .linear(1000.0 / 3600.0),
                    aliases: ["km/h", "kmh", "kph", "kilometers per hour", "kilometres per hour"]
                ),
                NamedDimension(
                    id: "speed.mph",
                    name: "Miles per Hour (mph)",
                    symbol: "mph",
                    scale: .linear(1609.344 / 3600.0),
                    aliases: ["mph", "mi/h", "miles per hour"]
                ),
                NamedDimension(
                    id: "speed.fts",
                    name: "Feet per Second (ft/s)",
                    symbol: "ft/s",
                    scale: .linear(0.3048),
                    aliases: ["ft/s", "fps", "feet per second"]
                ),
                NamedDimension(
                    id: "speed.kn",
                    name: "Knots (kn)",
                    symbol: "kn",
                    scale: .linear(1852.0 / 3600.0),
                    aliases: ["kn", "kt", "kts", "knot", "knots"]
                ),
                NamedDimension(
                    id: "speed.mach",
                    name: "Mach (Mach)",
                    symbol: "Mach",
                    scale: .linear(340.29),
                    aliases: ["mach"]
                )
            ]

        case .dataTransfer:
            return [
                NamedDimension(
                    id: "rate.bps",
                    name: "Bits per Second (bps)",
                    symbol: "bps",
                    scale: .linear(1.0),
                    aliases: ["bps", "b/s", "bit/s", "bits per second"]
                ),
                NamedDimension(
                    id: "rate.kbps",
                    name: "Kilobits per Second (Kbps)",
                    symbol: "Kbps",
                    scale: .linear(1e3),
                    aliases: ["kbps", "kbit/s", "kilobits per second"]
                ),
                NamedDimension(
                    id: "rate.mbps",
                    name: "Megabits per Second (Mbps)",
                    symbol: "Mbps",
                    scale: .linear(1e6),
                    aliases: ["mbps", "mbit/s", "megabits per second"]
                ),
                NamedDimension(
                    id: "rate.gbps",
                    name: "Gigabits per Second (Gbps)",
                    symbol: "Gbps",
                    scale: .linear(1e9),
                    aliases: ["gbps", "gbit/s", "gigabits per second"]
                ),
                NamedDimension(
                    id: "rate.tbps",
                    name: "Terabits per Second (Tbps)",
                    symbol: "Tbps",
                    scale: .linear(1e12),
                    aliases: ["tbps", "tbit/s", "terabits per second"]
                ),
                NamedDimension(
                    id: "rate.Bps",
                    name: "Bytes per Second (B/s)",
                    symbol: "B/s",
                    scale: .linear(8.0),
                    aliases: ["byte/s", "bytes/s", "bytes per second"]
                ),
                NamedDimension(
                    id: "rate.KBps",
                    name: "Kilobytes per Second (KB/s)",
                    symbol: "KB/s",
                    scale: .linear(8e3),
                    aliases: ["kb/s", "kbytes/s", "kilobytes per second"]
                ),
                NamedDimension(
                    id: "rate.MBps",
                    name: "Megabytes per Second (MB/s)",
                    symbol: "MB/s",
                    scale: .linear(8e6),
                    aliases: ["mb/s", "mbytes/s", "megabytes per second"]
                ),
                NamedDimension(
                    id: "rate.GBps",
                    name: "Gigabytes per Second (GB/s)",
                    symbol: "GB/s",
                    scale: .linear(8e9),
                    aliases: ["gb/s", "gbytes/s", "gigabytes per second"]
                )
            ]

        case .pressure:
            return [
                NamedDimension(
                    id: "pressure.pa",
                    name: "Pascals (Pa)",
                    symbol: "Pa",
                    scale: .linear(1.0),
                    aliases: ["pa", "pascal", "pascals"]
                ),
                NamedDimension(
                    id: "pressure.kpa",
                    name: "Kilopascals (kPa)",
                    symbol: "kPa",
                    scale: .linear(1e3),
                    aliases: ["kpa", "kilopascal", "kilopascals"]
                ),
                NamedDimension(
                    id: "pressure.mpa",
                    name: "Megapascals (MPa)",
                    symbol: "MPa",
                    scale: .linear(1e6),
                    aliases: ["mpa", "megapascal", "megapascals"]
                ),
                NamedDimension(
                    id: "pressure.bar",
                    name: "Bars (bar)",
                    symbol: "bar",
                    scale: .linear(1e5),
                    aliases: ["bar", "bars"]
                ),
                NamedDimension(
                    id: "pressure.mbar",
                    name: "Millibars (mbar)",
                    symbol: "mbar",
                    scale: .linear(1e2),
                    aliases: ["mbar", "hpa", "millibar", "millibars", "hectopascal", "hectopascals"]
                ),
                NamedDimension(
                    id: "pressure.atm",
                    name: "Atmospheres (atm)",
                    symbol: "atm",
                    scale: .linear(101325.0),
                    aliases: ["atm", "atmosphere", "atmospheres"]
                ),
                NamedDimension(
                    id: "pressure.psi",
                    name: "Pounds per Square Inch (psi)",
                    symbol: "psi",
                    scale: .linear(6894.757293168),
                    aliases: ["psi", "lb/in2", "pounds per square inch"]
                ),
                NamedDimension(
                    id: "pressure.mmhg",
                    name: "Millimeters of Mercury (mmHg)",
                    symbol: "mmHg",
                    scale: .linear(133.322387415),
                    aliases: ["mmhg", "torr", "millimeters of mercury"]
                )
            ]

        case .energy:
            return [
                NamedDimension(
                    id: "energy.j",
                    name: "Joules (J)",
                    symbol: "J",
                    scale: .linear(1.0),
                    aliases: ["j", "joule", "joules"]
                ),
                NamedDimension(
                    id: "energy.kj",
                    name: "Kilojoules (kJ)",
                    symbol: "kJ",
                    scale: .linear(1e3),
                    aliases: ["kj", "kilojoule", "kilojoules"]
                ),
                NamedDimension(
                    id: "energy.mj",
                    name: "Megajoules (MJ)",
                    symbol: "MJ",
                    scale: .linear(1e6),
                    aliases: ["mj", "megajoule", "megajoules"]
                ),
                NamedDimension(
                    id: "energy.cal",
                    name: "Calories (cal)",
                    symbol: "cal",
                    scale: .linear(4.184),
                    aliases: ["cal", "calorie", "calories"]
                ),
                NamedDimension(
                    id: "energy.kcal",
                    name: "Kilocalories (kcal)",
                    symbol: "kcal",
                    scale: .linear(4184.0),
                    aliases: ["kcal", "kilocalorie", "kilocalories", "food calorie", "food calories"]
                ),
                NamedDimension(
                    id: "energy.wh",
                    name: "Watt-Hours (Wh)",
                    symbol: "Wh",
                    scale: .linear(3600.0),
                    aliases: ["wh", "watt hour", "watt hours", "watt-hour", "watt-hours"]
                ),
                NamedDimension(
                    id: "energy.kwh",
                    name: "Kilowatt-Hours (kWh)",
                    symbol: "kWh",
                    scale: .linear(3.6e6),
                    aliases: ["kwh", "kilowatt hour", "kilowatt hours", "kilowatt-hour", "kilowatt-hours"]
                ),
                NamedDimension(
                    id: "energy.btu",
                    name: "British Thermal Units (BTU)",
                    symbol: "BTU",
                    scale: .linear(1055.05585262),
                    aliases: ["btu", "btus", "british thermal unit", "british thermal units"]
                ),
                NamedDimension(
                    id: "energy.ev",
                    name: "Electronvolts (eV)",
                    symbol: "eV",
                    scale: .linear(1.602176634e-19),
                    aliases: ["ev", "electronvolt", "electronvolts"]
                )
            ]

        case .power:
            return [
                NamedDimension(
                    id: "power.mw_milli",
                    name: "Milliwatts (mW)",
                    symbol: "mW",
                    scale: .linear(1e-3),
                    aliases: ["milliwatt", "milliwatts"]
                ),
                NamedDimension(
                    id: "power.w",
                    name: "Watts (W)",
                    symbol: "W",
                    scale: .linear(1.0),
                    aliases: ["w", "watt", "watts"]
                ),
                NamedDimension(
                    id: "power.kw",
                    name: "Kilowatts (kW)",
                    symbol: "kW",
                    scale: .linear(1e3),
                    aliases: ["kw", "kilowatt", "kilowatts"]
                ),
                NamedDimension(
                    id: "power.mw_mega",
                    name: "Megawatts (MW)",
                    symbol: "MW",
                    scale: .linear(1e6),
                    aliases: ["megawatt", "megawatts"]
                ),
                NamedDimension(
                    id: "power.hp",
                    name: "Horsepower (hp)",
                    symbol: "hp",
                    scale: .linear(745.6998715822702),
                    aliases: ["hp", "bhp", "horsepower", "mechanical horsepower"]
                ),
                NamedDimension(
                    id: "power.ps",
                    name: "Metric Horsepower (PS)",
                    symbol: "PS",
                    scale: .linear(735.49875),
                    aliases: ["ps", "cv", "metric horsepower", "pferdestärke"]
                )
            ]

        case .angle:
            return [
                NamedDimension(
                    id: "angle.deg",
                    name: "Degrees (°)",
                    symbol: "°",
                    scale: .linear(1.0),
                    aliases: ["°", "deg", "degs", "degree", "degrees"]
                ),
                NamedDimension(
                    id: "angle.rad",
                    name: "Radians (rad)",
                    symbol: "rad",
                    scale: .linear(180.0 / .pi),
                    aliases: ["rad", "rads", "radian", "radians"]
                ),
                NamedDimension(
                    id: "angle.grad",
                    name: "Gradians (grad)",
                    symbol: "grad",
                    scale: .linear(0.9),
                    aliases: ["grad", "grads", "gon", "gradian", "gradians"]
                ),
                NamedDimension(
                    id: "angle.arcmin",
                    name: "Arcminutes (′)",
                    symbol: "′",
                    scale: .linear(1.0 / 60.0),
                    aliases: ["′", "arcmin", "arcminute", "arcminutes"]
                ),
                NamedDimension(
                    id: "angle.arcsec",
                    name: "Arcseconds (″)",
                    symbol: "″",
                    scale: .linear(1.0 / 3600.0),
                    aliases: ["″", "arcsec", "arcsecond", "arcseconds"]
                ),
                NamedDimension(
                    id: "angle.rev",
                    name: "Turns (rev)",
                    symbol: "rev",
                    scale: .linear(360.0),
                    aliases: ["rev", "revs", "turn", "turns", "revolution", "revolutions"]
                )
            ]

        case .frequency:
            return [
                NamedDimension(
                    id: "freq.hz",
                    name: "Hertz (Hz)",
                    symbol: "Hz",
                    scale: .linear(1.0),
                    aliases: ["hz", "hertz"]
                ),
                NamedDimension(
                    id: "freq.khz",
                    name: "Kilohertz (kHz)",
                    symbol: "kHz",
                    scale: .linear(1e3),
                    aliases: ["khz", "kilohertz"]
                ),
                NamedDimension(
                    id: "freq.mhz",
                    name: "Megahertz (MHz)",
                    symbol: "MHz",
                    scale: .linear(1e6),
                    aliases: ["mhz", "megahertz"]
                ),
                NamedDimension(
                    id: "freq.ghz",
                    name: "Gigahertz (GHz)",
                    symbol: "GHz",
                    scale: .linear(1e9),
                    aliases: ["ghz", "gigahertz"]
                ),
                NamedDimension(
                    id: "freq.rpm",
                    name: "Revolutions per Minute (RPM)",
                    symbol: "RPM",
                    scale: .linear(1.0 / 60.0),
                    aliases: ["rpm", "revolutions per minute"]
                )
            ]

        case .typography:
            return [
                NamedDimension(
                    id: "typo.px",
                    name: "Pixels (px)",
                    symbol: "px",
                    scale: .linear(0.0254 / 96.0),
                    aliases: ["px", "pixel", "pixels"]
                ),
                NamedDimension(
                    id: "typo.pt",
                    name: "Points (pt)",
                    symbol: "pt",
                    scale: .linear(0.0254 / 72.0),
                    aliases: ["pt", "point", "points"]
                ),
                NamedDimension(
                    id: "typo.pc",
                    name: "Picas (pc)",
                    symbol: "pc",
                    scale: .linear(0.0254 / 6.0),
                    aliases: ["pc", "pica", "picas"]
                ),
                NamedDimension(
                    id: "typo.rem",
                    name: "Root em (rem)",
                    symbol: "rem",
                    scale: .linear(16.0 * 0.0254 / 96.0),
                    aliases: ["rem", "rems", "root em"]
                ),
                NamedDimension(
                    id: "typo.in",
                    name: "Inches (in)",
                    symbol: "in",
                    scale: .linear(0.0254),
                    aliases: ["in", "inch", "inches"]
                ),
                NamedDimension(
                    id: "typo.mm",
                    name: "Millimeters (mm)",
                    symbol: "mm",
                    scale: .linear(0.001),
                    aliases: ["mm", "millimeter", "millimeters"]
                ),
                NamedDimension(
                    id: "typo.cm",
                    name: "Centimeters (cm)",
                    symbol: "cm",
                    scale: .linear(0.01),
                    aliases: ["cm", "centimeter", "centimeters"]
                )
            ]
        }
    }

    func crossStandardUnits(primaryMode: DigitalStorageMode) -> [NamedDimension] {
        guard self == .digitalStorage else {
            return units(mode: primaryMode)
        }
        let primaryUnits = units(mode: primaryMode)
        let alternateMode: DigitalStorageMode = (primaryMode == .siDecimal) ? .binaryIEC : .siDecimal
        let alternateUnits = units(mode: alternateMode).filter {
            $0.id != "storage.b" && $0.id != "storage.B"
        }
        return primaryUnits + alternateUnits
    }

    func unitIndex(
        matchingStoredName storedName: String,
        mode: DigitalStorageMode = .siDecimal,
        includeCrossStandard: Bool = false
    ) -> Int? {
        let availableUnits = includeCrossStandard
            ? crossStandardUnits(primaryMode: mode)
            : units(mode: mode)

        if let exactIndex = availableUnits.firstIndex(where: { $0.name == storedName || $0.id == storedName }) {
            return exactIndex
        }

        if self == .digitalStorage {
            let legacyDigitalStorageMap: [String: Int] = [
                "Kilobytes/Kibibytes": 2,
                "Megabytes/Mebibytes": 3,
                "Gigabytes/Gibibytes": 4,
                "Terabytes/Tebibytes": 5,
                "Petabytes/Pebibytes": 6
            ]
            if let legacyIndex = legacyDigitalStorageMap[storedName],
               availableUnits.indices.contains(legacyIndex) {
                return legacyIndex
            }
        }

        return nil
    }
}

struct NamedDimension: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let symbol: String
    let scale: UnitScale
    let aliases: [String]

    var baseValue: Double {
        switch scale {
        case .linear(let factor):
            return factor
        case .temperature:
            return 0.0
        }
    }

    var isTemperature: Bool {
        if case .temperature = scale {
            return true
        }
        return false
    }

    init(
        id: String,
        name: String,
        symbol: String,
        scale: UnitScale,
        aliases: [String] = []
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.scale = scale
        self.aliases = aliases
    }

    init(name: String, symbol: String, baseValue: Double, isTemperature: Bool = false) {
        self.name = name
        self.symbol = symbol

        if isTemperature {
            let lowerName = name.lowercased()
            let lowerSymbol = symbol.lowercased()
            let inferredScale: TemperatureScale

            if lowerName.contains("celsius") || lowerSymbol == "°c" || lowerSymbol == "c" {
                inferredScale = .celsius
                self.id = "temp.c"
            } else if lowerName.contains("fahrenheit") || lowerSymbol == "°f" || lowerSymbol == "f" {
                inferredScale = .fahrenheit
                self.id = "temp.f"
            } else if lowerName.contains("rankine") || lowerSymbol == "°r" || lowerSymbol == "r" {
                inferredScale = .rankine
                self.id = "temp.r"
            } else {
                inferredScale = .kelvin
                self.id = "temp.k"
            }

            self.scale = .temperature(inferredScale)
        } else {
            self.id = name
            self.scale = .linear(baseValue)
        }

        self.aliases = Array(Set([name.lowercased(), symbol.lowercased()])).sorted()
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: NamedDimension, rhs: NamedDimension) -> Bool {
        lhs.id == rhs.id
    }
}

struct ConversionRecord: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    let category: String
    let fromValue: String
    let fromUnit: String
    let toValue: String
    let toUnit: String
    let timestamp: Date
    let fromUnitID: String?
    let toUnitID: String?
    let storageModeRawValue: String?

    nonisolated init(
        id: UUID = UUID(),
        category: String,
        fromValue: String,
        fromUnit: String,
        toValue: String,
        toUnit: String,
        timestamp: Date,
        fromUnitID: String? = nil,
        toUnitID: String? = nil,
        storageModeRawValue: String? = nil
    ) {
        self.id = id
        self.category = category
        self.fromValue = fromValue
        self.fromUnit = fromUnit
        self.toValue = toValue
        self.toUnit = toUnit
        self.timestamp = timestamp
        self.fromUnitID = fromUnitID
        self.toUnitID = toUnitID
        self.storageModeRawValue = storageModeRawValue
    }

    nonisolated var formattedEquation: String {
        let fromDisplay = Self.displayUnitLabel(for: fromUnit)
        let toDisplay = Self.displayUnitLabel(for: toUnit)
        return "\(fromValue) \(fromDisplay) = \(toValue) \(toDisplay)"
    }

    nonisolated private static func displayUnitLabel(for rawUnit: String) -> String {
        let trimmed = rawUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"),
              let openParenIndex = trimmed.lastIndex(of: "("),
              openParenIndex < trimmed.index(before: trimmed.endIndex) else {
            return trimmed
        }

        let symbolStart = trimmed.index(after: openParenIndex)
        let symbolEnd = trimmed.index(before: trimmed.endIndex)
        let extracted = trimmed[symbolStart..<symbolEnd]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return extracted.isEmpty ? trimmed : extracted
    }
}

struct PinnedConversionPair: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    let categoryRawValue: String
    let fromUnitID: String
    let toUnitID: String
    let fromUnitName: String
    let toUnitName: String
    let fromSymbol: String
    let toSymbol: String
    let storageModeRawValue: String
    let createdAt: Date

    nonisolated init(
        id: UUID = UUID(),
        categoryRawValue: String,
        fromUnitID: String,
        toUnitID: String,
        fromUnitName: String,
        toUnitName: String,
        fromSymbol: String,
        toSymbol: String,
        storageModeRawValue: String = DigitalStorageMode.siDecimal.rawValue,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.categoryRawValue = categoryRawValue
        self.fromUnitID = fromUnitID
        self.toUnitID = toUnitID
        self.fromUnitName = fromUnitName
        self.toUnitName = toUnitName
        self.fromSymbol = fromSymbol
        self.toSymbol = toSymbol
        self.storageModeRawValue = storageModeRawValue
        self.createdAt = createdAt
    }

    nonisolated var pairSignature: String {
        "\(categoryRawValue)|\(storageModeRawValue)|\(fromUnitID)->\(toUnitID)"
    }
}

struct CategoryUnitPreference: Codable, Equatable, Hashable, Sendable {
    let fromUnitID: String
    let toUnitID: String
    let storageModeRawValue: String?

    nonisolated init(
        fromUnitID: String,
        toUnitID: String,
        storageModeRawValue: String? = nil
    ) {
        self.fromUnitID = fromUnitID
        self.toUnitID = toUnitID
        self.storageModeRawValue = storageModeRawValue
    }
}

struct UnitConverterPreferences: Codable, Equatable, Sendable {
    var lastSelectedCategoryRawValue: String?
    var digitalStorageModeRawValue: String
    var decimalPrecision: Int
    var typographyBasePx: Double
    var categoryUnits: [String: CategoryUnitPreference]

    nonisolated init(
        lastSelectedCategoryRawValue: String? = nil,
        digitalStorageModeRawValue: String = DigitalStorageMode.siDecimal.rawValue,
        decimalPrecision: Int = 2,
        typographyBasePx: Double = 16.0,
        categoryUnits: [String: CategoryUnitPreference] = [:]
    ) {
        self.lastSelectedCategoryRawValue = lastSelectedCategoryRawValue
        self.digitalStorageModeRawValue = digitalStorageModeRawValue
        self.decimalPrecision = decimalPrecision
        self.typographyBasePx = typographyBasePx
        self.categoryUnits = categoryUnits
    }

    nonisolated static let `default` = UnitConverterPreferences()

    private enum CodingKeys: String, CodingKey {
        case lastSelectedCategoryRawValue
        case digitalStorageModeRawValue
        case decimalPrecision
        case typographyBasePx
        case categoryUnits
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.lastSelectedCategoryRawValue = try container.decodeIfPresent(
            String.self,
            forKey: .lastSelectedCategoryRawValue
        )
        self.digitalStorageModeRawValue = try container.decodeIfPresent(
            String.self,
            forKey: .digitalStorageModeRawValue
        ) ?? DigitalStorageMode.siDecimal.rawValue
        self.decimalPrecision = try container.decodeIfPresent(
            Int.self,
            forKey: .decimalPrecision
        ) ?? 2
        self.typographyBasePx = try container.decodeIfPresent(
            Double.self,
            forKey: .typographyBasePx
        ) ?? 16.0
        self.categoryUnits = try container.decodeIfPresent(
            [String: CategoryUnitPreference].self,
            forKey: .categoryUnits
        ) ?? [:]
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(lastSelectedCategoryRawValue, forKey: .lastSelectedCategoryRawValue)
        try container.encode(digitalStorageModeRawValue, forKey: .digitalStorageModeRawValue)
        try container.encode(decimalPrecision, forKey: .decimalPrecision)
        try container.encode(typographyBasePx, forKey: .typographyBasePx)
        try container.encode(categoryUnits, forKey: .categoryUnits)
    }
}

struct UnitConverterSnapshot: Equatable, Sendable {
    let category: ConversionCategory
    let digitalStorageMode: DigitalStorageMode
    let fromUnitIndex: Int
    let toUnitIndex: Int
    let fromValueString: String
    let decimalPrecision: Int
    let typographyBasePx: Double
    let toValueString: String
    let activeInputSideIsTarget: Bool

    nonisolated init(
        category: ConversionCategory,
        digitalStorageMode: DigitalStorageMode,
        fromUnitIndex: Int,
        toUnitIndex: Int,
        fromValueString: String,
        decimalPrecision: Int,
        typographyBasePx: Double = 16.0,
        toValueString: String = "",
        activeInputSideIsTarget: Bool = false
    ) {
        self.category = category
        self.digitalStorageMode = digitalStorageMode
        self.fromUnitIndex = fromUnitIndex
        self.toUnitIndex = toUnitIndex
        self.fromValueString = fromValueString
        self.decimalPrecision = decimalPrecision
        self.typographyBasePx = typographyBasePx
        self.toValueString = toValueString
        self.activeInputSideIsTarget = activeInputSideIsTarget
    }
}
