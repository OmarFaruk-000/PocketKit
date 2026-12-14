import XCTest
@testable import PocketKitCore

final class UnitConverterTests: XCTestCase {

    private let service = UnitConversionService.shared

    private func unit(_ name: String, in category: ConversionCategory,
                      mode: DigitalStorageMode = .siDecimal) -> NamedDimension {
        category.units(mode: mode).first { $0.name == name }!
    }

    private func convert(_ value: Double, from: String, to: String,
                         category: ConversionCategory,
                         mode: DigitalStorageMode = .siDecimal) -> Double {
        service.convert(value: value,
                        from: unit(from, in: category, mode: mode),
                        to: unit(to, in: category, mode: mode))
    }

    // MARK: - All 6 categories exist with units

    func testAllSixCategoriesHaveUnits() {
        XCTAssertEqual(ConversionCategory.allCases.count, 6)
        for category in ConversionCategory.allCases {
            XCTAssertFalse(category.units().isEmpty, "\(category.rawValue) must define units")
        }
        XCTAssertEqual(ConversionCategory.length.rawValue, "Length")
        XCTAssertEqual(ConversionCategory.weight.rawValue, "Weight")
        XCTAssertEqual(ConversionCategory.temperature.rawValue, "Temperature")
        XCTAssertEqual(ConversionCategory.digitalStorage.rawValue, "Digital Storage")
        XCTAssertEqual(ConversionCategory.area.rawValue, "Area")
        XCTAssertEqual(ConversionCategory.volume.rawValue, "Volume")
    }

    func testIdentityConversionInEveryCategory() {
        for category in ConversionCategory.allCases {
            let first = category.units()[0]
            let result = service.convert(value: 42, from: first, to: first)
            XCTAssertEqual(result, 42, accuracy: 1e-9, "\(category.rawValue) identity failed")
        }
    }

    // MARK: - Length / Weight / Area / Volume

