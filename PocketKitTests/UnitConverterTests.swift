import XCTest
@testable import PocketKitCore

final class UnitConverterTests: XCTestCase {

    private let service = UnitConversionService.shared
    private let formulaService = UnitFormulaAndCompoundService.shared

    private func unit(
        _ name: String,
        in category: ConversionCategory,
        mode: DigitalStorageMode = .siDecimal
    ) -> NamedDimension {
        guard let found = category.units(mode: mode).first(where: { $0.name == name }) else {
            fatalError("Missing unit '\(name)' in category '\(category.rawValue)'")
        }
        return found
    }

    private func convert(
        _ value: Double,
        from: String,
        to: String,
        category: ConversionCategory,
        mode: DigitalStorageMode = .siDecimal,
        typographyBasePx: Double = 16.0
    ) -> Double {
        service.convert(
            value: value,
            from: unit(from, in: category, mode: mode),
            to: unit(to, in: category, mode: mode),
            typographyBasePx: typographyBasePx
        )
    }

    @MainActor
    private func setUnits(_ vm: UnitConverterViewModel, fromName: String, toName: String) {
        vm.fromUnitIndex = vm.currentUnits.firstIndex { $0.name == fromName }!
        vm.toUnitIndex = vm.currentUnits.firstIndex { $0.name == toName }!
    }

    // MARK: - 1. All 15 Categories Integrity

    func testAllFifteenCategoriesHaveUnitsAndPreservedRawValues() {
        XCTAssertEqual(ConversionCategory.allCases.count, 15)
        for category in ConversionCategory.allCases {
            XCTAssertFalse(category.units().isEmpty, "\(category.rawValue) must define units")
        }
        XCTAssertEqual(ConversionCategory.length.rawValue, "Length")
        XCTAssertEqual(ConversionCategory.weight.rawValue, "Weight")
        XCTAssertEqual(ConversionCategory.temperature.rawValue, "Temperature")
        XCTAssertEqual(ConversionCategory.digitalStorage.rawValue, "Digital Storage")
        XCTAssertEqual(ConversionCategory.area.rawValue, "Area")
        XCTAssertEqual(ConversionCategory.volume.rawValue, "Volume")
        XCTAssertEqual(ConversionCategory.time.rawValue, "Time")
        XCTAssertEqual(ConversionCategory.speed.rawValue, "Speed")
        XCTAssertEqual(ConversionCategory.dataTransfer.rawValue, "Data Rate")
        XCTAssertEqual(ConversionCategory.pressure.rawValue, "Pressure")
        XCTAssertEqual(ConversionCategory.energy.rawValue, "Energy")
        XCTAssertEqual(ConversionCategory.power.rawValue, "Power")
        XCTAssertEqual(ConversionCategory.angle.rawValue, "Angle")
        XCTAssertEqual(ConversionCategory.frequency.rawValue, "Frequency")
        XCTAssertEqual(ConversionCategory.typography.rawValue, "CSS & Print")
    }

    func testAllCategoriesHaveNonEmptyIconsAndValidIdentifiers() {
        for category in ConversionCategory.allCases {
            XCTAssertFalse(category.icon.isEmpty, "\(category.rawValue) must define an SF Symbol icon")
            XCTAssertEqual(category.id, category.rawValue)
        }
    }

    func testAllCategoriesHaveValidGroupAssignments() {
        let everyday: Set<ConversionCategory> = [.length, .weight, .temperature, .area, .volume, .time, .speed]
        let science: Set<ConversionCategory> = [.pressure, .energy, .power, .angle, .frequency]
        let computing: Set<ConversionCategory> = [.digitalStorage, .dataTransfer, .typography]

        XCTAssertEqual(ConversionCategoryGroup.allCases.count, 3)
        for group in ConversionCategoryGroup.allCases {
            XCTAssertEqual(group.id, group.rawValue)
        }

        for category in ConversionCategory.allCases {
            if everyday.contains(category) {
                XCTAssertEqual(category.group, .everyday)
            } else if science.contains(category) {
                XCTAssertEqual(category.group, .science)
            } else if computing.contains(category) {
                XCTAssertEqual(category.group, .computing)
            } else {
                XCTFail("Unexpected category \(category.rawValue) without verified group")
            }
        }
    }

    func testAllUnitIDsAreUniqueWithinAndAcrossCategories() {
        var globalSIIDs = Set<String>()
        for category in ConversionCategory.allCases {
            let siUnits = category.units(mode: .siDecimal)
            let siIDs = siUnits.map(\.id)
            XCTAssertEqual(Set(siIDs).count, siIDs.count, "Duplicate unit ID in \(category.rawValue)")
            for id in siIDs {
                XCTAssertTrue(globalSIIDs.insert(id).inserted, "Global unit ID collision for '\(id)'")
            }
        }

        let iecUnits = ConversionCategory.digitalStorage.units(mode: .binaryIEC)
        let iecIDs = iecUnits.map(\.id)
        XCTAssertEqual(Set(iecIDs).count, iecIDs.count, "Duplicate unit ID in Digital Storage IEC mode")
    }

    func testAllUnitsDefineNonEmptyMetadataAndAliases() {
        for category in ConversionCategory.allCases {
            let modes: [DigitalStorageMode] = category == .digitalStorage ? DigitalStorageMode.allCases : [.siDecimal]
            for mode in modes {
                for dimension in category.units(mode: mode) {
                    XCTAssertFalse(dimension.id.isEmpty, "Empty ID in \(category.rawValue)")
                    XCTAssertFalse(dimension.name.isEmpty, "Empty name in \(category.rawValue)")
                    XCTAssertFalse(dimension.symbol.isEmpty, "Empty symbol for \(dimension.id)")
                    XCTAssertFalse(dimension.aliases.isEmpty, "Empty aliases for \(dimension.id)")
                }
            }
        }
    }

    func testIdentityConversionInEveryCategoryReturnsExactValue() {
        let sampleValue = 42.123456789
        for category in ConversionCategory.allCases {
            let modes: [DigitalStorageMode] = category == .digitalStorage ? DigitalStorageMode.allCases : [.siDecimal]
            for mode in modes {
                for dimension in category.units(mode: mode) {
                    let result = service.convert(value: sampleValue, from: dimension, to: dimension)
                    XCTAssertEqual(result, sampleValue, "\(category.rawValue) identity drift for \(dimension.id)")
                }
            }
        }
    }

    func testLengthFirstElevenUnitsPreserveExpectedOrder() {
        let lengthUnits = ConversionCategory.length.units()
        XCTAssertGreaterThanOrEqual(lengthUnits.count, 11)
        XCTAssertEqual(lengthUnits[0].name, "Nanometers (nm)")
        XCTAssertEqual(lengthUnits[1].name, "Micrometers (µm)")
        XCTAssertEqual(lengthUnits[2].name, "Millimeters (mm)")
        XCTAssertEqual(lengthUnits[3].name, "Centimeters (cm)")
        XCTAssertEqual(lengthUnits[4].name, "Meters (m)")
        XCTAssertEqual(lengthUnits[5].name, "Kilometers (km)")
        XCTAssertEqual(lengthUnits[6].name, "Inches (in)")
        XCTAssertEqual(lengthUnits[7].name, "Feet (ft)")
        XCTAssertEqual(lengthUnits[8].name, "Yards (yd)")
        XCTAssertEqual(lengthUnits[9].name, "Miles (mi)")
        XCTAssertEqual(lengthUnits[10].name, "Nautical Miles (nmi)")
    }

    // MARK: - 2. Original Categories & Additions

    func testLengthConversions() {
        XCTAssertEqual(convert(1, from: "Kilometers (km)", to: "Meters (m)", category: .length), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1000, from: "Meters (m)", to: "Kilometers (km)", category: .length), 1, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Centimeters (cm)", category: .length), 2.54, accuracy: 1e-12)
        XCTAssertEqual(convert(12, from: "Inches (in)", to: "Feet (ft)", category: .length), 1, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Nautical Miles (nmi)", to: "Meters (m)", category: .length), 1852, accuracy: 1e-9)
    }

    func testWeightConversions() {
        XCTAssertEqual(convert(1, from: "Kilograms (kg)", to: "Grams (g)", category: .weight), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Pounds (lb)", to: "Kilograms (kg)", category: .weight), 0.45359237, accuracy: 1e-12)
        XCTAssertEqual(convert(1000, from: "Grams (g)", to: "Kilograms (kg)", category: .weight), 1, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Stones (st)", to: "Pounds (lb)", category: .weight), 14, accuracy: 1e-12)
    }

    func testWeightUSShortTonConversions() {
        XCTAssertEqual(convert(1, from: "US Short Tons (ton)", to: "Kilograms (kg)", category: .weight), 907.18474, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "US Short Tons (ton)", to: "Pounds (lb)", category: .weight), 2000, accuracy: 1e-9)
    }

    func testAreaConversions() {
        XCTAssertEqual(convert(1, from: "Hectares (ha)", to: "Square Meters (m²)", category: .area), 10_000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Acres (ac)", to: "Square Meters (m²)", category: .area), 4046.8564224, accuracy: 1e-6)
        XCTAssertEqual(convert(10_000, from: "Square Centimeters (cm²)", to: "Square Meters (m²)", category: .area), 1, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Square Miles (mi²)", to: "Acres (ac)", category: .area), 640, accuracy: 1e-9)
    }

    func testVolumeConversions() {
        XCTAssertEqual(convert(1, from: "Liters (L)", to: "Milliliters (mL)", category: .volume), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Cubic Meters (m³)", to: "Liters (L)", category: .volume), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Gallons (gal)", to: "Liters (L)", category: .volume), 3.785411784, accuracy: 1e-12)
    }

    func testVolumeImperialPintAndGallonConversions() {
        XCTAssertEqual(convert(1, from: "Imperial Gallons (imp gal)", to: "Liters (L)", category: .volume), 4.54609, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Imperial Pints (imp pt)", to: "Liters (L)", category: .volume), 0.56826125, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Imperial Gallons (imp gal)", to: "Imperial Pints (imp pt)", category: .volume), 8, accuracy: 1e-12)
    }

    // MARK: - 3. Digital Storage SI vs Binary IEC

    func testDigitalStorageSIUses1000() {
        XCTAssertEqual(convert(1, from: "Kilobytes (KB)", to: "Bytes (B)", category: .digitalStorage, mode: .siDecimal), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Megabytes (MB)", to: "Bytes (B)", category: .digitalStorage, mode: .siDecimal), 1_000_000, accuracy: 1e-6)
        XCTAssertEqual(convert(1, from: "Gigabytes (GB)", to: "Megabytes (MB)", category: .digitalStorage, mode: .siDecimal), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(8, from: "Bits (b)", to: "Bytes (B)", category: .digitalStorage, mode: .siDecimal), 1, accuracy: 1e-12)
    }

    func testDigitalStorageBinaryUses1024() {
        XCTAssertEqual(convert(1, from: "Kibibytes (KiB)", to: "Bytes (B)", category: .digitalStorage, mode: .binaryIEC), 1024, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Mebibytes (MiB)", to: "Bytes (B)", category: .digitalStorage, mode: .binaryIEC), 1_048_576, accuracy: 1e-6)
        XCTAssertEqual(convert(1, from: "Gibibytes (GiB)", to: "Mebibytes (MiB)", category: .digitalStorage, mode: .binaryIEC), 1024, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Tebibytes (TiB)", to: "Gibibytes (GiB)", category: .digitalStorage, mode: .binaryIEC), 1024, accuracy: 1e-9)
    }

    func testDigitalStorageUnitNamesDifferByMode() {
        let si = ConversionCategory.digitalStorage.units(mode: .siDecimal)
        let iec = ConversionCategory.digitalStorage.units(mode: .binaryIEC)

        XCTAssertEqual(si.first { $0.symbol == "KB" }?.name, "Kilobytes (KB)")
        XCTAssertEqual(si.first { $0.symbol == "MB" }?.name, "Megabytes (MB)")
        XCTAssertEqual(si.first { $0.symbol == "GB" }?.name, "Gigabytes (GB)")
        XCTAssertEqual(si.first { $0.symbol == "TB" }?.name, "Terabytes (TB)")

        XCTAssertEqual(iec.first { $0.symbol == "KiB" }?.name, "Kibibytes (KiB)")
        XCTAssertEqual(iec.first { $0.symbol == "MiB" }?.name, "Mebibytes (MiB)")
        XCTAssertEqual(iec.first { $0.symbol == "GiB" }?.name, "Gibibytes (GiB)")
        XCTAssertEqual(iec.first { $0.symbol == "TiB" }?.name, "Tebibytes (TiB)")

        XCTAssertNotEqual(si.map(\.baseValue), iec.map(\.baseValue))
    }

    func testLargeAndSmallPrecision() {
        XCTAssertEqual(
            convert(1.123456789, from: "Kilometers (km)", to: "Meters (m)", category: .length),
            1123.456789,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            convert(1, from: "Nanometers (nm)", to: "Kilometers (km)", category: .length),
            1e-12,
            accuracy: 1e-15
        )
        XCTAssertEqual(
            convert(1, from: "Terabytes (TB)", to: "Bits (b)", category: .digitalStorage, mode: .siDecimal),
            8e12,
            accuracy: 1e-3
        )
        XCTAssertEqual(
            convert(0.1, from: "Meters (m)", to: "Millimeters (mm)", category: .length),
            100,
            accuracy: 1e-12
        )
    }

    // MARK: - 4. All 9 New Offline Categories

    func testTimeStandardConversions() {
        XCTAssertEqual(convert(1, from: "Days (day)", to: "Seconds (s)", category: .time), 86_400, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Weeks (wk)", to: "Days (day)", category: .time), 7, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Hours (hr)", to: "Seconds (s)", category: .time), 3_600, accuracy: 1e-9)
    }

    func testTimeSubsecondAndCalendarConversions() {
        XCTAssertEqual(convert(1, from: "Seconds (s)", to: "Nanoseconds (ns)", category: .time), 1e9, accuracy: 1e-3)
        XCTAssertEqual(convert(1, from: "Milliseconds (ms)", to: "Microseconds (µs)", category: .time), 1_000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Years (yr)", to: "Days (day)", category: .time), 365.2425, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Months (mo)", to: "Days (day)", category: .time), 30.436875, accuracy: 1e-9)
    }

    func testSpeedConversions() {
        XCTAssertEqual(convert(1, from: "Meters per Second (m/s)", to: "Kilometers per Hour (km/h)", category: .speed), 3.6, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Knots (kn)", to: "Kilometers per Hour (km/h)", category: .speed), 1.852, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Mach (Mach)", to: "Meters per Second (m/s)", category: .speed), 340.29, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Miles per Hour (mph)", to: "Kilometers per Hour (km/h)", category: .speed), 1.609344, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Feet per Second (ft/s)", to: "Meters per Second (m/s)", category: .speed), 0.3048, accuracy: 1e-12)
    }

    func testDataRateConversions() {
        XCTAssertEqual(convert(100, from: "Megabits per Second (Mbps)", to: "Megabytes per Second (MB/s)", category: .dataTransfer), 12.5, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Gigabits per Second (Gbps)", to: "Megabits per Second (Mbps)", category: .dataTransfer), 1_000, accuracy: 1e-9)
        XCTAssertEqual(convert(8, from: "Bits per Second (bps)", to: "Bytes per Second (B/s)", category: .dataTransfer), 1, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Terabits per Second (Tbps)", to: "Gigabytes per Second (GB/s)", category: .dataTransfer), 125, accuracy: 1e-9)
    }

    func testPressureConversions() {
        XCTAssertEqual(convert(1, from: "Atmospheres (atm)", to: "Kilopascals (kPa)", category: .pressure), 101.325, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Bars (bar)", to: "Kilopascals (kPa)", category: .pressure), 100, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Atmospheres (atm)", to: "Pounds per Square Inch (psi)", category: .pressure), 14.695948775, accuracy: 1e-6)
        XCTAssertEqual(convert(1, from: "Bars (bar)", to: "Millibars (mbar)", category: .pressure), 1_000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Megapascals (MPa)", to: "Pascals (Pa)", category: .pressure), 1_000_000, accuracy: 1e-6)
    }

    func testEnergyConversions() {
        XCTAssertEqual(convert(1, from: "Kilowatt-Hours (kWh)", to: "Megajoules (MJ)", category: .energy), 3.6, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Kilocalories (kcal)", to: "Joules (J)", category: .energy), 4_184, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Watt-Hours (Wh)", to: "Joules (J)", category: .energy), 3_600, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Kilocalories (kcal)", to: "Calories (cal)", category: .energy), 1_000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "British Thermal Units (BTU)", to: "Joules (J)", category: .energy), 1055.05585262, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Electronvolts (eV)", to: "Joules (J)", category: .energy), 1.602176634e-19, accuracy: 1e-30)
    }

    func testPowerConversions() {
        XCTAssertEqual(convert(1, from: "Kilowatts (kW)", to: "Watts (W)", category: .power), 1_000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Horsepower (hp)", to: "Watts (W)", category: .power), 745.69987, accuracy: 1e-5)
        XCTAssertEqual(convert(1, from: "Metric Horsepower (PS)", to: "Watts (W)", category: .power), 735.49875, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Megawatts (MW)", to: "Milliwatts (mW)", category: .power), 1e9, accuracy: 1e-3)
    }

    func testAngleConversions() {
        XCTAssertEqual(convert(180, from: "Degrees (°)", to: "Radians (rad)", category: .angle), .pi, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Turns (rev)", to: "Degrees (°)", category: .angle), 360, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Turns (rev)", to: "Gradians (grad)", category: .angle), 400, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Degrees (°)", to: "Arcminutes (′)", category: .angle), 60, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Degrees (°)", to: "Arcseconds (″)", category: .angle), 3_600, accuracy: 1e-12)
    }

    func testFrequencyConversions() {
        XCTAssertEqual(convert(60, from: "Revolutions per Minute (RPM)", to: "Hertz (Hz)", category: .frequency), 1, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Gigahertz (GHz)", to: "Megahertz (MHz)", category: .frequency), 1_000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Kilohertz (kHz)", to: "Hertz (Hz)", category: .frequency), 1_000, accuracy: 1e-9)
    }