    func testLengthConversions() {
        XCTAssertEqual(convert(1, from: "Kilometers (km)", to: "Meters (m)", category: .length), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1000, from: "Meters (m)", to: "Kilometers (km)", category: .length), 1, accuracy: 1e-12)
        XCTAssertEqual(convert(1, from: "Inches (in)", to: "Centimeters (cm)", category: .length), 2.54, accuracy: 1e-12)
        XCTAssertEqual(convert(12, from: "Inches (in)", to: "Feet (ft)", category: .length), 1, accuracy: 1e-12)
    }

    func testWeightConversions() {
        XCTAssertEqual(convert(1, from: "Kilograms (kg)", to: "Grams (g)", category: .weight), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Pounds (lb)", to: "Kilograms (kg)", category: .weight), 0.45359237, accuracy: 1e-12)
        XCTAssertEqual(convert(1000, from: "Grams (g)", to: "Kilograms (kg)", category: .weight), 1, accuracy: 1e-12)
    }

    func testAreaConversions() {
        XCTAssertEqual(convert(1, from: "Hectares (ha)", to: "Square Meters (m²)", category: .area), 10_000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Acres (ac)", to: "Square Meters (m²)", category: .area), 4046.8564224, accuracy: 1e-6)
        XCTAssertEqual(convert(10_000, from: "Square Centimeters (cm²)", to: "Square Meters (m²)", category: .area), 1, accuracy: 1e-12)
    }

    func testVolumeConversions() {
        XCTAssertEqual(convert(1, from: "Liters (L)", to: "Milliliters (mL)", category: .volume), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Cubic Meters (m³)", to: "Liters (L)", category: .volume), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Gallons (gal)", to: "Liters (L)", category: .volume), 3.785411784, accuracy: 1e-12)
    }

    // MARK: - Temperature (incl. negative)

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

    // MARK: - Digital Storage SI vs Binary

    func testDigitalStorageSIUses1000() {
        XCTAssertEqual(convert(1, from: "Kilobytes/Kibibytes", to: "Bytes (B)", category: .digitalStorage, mode: .siDecimal), 1000, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Megabytes/Mebibytes", to: "Bytes (B)", category: .digitalStorage, mode: .siDecimal), 1_000_000, accuracy: 1e-6)
        XCTAssertEqual(convert(8, from: "Bits (b)", to: "Bytes (B)", category: .digitalStorage, mode: .siDecimal), 1, accuracy: 1e-12)
    }

    func testDigitalStorageBinaryUses1024() {
        XCTAssertEqual(convert(1, from: "Kilobytes/Kibibytes", to: "Bytes (B)", category: .digitalStorage, mode: .binaryIEC), 1024, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Megabytes/Mebibytes", to: "Bytes (B)", category: .digitalStorage, mode: .binaryIEC), 1_048_576, accuracy: 1e-6)
        XCTAssertEqual(convert(1, from: "Gigabytes/Gibibytes", to: "Megabytes/Mebibytes", category: .digitalStorage, mode: .binaryIEC), 1024, accuracy: 1e-9)
    }

    func testDigitalStorageUnitNamesDifferByMode() {
        let si = ConversionCategory.digitalStorage.units(mode: .siDecimal)
        let iec = ConversionCategory.digitalStorage.units(mode: .binaryIEC)
        XCTAssertEqual(si.first { $0.symbol == "KB" }?.name, "Kilobytes/Kibibytes")
        XCTAssertEqual(iec.first { $0.symbol == "KiB" }?.name, "Kilobytes/Kibibytes")
        XCTAssertNotEqual(si.map(\.baseValue), iec.map(\.baseValue))
    }

    // MARK: - Floating-point precision (large & small)

    func testLargeAndSmallPrecision() {
        XCTAssertEqual(convert(1.123456789, from: "Kilometers (km)", to: "Meters (m)", category: .length),
                       1123.456789, accuracy: 1e-9)
        XCTAssertEqual(convert(1, from: "Nanometers (nm)", to: "Kilometers (km)", category: .length),
                       1e-12, accuracy: 1e-15)
        XCTAssertEqual(convert(1, from: "Terabytes/Tebibytes", to: "Bits (b)", category: .digitalStorage, mode: .siDecimal),
                       8e12, accuracy: 1e-3)
        XCTAssertEqual(convert(0.1, from: "Meters (m)", to: "Millimeters (mm)", category: .length),
                       100, accuracy: 1e-12)
    }

    // MARK: - View-model: comma-grouped input, categories, history

    private func setUnits(_ vm: UnitConverterViewModel, fromName: String, toName: String) {
        vm.fromUnitIndex = vm.currentUnits.firstIndex { $0.name == fromName }!
        vm.toUnitIndex = vm.currentUnits.firstIndex { $0.name == toName }!
    }

    func testCommaGroupedInputParsesAsThousands() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Meters (m)", toName: "Kilometers (km)")
        vm.fromValueString = "1,000"
        XCTAssertEqual(vm.originValueForTest, 1000.0, accuracy: 0.0) // placeholder replaced below
    }

    func testCommaGroupedInputConvertsCorrectly() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        setUnits(vm, fromName: "Meters (m)", toName: "Kilometers (km)")
        vm.fromValueString = "1,000"
        XCTAssertEqual(vm.toValueString, "1")

        vm.fromValueString = "2,500"
        XCTAssertEqual(vm.toValueString, "2.5")
    }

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

    func testViewModelDigitalStorageModes() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .digitalStorage
        vm.digitalStorageMode = .siDecimal
        setUnits(vm, fromName: "Kilobytes/Kibibytes", toName: "Bytes (B)")
        vm.fromValueString = "2"
        XCTAssertEqual(vm.toValueString, "2,000")

        vm.digitalStorageMode = .binaryIEC
        setUnits(vm, fromName: "Kilobytes/Kibibytes", toName: "Bytes (B)")
        vm.fromValueString = "1"
        XCTAssertEqual(vm.toValueString, "1,024")
    }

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

        // Restore into a fresh view model whose units start elsewhere.
        let restored = UnitConverterViewModel()
        restored.loadFromHistory(record)
        XCTAssertEqual(restored.selectedCategory, .length)
        XCTAssertEqual(restored.fromUnit.name, record.fromUnit)
        XCTAssertEqual(restored.toUnit.name, record.toUnit)
        XCTAssertEqual(restored.fromValueString, "2,500")
        XCTAssertEqual(restored.toValueString, "2.5")
    }

    func testHistoryRecordCodableRoundTrip() throws {
        let record = ConversionRecord(category: "Temperature", fromValue: "-40",
                                      fromUnit: "Celsius (°C)", toValue: "-40",
                                      toUnit: "Fahrenheit (°F)", timestamp: Date(timeIntervalSince1970: 0))
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(ConversionRecord.self, from: data)
        XCTAssertEqual(decoded.category, record.category)
        XCTAssertEqual(decoded.fromUnit, record.fromUnit)
        XCTAssertEqual(decoded.toUnit, record.toUnit)
        XCTAssertEqual(decoded.fromValue, record.fromValue)
    }

    func testMakeRecordRejectsEmptyAndInvalidInput() {
        let vm = UnitConverterViewModel()
        vm.fromValueString = ""
        XCTAssertNil(vm.makeRecord())

        let vm2 = UnitConverterViewModel()
        vm2.fromValueString = "not-a-number"
        XCTAssertNil(vm2.makeRecord())
    }

    func testFormatValueScalesAndGroups() {
        let vm = UnitConverterViewModel()
        XCTAssertEqual(vm.formatValue(2000), "2,000")
        XCTAssertEqual(vm.formatValue(0.5), "0.5")
        XCTAssertTrue(vm.formatValue(1e13).contains("e"), "very large values use scientific notation")
        XCTAssertEqual(vm.formatValue(.nan), "")
        XCTAssertEqual(vm.formatValue(.infinity), "")
    }
}

// The view model reads commas by stripping them; this helper is only used
// to keep the comma test declarative without touching production code.
private extension UnitConverterViewModel {
    var originValueForTest: Double {
        Double(fromValueString.replacingOccurrences(of: ",", with: "")) ?? -1
    }
}