    func testTypographyDefaultBase16PxConversions() {
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Pixels (px)", category: .typography), 96, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Points (pt)", category: .typography), 72, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Picas (pc)", category: .typography), 6, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Root em (rem)", category: .typography), 6, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Root em (rem)", to: "Pixels (px)", category: .typography), 16, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Centimeters (cm)", category: .typography), 2.54, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Millimeters (mm)", category: .typography), 25.4, accuracy: 1e-12)
    }

    func testTypographyCustomBasePxConversionAndFallback() {
        XCTAssertEqual(
            convert(1, from: "Inches (in)", to: "Root em (rem)", category: .typography, typographyBasePx: 10.0),
            9.6,
            accuracy: 1e-12
        )
        XCTAssertEqual(
            convert(1, from: "Root em (rem)", to: "Pixels (px)", category: .typography, typographyBasePx: 10.0),
            10.0,
            accuracy: 1e-12
        )
        // Non-positive base px safely falls back to default 16 px.
        XCTAssertEqual(
            convert(1, from: "Inches (in)", to: "Root em (rem)", category: .typography, typographyBasePx: 0.0),
            6.0,
            accuracy: 1e-12
        )
        XCTAssertEqual(
            convert(1, from: "Inches (in)", to: "Root em (rem)", category: .typography, typographyBasePx: -8.0),
            6.0,
            accuracy: 1e-12
        )
    }

    // MARK: - 5. Temperature, Rankine, Absolute Zero & Noise Cleaning

    func testTemperatureConversions() {
        XCTAssertEqual(convert(0, from: "Celsius (°C)", to: "Fahrenheit (°F)", category: .temperature), 32, accuracy: 1e-12)
        XCTAssertEqual(convert(100, from: "Celsius (°C)", to: "Fahrenheit (°F)", category: .temperature), 212, accuracy: 1e-12)
        XCTAssertEqual(convert(0, from: "Celsius (°C)", to: "Kelvin (K)", category: .temperature), 273.15, accuracy: 1e-12)
        XCTAssertEqual(convert(32, from: "Fahrenheit (°F)", to: "Celsius (°C)", category: .temperature), 0, accuracy: 1e-12)
        XCTAssertEqual(convert(273.15, from: "Kelvin (K)", to: "Celsius (°C)", category: .temperature), 0, accuracy: 1e-12)
    }

    func testNegativeFortyCelsiusEqualsNegativeFortyFahrenheit() {
        XCTAssertEqual(convert(-40, from: "Celsius (°C)", to: "Fahrenheit (°F)", category: .temperature), -40, accuracy: 1e-12)
        XCTAssertEqual(convert(-40, from: "Fahrenheit (°F)", to: "Celsius (°C)", category: .temperature), -40, accuracy: 1e-12)
    }

    func testRankineTemperatureConversions() {
        XCTAssertEqual(convert(0, from: "Rankine (°R)", to: "Kelvin (K)", category: .temperature), 0, accuracy: 1e-12)
        XCTAssertEqual(convert(491.67, from: "Rankine (°R)", to: "Celsius (°C)", category: .temperature), 0, accuracy: 1e-12)
        XCTAssertEqual(convert(671.67, from: "Rankine (°R)", to: "Celsius (°C)", category: .temperature), 100, accuracy: 1e-12)
        XCTAssertEqual(convert(0, from: "Celsius (°C)", to: "Rankine (°R)", category: .temperature), 491.67, accuracy: 1e-12)
        XCTAssertEqual(convert(0, from: "Fahrenheit (°F)", to: "Rankine (°R)", category: .temperature), 459.67, accuracy: 1e-12)
        XCTAssertEqual(convert(100, from: "Kelvin (K)", to: "Rankine (°R)", category: .temperature), 180, accuracy: 1e-12)
    }

    func testAbsoluteZeroBoundaryConversionsHaveNoOffsetNoise() {
        XCTAssertEqual(convert(-273.15, from: "Celsius (°C)", to: "Kelvin (K)", category: .temperature), 0.0)
        XCTAssertEqual(convert(-459.67, from: "Fahrenheit (°F)", to: "Kelvin (K)", category: .temperature), 0.0)
        XCTAssertEqual(convert(491.67, from: "Rankine (°R)", to: "Celsius (°C)", category: .temperature), 0.0)
    }

    func testIsBelowAbsoluteZeroAcrossAllFourTemperatureScales() {
        let celsius = unit("Celsius (°C)", in: .temperature)
        let fahrenheit = unit("Fahrenheit (°F)", in: .temperature)
        let kelvin = unit("Kelvin (K)", in: .temperature)
        let rankine = unit("Rankine (°R)", in: .temperature)
        let meters = unit("Meters (m)", in: .length)

        XCTAssertFalse(service.isBelowAbsoluteZero(value: -273.15, unit: celsius))
        XCTAssertTrue(service.isBelowAbsoluteZero(value: -273.16, unit: celsius))

        XCTAssertFalse(service.isBelowAbsoluteZero(value: -459.67, unit: fahrenheit))
        XCTAssertTrue(service.isBelowAbsoluteZero(value: -459.68, unit: fahrenheit))

        XCTAssertFalse(service.isBelowAbsoluteZero(value: 0.0, unit: kelvin))
        XCTAssertTrue(service.isBelowAbsoluteZero(value: -0.001, unit: kelvin))

        XCTAssertFalse(service.isBelowAbsoluteZero(value: 0.0, unit: rankine))
        XCTAssertTrue(service.isBelowAbsoluteZero(value: -0.001, unit: rankine))

        XCTAssertFalse(service.isBelowAbsoluteZero(value: -1000.0, unit: meters))
        XCTAssertFalse(service.isBelowAbsoluteZero(value: .nan, unit: kelvin))
    }

    func testCleanFloatingPointNoiseNormalizesNegativeZeroAndPreservesSmallValues() {
        let cleanedZero = service.cleanFloatingPointNoise(-0.0)
        XCTAssertEqual(cleanedZero, 0.0)
        XCTAssertEqual(cleanedZero.sign, .plus)

        XCTAssertEqual(service.cleanFloatingPointNoise(1e-15), 1e-15)
        XCTAssertEqual(service.cleanFloatingPointNoise(-1e-15), -1e-15)
        XCTAssertEqual(service.cleanFloatingPointNoise(1.0 + 1e-13), 1.0)
        XCTAssertEqual(service.cleanFloatingPointNoise(1000.0 - 5e-10), 1000.0)
        XCTAssertTrue(service.cleanFloatingPointNoise(.nan).isNaN)
        XCTAssertEqual(service.cleanFloatingPointNoise(.infinity), .infinity)
    }

    func testIncompatibleTemperatureAndLinearConversionReturnsNaN() {
        let celsius = unit("Celsius (°C)", in: .temperature)
        let meters = unit("Meters (m)", in: .length)

        XCTAssertTrue(service.convert(value: 25, from: celsius, to: meters).isNaN)
        XCTAssertTrue(service.convert(value: 25, from: meters, to: celsius).isNaN)
    }

    func testLegacyNamedDimensionInitializerInfersTemperatureAndLinearScales() {
        let legacyCelsius = NamedDimension(name: "Celsius (°C)", symbol: "°C", baseValue: 0, isTemperature: true)
        XCTAssertEqual(legacyCelsius.id, "temp.c")
        XCTAssertEqual(legacyCelsius.scale, .temperature(.celsius))
        XCTAssertTrue(legacyCelsius.isTemperature)

        let legacyRankine = NamedDimension(name: "Rankine (°R)", symbol: "°R", baseValue: 0, isTemperature: true)
        XCTAssertEqual(legacyRankine.id, "temp.r")
        XCTAssertEqual(legacyRankine.scale, .temperature(.rankine))

        let legacyLinear = NamedDimension(name: "Custom Unit", symbol: "cu", baseValue: 2.5)
        XCTAssertEqual(legacyLinear.baseValue, 2.5)
        XCTAssertFalse(legacyLinear.isTemperature)
    }

    // MARK: - 6. Legacy History Compatibility

    func testUnitIndexMatchingStoredNameForModernAndLegacySIStorage() {
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Kilobytes (KB)", mode: .siDecimal), 2)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "storage.gb_si", mode: .siDecimal), 4)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Kilobytes/Kibibytes", mode: .siDecimal), 2)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Megabytes/Mebibytes", mode: .siDecimal), 3)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Gigabytes/Gibibytes", mode: .siDecimal), 4)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Terabytes/Tebibytes", mode: .siDecimal), 5)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Petabytes/Pebibytes", mode: .siDecimal), 6)
        XCTAssertNil(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Nonexistent Unit", mode: .siDecimal))
    }

    func testUnitIndexMatchingStoredNameForModernAndLegacyIECStorage() {
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Kibibytes (KiB)", mode: .binaryIEC), 2)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "storage.gib_iec", mode: .binaryIEC), 4)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Kilobytes/Kibibytes", mode: .binaryIEC), 2)
        XCTAssertEqual(ConversionCategory.digitalStorage.unitIndex(matchingStoredName: "Gigabytes/Gibibytes", mode: .binaryIEC), 4)
    }

    @MainActor
    func testLoadFromHistoryRestoresLegacyDigitalStorageInSIMode() {
        let vm = UnitConverterViewModel()
        vm.digitalStorageMode = .siDecimal

        let legacyRecord = ConversionRecord(
            category: "Digital Storage",
            fromValue: "2",
            fromUnit: "Kilobytes/Kibibytes",
            toValue: "2,000",
            toUnit: "Bytes (B)",
            timestamp: Date(timeIntervalSince1970: 0)
        )

        vm.loadFromHistory(legacyRecord)

        XCTAssertEqual(vm.selectedCategory, .digitalStorage)
        XCTAssertEqual(vm.fromUnit.name, "Kilobytes (KB)")
        XCTAssertEqual(vm.toUnit.name, "Bytes (B)")
        XCTAssertEqual(vm.fromValueString, "2")
        XCTAssertEqual(vm.toValueString, "2,000")
    }

    @MainActor
    func testLoadFromHistoryRestoresLegacyDigitalStorageInIECMode() {
        let vm = UnitConverterViewModel()
        vm.digitalStorageMode = .binaryIEC

        let legacyRecord = ConversionRecord(
            category: "Digital Storage",
            fromValue: "1",
            fromUnit: "Gigabytes/Gibibytes",
            toValue: "1,024",
            toUnit: "Megabytes/Mebibytes",
            timestamp: Date(timeIntervalSince1970: 0)
        )

        vm.loadFromHistory(legacyRecord)

        XCTAssertEqual(vm.selectedCategory, .digitalStorage)
        XCTAssertEqual(vm.fromUnit.name, "Gibibytes (GiB)")
        XCTAssertEqual(vm.toUnit.name, "Mebibytes (MiB)")
        XCTAssertEqual(vm.fromValueString, "1")
        XCTAssertEqual(vm.toValueString, "1,024")
    }

    // MARK: - 7. UnitExpressionParser

    func testParserOperatorPrecedence() throws {
        XCTAssertEqual(try UnitExpressionParser.evaluate("2 + 3 * 4"), 14, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("10 - 6 / 2"), 7, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("2 + 3 * 4 - 6 / 3"), 12, accuracy: 1e-12)
    }

    func testParserParenthesesOverridePrecedence() throws {
        XCTAssertEqual(try UnitExpressionParser.evaluate("(2 + 3) * 4"), 20, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("((1 + 2) * (3 + 4))"), 21, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("(10 - (2 + 3)) * 2"), 10, accuracy: 1e-12)
    }

    func testParserRightAssociativePowers() throws {
        XCTAssertEqual(try UnitExpressionParser.evaluate("2^3^2"), 512, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("(2^3)^2"), 64, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("2^-2"), 0.25, accuracy: 1e-12)
    }

    func testParserUnaryMinusAndPlus() throws {
        XCTAssertEqual(try UnitExpressionParser.evaluate("-5 + 3"), -2, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("-(2 + 3)"), -5, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("--5"), 5, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("+42"), 42, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("10 * -2"), -20, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("-2^2"), -4, accuracy: 1e-12)
    }

    func testParserUnicodeOperators() throws {
        XCTAssertEqual(try UnitExpressionParser.evaluate("6 × 7"), 42, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("20 ÷ 4"), 5, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("10 − 3"), 7, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("12 × (4 − 1) ÷ 6"), 6, accuracy: 1e-12)
    }

    func testParserScientificNotation() throws {
        XCTAssertEqual(try UnitExpressionParser.evaluate("1.5e3 * 2"), 3_000, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("2.5E-2 + 0.075"), 0.1, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("1e+3"), 1_000, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("1e−2"), 0.01, accuracy: 1e-12)
    }

    func testParserCommaGroupedNumbers() throws {
        XCTAssertEqual(try UnitExpressionParser.evaluate("1,000 + 250"), 1_250, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("1,234,567.5 - 0.5"), 1_234_567, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("1,000 * 2,000"), 2_000_000, accuracy: 1e-9)
    }

    func testParserNormalizesNegativeZero() throws {
        let zero = try UnitExpressionParser.evaluate("-0")
        XCTAssertEqual(zero, 0.0)
        XCTAssertEqual(zero.sign, .plus)

        let productZero = try UnitExpressionParser.evaluate("-0 * 5")
        XCTAssertEqual(productZero, 0.0)
        XCTAssertEqual(productZero.sign, .plus)
    }

    func testParserIsExpressionTrueCases() {
        XCTAssertTrue(UnitExpressionParser.isExpression("2 + 3"))
        XCTAssertTrue(UnitExpressionParser.isExpression("(10 + 5) * 2"))
        XCTAssertTrue(UnitExpressionParser.isExpression("2^8"))
        XCTAssertTrue(UnitExpressionParser.isExpression("1,000 + 250"))
        XCTAssertTrue(UnitExpressionParser.isExpression("-(2 + 3)"))
        XCTAssertTrue(UnitExpressionParser.isExpression("10 ÷ 2"))
        XCTAssertTrue(UnitExpressionParser.isExpression("5' 11\""))
    }

    func testParserIsExpressionFalseCases() {
        XCTAssertFalse(UnitExpressionParser.isExpression(""))
        XCTAssertFalse(UnitExpressionParser.isExpression("   "))
        XCTAssertFalse(UnitExpressionParser.isExpression("42"))
        XCTAssertFalse(UnitExpressionParser.isExpression("-42"))
        XCTAssertFalse(UnitExpressionParser.isExpression("+3.14"))
        XCTAssertFalse(UnitExpressionParser.isExpression("1,000"))
        XCTAssertFalse(UnitExpressionParser.isExpression("1.5e3"))
        XCTAssertFalse(UnitExpressionParser.isExpression("not-an-expression"))
        XCTAssertFalse(UnitExpressionParser.isExpression("1 / 0"))
        XCTAssertFalse(UnitExpressionParser.isExpression("(1 + 2"))
    }

    func testParserParseFeetAndInchesValidFormats() throws {
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("5' 11\"")), 5.0 + 11.0 / 12.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("5 ft 11.5 in")), 5.0 + 11.5 / 12.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("6' 0\"")), 6.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("5′ 6″")), 5.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("6 feet 6 inches")), 6.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("5' 6")), 5.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("1,000 ft 6 in")), 1000.5, accuracy: 1e-12)
    }

    func testParserParseFeetAndInchesRejectsMalformedAndNegativeInches() {
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches(""))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("5'"))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("5' -2\""))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("5' +2\""))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("-5' 2\""))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("5'' 2\""))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("5ft"))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("5' 11\" extra"))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("5 feet 11 meters"))
        XCTAssertNil(UnitExpressionParser.parseFeetAndInches("abc"))
    }

    func testParserThrowsEmptyInput() {
        XCTAssertThrowsError(try UnitExpressionParser.evaluate("")) { error in
            XCTAssertEqual(error as? ExpressionParseError, .emptyInput)
        }
        XCTAssertThrowsError(try UnitExpressionParser.evaluate("   \t\n ")) { error in
            XCTAssertEqual(error as? ExpressionParseError, .emptyInput)
        }
    }

    func testParserThrowsDivisionByZero() {
        XCTAssertThrowsError(try UnitExpressionParser.evaluate("1 / 0")) { error in
            XCTAssertEqual(error as? ExpressionParseError, .divisionByZero)
        }
        XCTAssertThrowsError(try UnitExpressionParser.evaluate("10 / (5 - 5)")) { error in
            XCTAssertEqual(error as? ExpressionParseError, .divisionByZero)
        }
        XCTAssertNil(UnitExpressionParser.parseValue("1 / 0"))
    }

    func testParserThrowsUnmatchedParenthesis() {
        for invalid in ["(2 + 3", "2 + 3)", "((1 + 2)"] {
            XCTAssertThrowsError(try UnitExpressionParser.evaluate(invalid), "Expected unmatchedParenthesis for \(invalid)") { error in
                XCTAssertEqual(error as? ExpressionParseError, .unmatchedParenthesis)
            }
        }
    }

    func testParserThrowsInvalidSyntax() {
        let invalidExpressions = ["()", "2 + * 3", "1.2.3", "1,,000", "1,000,", "1e", "abc", "2 3", "1.2,3"]
        for expr in invalidExpressions {
            XCTAssertThrowsError(try UnitExpressionParser.evaluate(expr), "Expected invalidSyntax for \(expr)") { error in
                if case .invalidSyntax = (error as? ExpressionParseError) {
                    // Expected
                } else {
                    XCTFail("Expected .invalidSyntax for '\(expr)', got \(error)")
                }
            }
        }
    }

    func testParserThrowsNestingTooDeep() {
        let deepParens = String(repeating: "(", count: 33) + "1" + String(repeating: ")", count: 33)
        XCTAssertThrowsError(try UnitExpressionParser.evaluate(deepParens)) { error in
            XCTAssertEqual(error as? ExpressionParseError, .nestingTooDeep)
        }

        let deepPowers = Array(repeating: "2", count: 66).joined(separator: "^")
        XCTAssertThrowsError(try UnitExpressionParser.evaluate(deepPowers)) { error in
            XCTAssertEqual(error as? ExpressionParseError, .nestingTooDeep)
        }
    }

    func testParserThrowsNonFiniteResult() {
        XCTAssertThrowsError(try UnitExpressionParser.evaluate("1e308 * 10")) { error in
            XCTAssertEqual(error as? ExpressionParseError, .nonFiniteResult)
        }
        XCTAssertThrowsError(try UnitExpressionParser.evaluate("10^400")) { error in
            XCTAssertEqual(error as? ExpressionParseError, .nonFiniteResult)
        }
    }

    func testParserInstanceForwardingMatchesStaticAPI() throws {
        let parser = UnitExpressionParser.shared
        XCTAssertEqual(try parser.evaluate("3 * (4 + 5)"), 27, accuracy: 1e-12)
        XCTAssertEqual(parser.parseValue("1,250"), 1_250)
        XCTAssertTrue(parser.isExpression("1 + 2"))
        XCTAssertEqual(try XCTUnwrap(parser.parseFeetAndInches("6' 0\"")), 6.0, accuracy: 1e-12)
    }

    // MARK: - 8. UnitFormulaAndCompoundService

    func testFormulaIdentitySameUnit() {
        let meters = unit("Meters (m)", in: .length)
        let info = formulaService.formula(from: meters, to: meters)
        XCTAssertEqual(info, UnitFormulaInfo(equivalence: "1 m = 1 m", formula: "Same unit (1:1)"))
    }

    func testFormulaLinearMultiplyBy() {
        let km = unit("Kilometers (km)", in: .length)
        let m = unit("Meters (m)", in: .length)
        let info = formulaService.formula(from: km, to: m)
        XCTAssertEqual(info.equivalence, "1 km = 1,000 m")
        XCTAssertEqual(info.formula, "Multiply by 1,000")
    }

    func testFormulaLinearDivideBy() {
        let m = unit("Meters (m)", in: .length)
        let km = unit("Kilometers (km)", in: .length)
        let info = formulaService.formula(from: m, to: km)
        XCTAssertEqual(info.equivalence, "1 m = 0.001 km")
        XCTAssertEqual(info.formula, "Divide by 1,000")
    }

    func testFormulaLinearCustomTypographyBasePx() {
        let inch = unit("Inches (in)", in: .typography)
        let rem = unit("Root em (rem)", in: .typography)

        let defaultInfo = formulaService.formula(from: inch, to: rem)
        XCTAssertEqual(defaultInfo.equivalence, "1 in = 6 rem")
        XCTAssertEqual(defaultInfo.formula, "Multiply by 6")

        let customInfo = formulaService.formula(from: inch, to: rem, typographyBasePx: 10.0)
        XCTAssertEqual(customInfo.equivalence, "1 in = 9.6 rem")
        XCTAssertEqual(customInfo.formula, "Multiply by 9.6")
    }

    func testFormulaLinearScientificFormattingForExtremeFactors() {
        let nm = unit("Nanometers (nm)", in: .length)
        let km = unit("Kilometers (km)", in: .length)
        let info = formulaService.formula(from: nm, to: km)
        XCTAssertEqual(info.equivalence, "1 nm = 1e-12 km")
        XCTAssertEqual(info.formula, "Divide by 1e12")
    }

    func testFormulaIncompatibleTemperatureAndLinear() {
        let celsius = unit("Celsius (°C)", in: .temperature)
        let meters = unit("Meters (m)", in: .length)
        let info = formulaService.formula(from: celsius, to: meters)
        XCTAssertEqual(info, UnitFormulaInfo(equivalence: "—", formula: "Incompatible units"))
    }

    func testFormulaTemperatureCelsiusFahrenheitAndKelvin() {
        let c = unit("Celsius (°C)", in: .temperature)
        let f = unit("Fahrenheit (°F)", in: .temperature)
        let k = unit("Kelvin (K)", in: .temperature)

        XCTAssertEqual(formulaService.formula(from: c, to: f), UnitFormulaInfo(equivalence: "0 °C = 32 °F", formula: "°F = (°C × 9/5) + 32"))
        XCTAssertEqual(formulaService.formula(from: f, to: c), UnitFormulaInfo(equivalence: "32 °F = 0 °C", formula: "°C = (°F − 32) × 5/9"))
        XCTAssertEqual(formulaService.formula(from: c, to: k), UnitFormulaInfo(equivalence: "0 °C = 273.15 K", formula: "K = °C + 273.15"))
        XCTAssertEqual(formulaService.formula(from: k, to: c), UnitFormulaInfo(equivalence: "273.15 K = 0 °C", formula: "°C = K − 273.15"))
        XCTAssertEqual(formulaService.formula(from: f, to: k), UnitFormulaInfo(equivalence: "32 °F = 273.15 K", formula: "K = (°F − 32) × 5/9 + 273.15"))
        XCTAssertEqual(formulaService.formula(from: k, to: f), UnitFormulaInfo(equivalence: "273.15 K = 32 °F", formula: "°F = (K − 273.15) × 9/5 + 32"))
    }

    func testFormulaTemperatureRankineAllPairs() {
        let c = unit("Celsius (°C)", in: .temperature)
        let f = unit("Fahrenheit (°F)", in: .temperature)
        let k = unit("Kelvin (K)", in: .temperature)
        let r = unit("Rankine (°R)", in: .temperature)

        XCTAssertEqual(formulaService.formula(from: c, to: r), UnitFormulaInfo(equivalence: "0 °C = 491.67 °R", formula: "°R = (°C + 273.15) × 9/5"))
        XCTAssertEqual(formulaService.formula(from: r, to: c), UnitFormulaInfo(equivalence: "491.67 °R = 0 °C", formula: "°C = (°R − 491.67) × 5/9"))
        XCTAssertEqual(formulaService.formula(from: f, to: r), UnitFormulaInfo(equivalence: "0 °F = 459.67 °R", formula: "°R = °F + 459.67"))
        XCTAssertEqual(formulaService.formula(from: r, to: f), UnitFormulaInfo(equivalence: "459.67 °R = 0 °F", formula: "°F = °R − 459.67"))
        XCTAssertEqual(formulaService.formula(from: k, to: r), UnitFormulaInfo(equivalence: "1 K = 1.8 °R", formula: "°R = K × 9/5"))
        XCTAssertEqual(formulaService.formula(from: r, to: k), UnitFormulaInfo(equivalence: "1.8 °R = 1 K", formula: "K = °R × 5/9"))
    }

    func testCompoundReadoutLengthFeetAndInches() {
        let cm = unit("Centimeters (cm)", in: .length)
        let readout = formulaService.compoundReadout(value: 180, unit: cm, category: .length)
        XCTAssertEqual(readout, CompoundMeasurement(label: "Feet & Inches", formatted: "5 ft 10.87 in"))
    }

    func testCompoundReadoutWeightPoundsAndOunces() {
        let kg = unit("Kilograms (kg)", in: .weight)
        let readout = formulaService.compoundReadout(value: 2.5, unit: kg, category: .weight)
        XCTAssertEqual(readout, CompoundMeasurement(label: "Pounds & Ounces", formatted: "5 lb 8.18 oz"))
    }

    func testCompoundReadoutTimeDaysHoursMinutesSeconds() {
        let sec = unit("Seconds (s)", in: .time)
        let readout = formulaService.compoundReadout(value: 90_061, unit: sec, category: .time)
        XCTAssertEqual(readout, CompoundMeasurement(label: "Duration", formatted: "1d 1h 1m 1s"))
    }

    func testCompoundReadoutTimeHoursAndMinutesFormats() {
        let sec = unit("Seconds (s)", in: .time)
        XCTAssertEqual(
            formulaService.compoundReadout(value: 3_661, unit: sec, category: .time),
            CompoundMeasurement(label: "Duration", formatted: "1h 1m 1s")
        )
        XCTAssertEqual(
            formulaService.compoundReadout(value: 125.5, unit: sec, category: .time),
            CompoundMeasurement(label: "Duration", formatted: "2m 5.5s")
        )
    }

    func testCompoundReadoutRoundingCarryCases() {
        let ft = unit("Feet (ft)", in: .length)
        XCTAssertEqual(
            formulaService.compoundReadout(value: 5.9999, unit: ft, category: .length),
            CompoundMeasurement(label: "Feet & Inches", formatted: "6 ft 0 in")
        )

        let lb = unit("Pounds (lb)", in: .weight)
        XCTAssertEqual(
            formulaService.compoundReadout(value: 5.9999, unit: lb, category: .weight),
            CompoundMeasurement(label: "Pounds & Ounces", formatted: "6 lb 0 oz")
        )

        let sec = unit("Seconds (s)", in: .time)
        XCTAssertEqual(
            formulaService.compoundReadout(value: 86_399.999, unit: sec, category: .time),
            CompoundMeasurement(label: "Duration", formatted: "1d 0h 0m 0s")
        )
    }

    func testCompoundReadoutReturnsNilForZeroNegativeAndOutOfRange() {
        let cm = unit("Centimeters (cm)", in: .length)
        let ft = unit("Feet (ft)", in: .length)
        let kg = unit("Kilograms (kg)", in: .weight)
        let lb = unit("Pounds (lb)", in: .weight)
        let sec = unit("Seconds (s)", in: .time)

        XCTAssertNil(formulaService.compoundReadout(value: 0, unit: cm, category: .length))
        XCTAssertNil(formulaService.compoundReadout(value: -180, unit: cm, category: .length))
        XCTAssertNil(formulaService.compoundReadout(value: 10, unit: cm, category: .length))
        XCTAssertNil(formulaService.compoundReadout(value: 1_000_000, unit: ft, category: .length))
        XCTAssertNil(formulaService.compoundReadout(value: .nan, unit: ft, category: .length))
        XCTAssertNil(formulaService.compoundReadout(value: .infinity, unit: ft, category: .length))

        XCTAssertNil(formulaService.compoundReadout(value: 0, unit: kg, category: .weight))
        XCTAssertNil(formulaService.compoundReadout(value: -2.5, unit: kg, category: .weight))
        XCTAssertNil(formulaService.compoundReadout(value: 0.1, unit: kg, category: .weight))
        XCTAssertNil(formulaService.compoundReadout(value: 1_000_000, unit: lb, category: .weight))

        XCTAssertNil(formulaService.compoundReadout(value: 0, unit: sec, category: .time))
        XCTAssertNil(formulaService.compoundReadout(value: -120, unit: sec, category: .time))
        XCTAssertNil(formulaService.compoundReadout(value: 59, unit: sec, category: .time))
        XCTAssertNil(formulaService.compoundReadout(value: 3_155_695_200, unit: sec, category: .time))
    }

    func testCompoundReadoutReturnsNilForNonCompoundCategories() {
        let nonCompoundCategories: [ConversionCategory] = [
            .temperature, .digitalStorage, .area, .volume, .speed,
            .dataTransfer, .pressure, .energy, .power, .angle,
            .frequency, .typography
        ]
        for category in nonCompoundCategories {
            let firstUnit = category.units()[0]
            XCTAssertNil(
                formulaService.compoundReadout(value: 500, unit: firstUnit, category: category),
                "\(category.rawValue) should not return a compound readout"
            )
        }
    }

    // MARK: - 9. ViewModel Integration (@MainActor)

    @MainActor
    func testCommaGroupedInputParsesAsThousands() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Meters (m)", toName: "Kilometers (km)")
        vm.fromValueString = "1,000"
        XCTAssertEqual(vm.originValueForTest, 1000.0, accuracy: 0.0)
    }

    @MainActor
    func testCommaGroupedInputConvertsCorrectly() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Meters (m)", toName: "Kilometers (km)")
        vm.fromValueString = "1,000"
        XCTAssertEqual(vm.toValueString, "1")

        vm.fromValueString = "2,500"
        XCTAssertEqual(vm.toValueString, "2.5")
    }

    @MainActor
    func testViewModelTemperatureMinusForty() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .temperature
        setUnits(vm, fromName: "Celsius (°C)", toName: "Fahrenheit (°F)")
        vm.fromValueString = "-40"
        XCTAssertEqual(vm.toValueString, "-40")
        XCTAssertFalse(vm.isBelowAbsoluteZero)

        vm.fromValueString = "-300"
        XCTAssertTrue(vm.isBelowAbsoluteZero)
    }

    @MainActor
    func testViewModelBelowAbsoluteZeroDelegatesForRankine() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .temperature
        setUnits(vm, fromName: "Rankine (°R)", toName: "Kelvin (K)")

        vm.fromValueString = "0"
        XCTAssertFalse(vm.isBelowAbsoluteZero)

        vm.fromValueString = "-1"
        XCTAssertTrue(vm.isBelowAbsoluteZero)
    }

    @MainActor
    func testViewModelDigitalStorageModes() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .digitalStorage
        vm.digitalStorageMode = .siDecimal
        setUnits(vm, fromName: "Kilobytes (KB)", toName: "Bytes (B)")
        vm.fromValueString = "2"
        XCTAssertEqual(vm.toValueString, "2,000")

        vm.digitalStorageMode = .binaryIEC
        setUnits(vm, fromName: "Kibibytes (KiB)", toName: "Bytes (B)")
        vm.fromValueString = "1"
        XCTAssertEqual(vm.toValueString, "1,024")
    }

    @MainActor
    func testHistorySaveAndRestoreBothUnits() throws {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Meters (m)", toName: "Kilometers (km)")
        vm.fromValueString = "2,500"
        XCTAssertEqual(vm.toValueString, "2.5")

        let record = try XCTUnwrap(vm.makeRecord())
        XCTAssertEqual(record.fromUnit, "Meters (m)")
        XCTAssertEqual(record.toUnit, "Kilometers (km)")
        XCTAssertEqual(record.category, "Length")

        let restored = UnitConverterViewModel()
        restored.loadFromHistory(record)
        XCTAssertEqual(restored.selectedCategory, .length)
        XCTAssertEqual(restored.fromUnit.name, record.fromUnit)
        XCTAssertEqual(restored.toUnit.name, record.toUnit)
        XCTAssertEqual(restored.fromValueString, "2,500")
        XCTAssertEqual(restored.toValueString, "2.5")
    }

    func testHistoryRecordCodableRoundTrip() throws {
        let record = ConversionRecord(
            category: "Temperature",
            fromValue: "-40",
            fromUnit: "Celsius (°C)",
            toValue: "-40",
            toUnit: "Fahrenheit (°F)",
            timestamp: Date(timeIntervalSince1970: 0)
        )
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(ConversionRecord.self, from: data)
        XCTAssertEqual(decoded.category, record.category)
        XCTAssertEqual(decoded.fromUnit, record.fromUnit)
        XCTAssertEqual(decoded.toUnit, record.toUnit)
        XCTAssertEqual(decoded.fromValue, record.fromValue)
    }

    @MainActor
    func testMakeRecordRejectsEmptyAndInvalidInput() {
        let vm = UnitConverterViewModel()
        vm.fromValueString = ""
        XCTAssertNil(vm.makeRecord())

        let vm2 = UnitConverterViewModel()
        vm2.fromValueString = "not-a-number"
        XCTAssertNil(vm2.makeRecord())
    }

    @MainActor
    func testFormatValueScalesAndGroups() {
        let vm = UnitConverterViewModel()
        XCTAssertEqual(vm.formatValue(2000), "2,000")
        XCTAssertEqual(vm.formatValue(0.5), "0.5")
        XCTAssertTrue(vm.formatValue(1e13).contains("e"), "very large values use scientific notation")
        XCTAssertEqual(vm.formatValue(.nan), "")
        XCTAssertEqual(vm.formatValue(.infinity), "")
    }

    @MainActor
    func testViewModelExpressionInputUpdatesTargetAndFlag() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Meters (m)", toName: "Centimeters (cm)")

        vm.fromValueString = "(10 + 5) * 2"
        XCTAssertTrue(vm.isExpressionInput)
        XCTAssertEqual(vm.toValueString, "3,000")
        XCTAssertFalse(vm.allConversions.isEmpty)

        vm.fromValueString = "30"
        XCTAssertFalse(vm.isExpressionInput)
        XCTAssertEqual(vm.toValueString, "3,000")
    }

    @MainActor
    func testViewModelConvertFromTargetEvaluatesExpressions() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Meters (m)", toName: "Kilometers (km)")

        vm.toValueString = "1 + 1.5"
        XCTAssertEqual(vm.fromValueString, "2,500")
    }

    @MainActor
    func testViewModelActiveFormulaUpdatesWithSelectedUnits() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Kilometers (km)", toName: "Meters (m)")
        XCTAssertEqual(vm.activeFormula.equivalence, "1 km = 1,000 m")
        XCTAssertEqual(vm.activeFormula.formula, "Multiply by 1,000")

        vm.toUnitIndex = vm.fromUnitIndex
        XCTAssertEqual(vm.activeFormula.formula, "Same unit (1:1)")

        vm.selectedCategory = .temperature
        setUnits(vm, fromName: "Celsius (°C)", toName: "Rankine (°R)")
        XCTAssertEqual(vm.activeFormula.equivalence, "0 °C = 491.67 °R")
        XCTAssertEqual(vm.activeFormula.formula, "°R = (°C + 273.15) × 9/5")
    }

    @MainActor
    func testViewModelActiveCompoundReadoutTracksInputAndCategory() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Centimeters (cm)", toName: "Meters (m)")

        vm.fromValueString = "180"
        XCTAssertEqual(
            vm.activeCompoundReadout,
            CompoundMeasurement(label: "Feet & Inches", formatted: "5 ft 10.87 in")
        )

        vm.fromValueString = "100 + 80"
        XCTAssertEqual(
            vm.activeCompoundReadout,
            CompoundMeasurement(label: "Feet & Inches", formatted: "5 ft 10.87 in")
        )

        vm.fromValueString = "invalid"
        XCTAssertNil(vm.activeCompoundReadout)

        vm.selectedCategory = .temperature
        vm.fromValueString = "100"
        XCTAssertNil(vm.activeCompoundReadout)
    }

    @MainActor
    func testViewModelHistorySelectionHelpers() {
        let vm = UnitConverterViewModel()
        let first = ConversionRecord(category: "Length", fromValue: "1", fromUnit: "Meters (m)", toValue: "100", toUnit: "Centimeters (cm)", timestamp: Date())
        let second = ConversionRecord(category: "Weight", fromValue: "1", fromUnit: "Kilograms (kg)", toValue: "1,000", toUnit: "Grams (g)", timestamp: Date())
        var records = [first, second]

        vm.isEditingHistory = true
        vm.toggleHistorySelection(first.id)
        XCTAssertEqual(vm.selectedHistoryIDs, [first.id])

        vm.selectAllHistory(records)
        XCTAssertEqual(vm.selectedHistoryIDs, [first.id, second.id])

        vm.deselectAllHistory()
        XCTAssertTrue(vm.selectedHistoryIDs.isEmpty)

        vm.selectAllHistory(records)
        vm.deleteSelectedHistory(from: &records)
        XCTAssertTrue(records.isEmpty)
        XCTAssertTrue(vm.selectedHistoryIDs.isEmpty)
        XCTAssertFalse(vm.isEditingHistory)
    }

    // MARK: - 10. Hardening: Strict Thousands Grouping & Shared Value Formatter

    func testParserRejectsMalformedThousandsGroupingAndAcceptsValidGrouping() throws {
        // Valid plain & comma-grouped numbers
        XCTAssertEqual(try UnitExpressionParser.evaluate("1234567"), 1_234_567, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("0.5"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("1,000"), 1_000, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("12,345"), 12_345, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("123,456"), 123_456, accuracy: 1e-12)
        XCTAssertEqual(try UnitExpressionParser.evaluate("1,234,567.89"), 1_234_567.89, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("1,000 ft 6 in")), 1_000.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(UnitExpressionParser.parseFeetAndInches("12345 ft 6 in")), 12_345.5, accuracy: 1e-12)

        // Malformed comma groupings rejected by evaluate
        let malformedNumbers = ["1,5", "1,50", "12,34", "1,2345", "1234,567", "1,00,000"]
        for sample in malformedNumbers {
            XCTAssertThrowsError(
                try UnitExpressionParser.evaluate(sample),
                "Expected malformed thousands grouping error for '\(sample)'"
            ) { error in
                XCTAssertEqual(
                    error as? ExpressionParseError,
                    .invalidSyntax("Malformed thousands grouping"),
                    "Unexpected error for '\(sample)': \(error)"
                )
            }
            XCTAssertNil(UnitExpressionParser.parseValue(sample))
        }

        // Malformed comma groupings rejected by parseFeetAndInches
        let malformedFeetInches = [
            "1,5 ft 2 in",
            "1,50 ft 2 in",
            "12,34 ft 2 in",
            "1,2345 ft 2 in",
            "1234,567 ft 2 in",
            "1,00,000 ft 2 in"
        ]
        for sample in malformedFeetInches {
            XCTAssertNil(
                UnitExpressionParser.parseFeetAndInches(sample),
                "Expected nil for malformed feet-inches input '\(sample)'"
            )
        }
    }

    @MainActor
    func testSharedFormatValueParityAcrossDecimalNegativeZeroNonFiniteAndScientificThresholds() {
        // Decimal formatting and thousands grouping
        XCTAssertEqual(service.formatValue(2_000, decimalPrecision: 2), "2,000")
        XCTAssertEqual(service.formatValue(1_234.5678, decimalPrecision: 2), "1,234.57")
        XCTAssertEqual(service.formatValue(1_234.5678, decimalPrecision: 4), "1,234.5678")
        XCTAssertEqual(service.formatValue(0.5, decimalPrecision: 2), "0.5")
        XCTAssertEqual(service.formatValue(12.75, decimalPrecision: -2), "13")

        // Negative zero normalization
        XCTAssertEqual(service.formatValue(-0.0, decimalPrecision: 2), "0")
        XCTAssertEqual(service.formatValue(-0.0, decimalPrecision: 4), "0")

        // Non-finite handling
        XCTAssertEqual(service.formatValue(.nan, decimalPrecision: 2), "")
        XCTAssertEqual(service.formatValue(.infinity, decimalPrecision: 2), "")
        XCTAssertEqual(service.formatValue(-.infinity, decimalPrecision: 4), "")

        // Scientific threshold parity: precision = 2 (threshold 1e-2) vs precision = 4 (threshold 1e-4)
        let smallValue = 0.005
        let formattedAtPrecision2 = service.formatValue(smallValue, decimalPrecision: 2)
        let formattedAtPrecision4 = service.formatValue(smallValue, decimalPrecision: 4)
        XCTAssertTrue(formattedAtPrecision2.contains("e"), "0.005 at precision 2 should use scientific notation, got '\(formattedAtPrecision2)'")
        XCTAssertEqual(formattedAtPrecision4, "0.005")

        let tinyValue = 0.00005
        XCTAssertTrue(service.formatValue(tinyValue, decimalPrecision: 4).contains("e"))
        XCTAssertTrue(service.formatValue(1e12, decimalPrecision: 2).contains("e"))
        XCTAssertTrue(service.formatValue(1e12, decimalPrecision: 4).contains("e"))

        // ViewModel delegation parity
        let vm = UnitConverterViewModel()
        for precision in [2, 4] {
            vm.decimalPrecision = precision
            for sample in [0.0, -0.0, 0.005, 0.00005, 1_234.5678, 1e13, .nan, .infinity] {
                XCTAssertEqual(
                    vm.formatValue(sample),
                    service.formatValue(sample, decimalPrecision: precision),
                    "Mismatch for value \(sample) at precision \(precision)"
                )
            }
        }
    }
}

private extension UnitConverterViewModel {
    var originValueForTest: Double {
        UnitExpressionParser.parseValue(fromValueString) ?? -1
    }
}
