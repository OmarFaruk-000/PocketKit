//
//  UnitQueryParserTests.swift
//  PocketKitTests
//

import XCTest
@testable import PocketKitCore

final class UnitQueryParserTests: XCTestCase {

    // MARK: - Connectors (to, in, into, as, ->, =>, →, =)

    func testConnectorTo_CentimetersToFeet() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("180 cm to ft"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.cm")
        XCTAssertEqual(match.toUnit?.id, "length.ft")
        XCTAssertEqual(match.value, 180.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 180.0 * 0.01 / 0.3048, accuracy: 1e-9)
    }

    func testConnectorIn_FahrenheitToCelsius() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("100 f in c"))
        XCTAssertEqual(match.category, .temperature)
        XCTAssertEqual(match.fromUnit.id, "temp.f")
        XCTAssertEqual(match.toUnit?.id, "temp.c")
        XCTAssertEqual(match.value, 100.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), (100.0 - 32.0) * 5.0 / 9.0, accuracy: 1e-9)
    }

    func testConnectorInto_KilogramsToPounds() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("10 kg into lb"))
        XCTAssertEqual(match.category, .weight)
        XCTAssertEqual(match.fromUnit.id, "weight.kg")
        XCTAssertEqual(match.toUnit?.id, "weight.lb")
        XCTAssertEqual(match.value, 10.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 10.0 / 0.45359237, accuracy: 1e-9)
    }

    func testConnectorAs_HoursToMinutes() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("2 hr as min"))
        XCTAssertEqual(match.category, .time)
        XCTAssertEqual(match.fromUnit.id, "time.hr")
        XCTAssertEqual(match.toUnit?.id, "time.min")
        XCTAssertEqual(match.value, 2.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 120.0, accuracy: 1e-12)
    }

    func testConnectorArrow_MbpsToMegabytesPerSecond() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("250 mbps -> mb/s"))
        XCTAssertEqual(match.category, .dataTransfer)
        XCTAssertEqual(match.fromUnit.id, "rate.mbps")
        XCTAssertEqual(match.toUnit?.id, "rate.MBps")
        XCTAssertEqual(match.value, 250.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 31.25, accuracy: 1e-12)
    }

    func testConnectorFatArrow_KilometersPerHourToMilesPerHour() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("100 km/h => mph"))
        XCTAssertEqual(match.category, .speed)
        XCTAssertEqual(match.fromUnit.id, "speed.kmh")
        XCTAssertEqual(match.toUnit?.id, "speed.mph")
        XCTAssertEqual(match.value, 100.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 100_000.0 / 1609.344, accuracy: 1e-9)
    }

    func testConnectorUnicodeArrow_DegreesToRadians() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("180 deg → rad"))
        XCTAssertEqual(match.category, .angle)
        XCTAssertEqual(match.fromUnit.id, "angle.deg")
        XCTAssertEqual(match.toUnit?.id, "angle.rad")
        XCTAssertEqual(match.value, 180.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), .pi, accuracy: 1e-12)
    }

    func testConnectorEquals_CommaFormattedKilometersToMiles() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1,250.5 km = mi"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.km")
        XCTAssertEqual(match.toUnit?.id, "length.mi")
        XCTAssertEqual(match.value, 1250.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1250.5 * 1000.0 / 1609.344, accuracy: 1e-9)
    }

    func testDegreeSymbol_CelsiusToFahrenheit() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("100°C to °F"))
        XCTAssertEqual(match.category, .temperature)
        XCTAssertEqual(match.fromUnit.id, "temp.c")
        XCTAssertEqual(match.toUnit?.id, "temp.f")
        XCTAssertEqual(match.value, 100.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 212.0, accuracy: 1e-12)
    }

    func testDegreeSymbol_FahrenheitToCelsius() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("32°F in C"))
        XCTAssertEqual(match.category, .temperature)
        XCTAssertEqual(match.fromUnit.id, "temp.f")
        XCTAssertEqual(match.toUnit?.id, "temp.c")
        XCTAssertEqual(match.value, 32.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 0.0, accuracy: 1e-12)
    }

    // MARK: - Attached Number + Unit

    func testAttachedUnit_CentimetersToFeet() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("180cm to ft"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.cm")
        XCTAssertEqual(match.toUnit?.id, "length.ft")
        XCTAssertEqual(match.value, 180.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 180.0 * 0.01 / 0.3048, accuracy: 1e-9)
    }

    func testAttachedUnit_FahrenheitInCelsius() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("100f in c"))
        XCTAssertEqual(match.category, .temperature)
        XCTAssertEqual(match.fromUnit.id, "temp.f")
        XCTAssertEqual(match.toUnit?.id, "temp.c")
        XCTAssertEqual(match.value, 100.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), (100.0 - 32.0) * 5.0 / 9.0, accuracy: 1e-9)
    }

    func testAttachedUnit_NegativeCelsiusToFahrenheit() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("-40c to f"))
        XCTAssertEqual(match.category, .temperature)
        XCTAssertEqual(match.fromUnit.id, "temp.c")
        XCTAssertEqual(match.toUnit?.id, "temp.f")
        XCTAssertEqual(match.value, -40.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), -40.0, accuracy: 1e-12)
    }

    func testAttachedUnit_MbpsToMegabytesPerSecond() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("250mbps to mb/s"))
        XCTAssertEqual(match.category, .dataTransfer)
        XCTAssertEqual(match.fromUnit.id, "rate.mbps")
        XCTAssertEqual(match.toUnit?.id, "rate.MBps")
        XCTAssertEqual(match.value, 250.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 31.25, accuracy: 1e-12)
    }

    func testAttachedUnit_GibibytesToGigabytes() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("512GiB to GB"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.storageMode, .binaryIEC)
        XCTAssertEqual(match.fromUnit.id, "storage.gib_iec")
        XCTAssertEqual(match.toUnit?.id, "storage.gb_si")
        XCTAssertEqual(match.value, 512.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 512.0 * 1_073_741_824.0 / 1e9, accuracy: 1e-9)
    }

    func testAttachedUnit_PixelsToRem() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("16px to rem"))
        XCTAssertEqual(match.category, .typography)
        XCTAssertEqual(match.fromUnit.id, "typo.px")
        XCTAssertEqual(match.toUnit?.id, "typo.rem")
        XCTAssertEqual(match.value, 16.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.0, accuracy: 1e-12)
    }

    // MARK: - Compound Feet & Inches

    func testCompoundFeetInches_QuoteNotationToCentimeters() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("5' 11\" to cm"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.ft")
        XCTAssertEqual(match.toUnit?.id, "length.cm")
        XCTAssertEqual(match.value, 5.0 + 11.0 / 12.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 180.34, accuracy: 1e-9)
    }

    func testCompoundFeetInches_CompactNotationInMeters() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("5'11 in m"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.ft")
        XCTAssertEqual(match.toUnit?.id, "length.m")
        XCTAssertEqual(match.value, 5.0 + 11.0 / 12.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.8034, accuracy: 1e-9)
    }

    func testCompoundFeetInches_WordNotationToCentimeters() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("5 ft 11 in to cm"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.ft")
        XCTAssertEqual(match.toUnit?.id, "length.cm")
        XCTAssertEqual(match.value, 5.0 + 11.0 / 12.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 180.34, accuracy: 1e-9)
    }

    func testCompoundFeetInches_SixFeetTwoInchesToMeters() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("6 ft 2 in to m"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.ft")
        XCTAssertEqual(match.toUnit?.id, "length.m")
        XCTAssertEqual(match.value, 6.0 + 2.0 / 12.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.8796, accuracy: 1e-9)
    }

    func testCompoundFeetInches_SingleSidedQuery() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("5' 11\""))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.ft")
        XCTAssertNil(match.toUnit)
        XCTAssertNil(match.convertedValue)
        XCTAssertEqual(match.value, 5.0 + 11.0 / 12.0, accuracy: 1e-6)
    }

    // MARK: - Inline Math Expressions + Units

    func testInlineExpression_ParenthesizedAdditionCentimetersToMeters() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("(100 + 50) cm to m"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.cm")
        XCTAssertEqual(match.toUnit?.id, "length.m")
        XCTAssertEqual(match.rawValueExpression, "(100 + 50)")
        XCTAssertEqual(match.value, 150.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.5, accuracy: 1e-12)
    }

    func testInlineExpression_DivisionPixelsToRem() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1920 / 2 px to rem"))
        XCTAssertEqual(match.category, .typography)
        XCTAssertEqual(match.fromUnit.id, "typo.px")
        XCTAssertEqual(match.toUnit?.id, "typo.rem")
        XCTAssertEqual(match.rawValueExpression, "1920 / 2")
        XCTAssertEqual(match.value, 960.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 60.0, accuracy: 1e-12)
    }

    func testInlineExpression_ExponentKibibytesToMebibytes() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("2^10 kib to mib"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.storageMode, .binaryIEC)
        XCTAssertEqual(match.fromUnit.id, "storage.kib_iec")
        XCTAssertEqual(match.toUnit?.id, "storage.mib_iec")
        XCTAssertEqual(match.rawValueExpression, "2^10")
        XCTAssertEqual(match.value, 1024.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.0, accuracy: 1e-12)
    }

    func testInlineExpression_MultiplicationKilogramsInPounds() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("10 * 2.5 kg in lb"))
        XCTAssertEqual(match.category, .weight)
        XCTAssertEqual(match.fromUnit.id, "weight.kg")
        XCTAssertEqual(match.toUnit?.id, "weight.lb")
        XCTAssertEqual(match.rawValueExpression, "10 * 2.5")
        XCTAssertEqual(match.value, 25.0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 25.0 / 0.45359237, accuracy: 1e-9)
    }

    // MARK: - Single-Unit Queries

    func testSingleUnit_Centimeters() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("180 cm"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.storageMode, .siDecimal)
        XCTAssertEqual(match.fromUnit.id, "length.cm")
        XCTAssertNil(match.toUnit)
        XCTAssertNil(match.convertedValue)
        XCTAssertEqual(match.value, 180.0, accuracy: 1e-12)
    }

    func testSingleUnit_MegabitsPerSecond() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("250 mbps"))
        XCTAssertEqual(match.category, .dataTransfer)
        XCTAssertEqual(match.fromUnit.id, "rate.mbps")
        XCTAssertNil(match.toUnit)
        XCTAssertNil(match.convertedValue)
        XCTAssertEqual(match.value, 250.0, accuracy: 1e-12)
    }

    func testSingleUnit_NegativeFahrenheit() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("-40 f"))
        XCTAssertEqual(match.category, .temperature)
        XCTAssertEqual(match.fromUnit.id, "temp.f")
        XCTAssertNil(match.toUnit)
        XCTAssertNil(match.convertedValue)
        XCTAssertEqual(match.value, -40.0, accuracy: 1e-12)
    }

    func testSingleUnit_GibibytesResolvesBinaryIECMode() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("512 gib", preferredStorageMode: .siDecimal))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.storageMode, .binaryIEC)
        XCTAssertEqual(match.fromUnit.id, "storage.gib_iec")
        XCTAssertNil(match.toUnit)
        XCTAssertNil(match.convertedValue)
        XCTAssertEqual(match.value, 512.0, accuracy: 1e-12)
    }

    // MARK: - Cross-Standard Digital Storage (SI ↔ IEC)

    func testCrossStandardStorage_OneGibibyteToGigabytes() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1 gib to gb"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.storageMode, .binaryIEC)
        XCTAssertEqual(match.fromUnit.id, "storage.gib_iec")
        XCTAssertEqual(match.toUnit?.id, "storage.gb_si")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.073741824, accuracy: 1e-12)
    }

    func testCrossStandardStorage_512GigabytesToGibibytes() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("512 gb to gib"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.storageMode, .siDecimal)
        XCTAssertEqual(match.fromUnit.id, "storage.gb_si")
        XCTAssertEqual(match.toUnit?.id, "storage.gib_iec")
        let expected = 512.0 * 1e9 / pow(1024.0, 3.0)
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), expected, accuracy: 1e-9)
    }

    func testCrossStandardStorage_OneKibibyteToBits() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1 kib to b"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.storageMode, .binaryIEC)
        XCTAssertEqual(match.fromUnit.id, "storage.kib_iec")
        XCTAssertEqual(match.toUnit?.id, "storage.b")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 8192.0, accuracy: 1e-12)
    }

    func testCrossStandardStorage_OneKilobyteToBits() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1 kb to b"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.storageMode, .siDecimal)
        XCTAssertEqual(match.fromUnit.id, "storage.kb_si")
        XCTAssertEqual(match.toUnit?.id, "storage.b")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 8000.0, accuracy: 1e-12)
    }

    // MARK: - Disambiguation: "in" Unit vs Connector

    func testDisambiguation_InchesToCentimeters() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("12 in to cm"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.in")
        XCTAssertEqual(match.toUnit?.id, "length.cm")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 30.48, accuracy: 1e-12)
    }

    func testDisambiguation_CentimetersInInches() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("100 cm in in"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.cm")
        XCTAssertEqual(match.toUnit?.id, "length.in")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 100.0 * 0.01 / 0.0254, accuracy: 1e-7)
    }

    func testDisambiguation_SingleUnitInches() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("12 in"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.in")
        XCTAssertNil(match.toUnit)
        XCTAssertNil(match.convertedValue)
        XCTAssertEqual(match.value, 12.0, accuracy: 1e-12)
    }

    // MARK: - Disambiguation: Case-Sensitive Priority

    func testCaseSensitive_BitsToBytes() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("8 b to B"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.fromUnit.id, "storage.b")
        XCTAssertEqual(match.toUnit?.id, "storage.B")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.0, accuracy: 1e-12)
    }

    func testCaseSensitive_BytesToBits() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1 B to b"))
        XCTAssertEqual(match.category, .digitalStorage)
        XCTAssertEqual(match.fromUnit.id, "storage.B")
        XCTAssertEqual(match.toUnit?.id, "storage.b")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 8.0, accuracy: 1e-12)
    }

    func testCaseSensitive_MbpsToMegabytesPerSecond() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("100 Mbps to MB/s"))
        XCTAssertEqual(match.category, .dataTransfer)
        XCTAssertEqual(match.fromUnit.id, "rate.mbps")
        XCTAssertEqual(match.toUnit?.id, "rate.MBps")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 12.5, accuracy: 1e-12)
    }

    func testCaseSensitive_MilliwattsToWatts() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1000 mW to W"))
        XCTAssertEqual(match.category, .power)
        XCTAssertEqual(match.fromUnit.id, "power.mw_milli")
        XCTAssertEqual(match.toUnit?.id, "power.w")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.0, accuracy: 1e-12)
    }

    func testCaseSensitive_MegawattsToKilowatts() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1 MW to kW"))
        XCTAssertEqual(match.category, .power)
        XCTAssertEqual(match.fromUnit.id, "power.mw_mega")
        XCTAssertEqual(match.toUnit?.id, "power.kw")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1000.0, accuracy: 1e-12)
    }

    // MARK: - Disambiguation: Pair-Based Category Resolution

    func testPairDisambiguation_PointsToPixelsIsTypography() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("12 pt to px"))
        XCTAssertEqual(match.category, .typography)
        XCTAssertEqual(match.fromUnit.id, "typo.pt")
        XCTAssertEqual(match.toUnit?.id, "typo.px")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 16.0, accuracy: 1e-12)
    }

    func testPairDisambiguation_PintsToCupsIsVolume() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("2 pt to cup"))
        XCTAssertEqual(match.category, .volume)
        XCTAssertEqual(match.fromUnit.id, "volume.pt")
        XCTAssertEqual(match.toUnit?.id, "volume.cup")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 4.0, accuracy: 1e-12)
    }

    func testPairDisambiguation_MetersToFeetIsLength() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("5 m to ft"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.m")
        XCTAssertEqual(match.toUnit?.id, "length.ft")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 5.0 / 0.3048, accuracy: 1e-9)
    }

    func testPairDisambiguation_MinutesAliasToSecondsIsTime() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("5 m to s"))
        XCTAssertEqual(match.category, .time)
        XCTAssertEqual(match.fromUnit.id, "time.min")
        XCTAssertEqual(match.toUnit?.id, "time.s")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 300.0, accuracy: 1e-12)
    }

    func testPairDisambiguation_MinutesAliasToHoursIsTime() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("90 m to hr"))
        XCTAssertEqual(match.category, .time)
        XCTAssertEqual(match.fromUnit.id, "time.min")
        XCTAssertEqual(match.toUnit?.id, "time.hr")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.5, accuracy: 1e-12)
    }

    func testPairDisambiguation_SingleUnitMetersDefaultsToLength() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("5 m"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.m")
        XCTAssertNil(match.toUnit)
        XCTAssertNil(match.convertedValue)
        XCTAssertEqual(match.value, 5.0, accuracy: 1e-12)
    }

    func testPairDisambiguation_OuncesToPoundsIsWeight() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("16 oz to lb"))
        XCTAssertEqual(match.category, .weight)
        XCTAssertEqual(match.fromUnit.id, "weight.oz")
        XCTAssertEqual(match.toUnit?.id, "weight.lb")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 1.0, accuracy: 1e-12)
    }

    func testPairDisambiguation_FluidOuncesToMillilitersIsVolume() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("8 fl oz to ml"))
        XCTAssertEqual(match.category, .volume)
        XCTAssertEqual(match.fromUnit.id, "volume.floz")
        XCTAssertEqual(match.toUnit?.id, "volume.ml")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 8.0 * 29.5735295625, accuracy: 1e-9)
    }

    func testPairDisambiguation_InchesToPixelsIsTypography() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1 in to px"))
        XCTAssertEqual(match.category, .typography)
        XCTAssertEqual(match.fromUnit.id, "typo.in")
        XCTAssertEqual(match.toUnit?.id, "typo.px")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 96.0, accuracy: 1e-12)
    }

    func testPairDisambiguation_InchesToCentimetersIsLength() throws {
        let match = try XCTUnwrap(UnitQueryParser.shared.parse("1 in to cm"))
        XCTAssertEqual(match.category, .length)
        XCTAssertEqual(match.fromUnit.id, "length.in")
        XCTAssertEqual(match.toUnit?.id, "length.cm")
        XCTAssertEqual(try XCTUnwrap(match.convertedValue), 2.54, accuracy: 1e-12)
    }

    // MARK: - Graceful Rejection (nil)

    func testRejectsEmptyAndWhitespaceQueries() {
        XCTAssertNil(UnitQueryParser.shared.parse(""))
        XCTAssertNil(UnitQueryParser.shared.parse("   "))
        XCTAssertNil(UnitQueryParser.shared.parse("\n\t  "))
    }

    func testRejectsPlainNumbersAndUnitlessExpressions() {
        XCTAssertNil(UnitQueryParser.shared.parse("123"))
        XCTAssertNil(UnitQueryParser.shared.parse("10 + 5"))
    }

    func testRejectsUnknownAndCrossCategoryUnits() {
        XCTAssertNil(UnitQueryParser.shared.parse("100 xyz to abc"))
        XCTAssertNil(UnitQueryParser.shared.parse("10 kg to km"))
    }

    func testRejectsDivisionByZeroAndMultipleConnectors() {
        XCTAssertNil(UnitQueryParser.shared.parse("10 / 0 m to ft"))
        XCTAssertNil(UnitQueryParser.shared.parse("10 m to cm to mm"))
    }

    // MARK: - Cross-Category searchUnits

    func testSearchUnits_EmptyAndZeroLimitReturnEmpty() {
        XCTAssertTrue(UnitQueryParser.shared.searchUnits(matching: "").isEmpty)
        XCTAssertTrue(UnitQueryParser.shared.searchUnits(matching: "   ").isEmpty)
        XCTAssertTrue(UnitQueryParser.shared.searchUnits(matching: "meter", limit: 0).isEmpty)
    }

    func testSearchUnits_ExactSymbolMbpsRanksFirst() throws {
        let results = UnitQueryParser.shared.searchUnits(matching: "Mbps")
        let first = try XCTUnwrap(results.first)
        XCTAssertEqual(first.category, .dataTransfer)
        XCTAssertEqual(first.unit.id, "rate.mbps")
        if results.count > 1 {
            XCTAssertGreaterThan(first.score, results[1].score)
        }
    }

    func testSearchUnits_GibSurfacesIECGibibytes() {
        let results = UnitQueryParser.shared.searchUnits(
            matching: "gib",
            preferredStorageMode: .siDecimal
        )
        XCTAssertTrue(
            results.contains {
                $0.category == .digitalStorage
                    && $0.storageMode == .binaryIEC
                    && $0.unit.id == "storage.gib_iec"
            }
        )
    }

    func testSearchUnits_PixelFindsTypographyPixels() {
        let results = UnitQueryParser.shared.searchUnits(matching: "pixel")
        XCTAssertTrue(
            results.contains {
                $0.category == .typography && $0.unit.id == "typo.px"
            }
        )
    }

    func testSearchUnits_DeduplicatesByIdAndRespectsLimit() {
        let results = UnitQueryParser.shared.searchUnits(matching: "m", limit: 5)
        XCTAssertFalse(results.isEmpty)
        XCTAssertLessThanOrEqual(results.count, 5)
        XCTAssertEqual(Set(results.map(\.id)).count, results.count)
    }

    // MARK: - ViewModel Integration (@MainActor)

    @MainActor
    func testViewModel_ApplySmartQueryUpdatesCategoryUnitsAndValues() throws {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .weight

        let applied = vm.applySmartQuery("180 cm to ft")
        XCTAssertTrue(applied)
        XCTAssertEqual(vm.selectedCategory, .length)
        XCTAssertEqual(vm.fromUnit.id, "length.cm")
        XCTAssertEqual(vm.toUnit.id, "length.ft")
        XCTAssertEqual(vm.fromValueString, "180")
        XCTAssertFalse(vm.toValueString.isEmpty)
        XCTAssertEqual(vm.toValueString, vm.formatValue(180.0 * 0.01 / 0.3048))
        let numericTarget = try XCTUnwrap(UnitExpressionParser.parseValue(vm.toValueString))
        XCTAssertEqual(numericTarget, 5.91, accuracy: 0.01)
    }

    @MainActor
    func testViewModel_ApplySmartQuerySingleUnitGibSwitchesToBinaryIEC() {
        let vm = UnitConverterViewModel()
        XCTAssertEqual(vm.digitalStorageMode, .siDecimal)

        let applied = vm.applySmartQuery("512 gib")
        XCTAssertTrue(applied)
        XCTAssertEqual(vm.selectedCategory, .digitalStorage)
        XCTAssertEqual(vm.digitalStorageMode, .binaryIEC)
        XCTAssertEqual(vm.fromUnit.id, "storage.gib_iec")
        XCTAssertEqual(vm.fromValueString, "512")
        XCTAssertNotEqual(vm.fromUnitIndex, vm.toUnitIndex)
        XCTAssertFalse(vm.toValueString.isEmpty)
    }

    @MainActor
    func testViewModel_ApplySmartQueryPreservesExpressionsAndStripsCommasFromPlainNumbers() {
        let vm = UnitConverterViewModel()

        XCTAssertTrue(vm.applySmartQuery("(100 + 50) cm to m"))
        XCTAssertEqual(vm.fromValueString, "(100 + 50)")
        XCTAssertTrue(vm.isExpressionInput)
        XCTAssertEqual(vm.toValueString, vm.formatValue(1.5))

        XCTAssertTrue(vm.applySmartQuery("1,250.5 km = mi"))
        XCTAssertEqual(vm.fromValueString, "1250.5")
        XCTAssertFalse(vm.fromValueString.contains(","))
        XCTAssertEqual(vm.fromUnit.id, "length.km")
        XCTAssertEqual(vm.toUnit.id, "length.mi")
    }

    @MainActor
    func testViewModel_ApplySmartQueryCrossStandardDigitalStorageKeepsValidState() {
        let vm = UnitConverterViewModel()

        let applied = vm.applySmartQuery("1 gib to gb")
        XCTAssertTrue(applied)
        XCTAssertEqual(vm.selectedCategory, .digitalStorage)
        XCTAssertEqual(vm.digitalStorageMode, .binaryIEC)
        XCTAssertEqual(vm.fromUnit.id, "storage.gib_iec")
        XCTAssertTrue(vm.currentUnits.indices.contains(vm.fromUnitIndex))
        XCTAssertTrue(vm.currentUnits.indices.contains(vm.toUnitIndex))
        XCTAssertEqual(vm.fromValueString, "1")
        XCTAssertFalse(vm.toValueString.isEmpty)
    }

    @MainActor
    func testViewModel_ApplySmartQueryInvalidReturnsFalseWithoutCorruptingState() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .temperature
        vm.fromUnitIndex = 0
        vm.toUnitIndex = 1
        vm.fromValueString = "25"
        let expectedToValue = vm.toValueString

        let applied = vm.applySmartQuery("invalid")
        XCTAssertFalse(applied)
        XCTAssertEqual(vm.selectedCategory, .temperature)
        XCTAssertEqual(vm.fromUnitIndex, 0)
        XCTAssertEqual(vm.toUnitIndex, 1)
        XCTAssertEqual(vm.fromValueString, "25")
        XCTAssertEqual(vm.toValueString, expectedToValue)
    }

    @MainActor
    func testViewModel_SelectSearchResultSwitchesCategoryModeAndAvoidsSelfConversion() throws {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length

        let gibResults = UnitQueryParser.shared.searchUnits(matching: "gib", preferredStorageMode: .siDecimal)
        let gibResult = try XCTUnwrap(gibResults.first { $0.unit.id == "storage.gib_iec" })

        vm.selectSearchResult(gibResult)
        XCTAssertEqual(vm.selectedCategory, .digitalStorage)
        XCTAssertEqual(vm.digitalStorageMode, .binaryIEC)
        XCTAssertEqual(vm.fromUnit.id, "storage.gib_iec")
        XCTAssertNotEqual(vm.fromUnitIndex, vm.toUnitIndex)
        XCTAssertFalse(vm.toValueString.isEmpty)

        // Selecting the unit currently in toUnitIndex within the same category must pick another target index.
        let currentTargetUnit = vm.toUnit
        let sameCategoryTargetResult = UnitSearchResult(
            category: vm.selectedCategory,
            storageMode: vm.digitalStorageMode,
            unit: currentTargetUnit,
            score: 1000
        )
        vm.selectSearchResult(sameCategoryTargetResult)
        XCTAssertEqual(vm.fromUnit.id, currentTargetUnit.id)
        XCTAssertNotEqual(vm.fromUnitIndex, vm.toUnitIndex)
    }

    @MainActor
    func testViewModel_LiveSmartQueryPropertiesAndClearSmartQuery() {
        let vm = UnitConverterViewModel()

        vm.smartQueryText = "16px to rem"
        XCTAssertEqual(vm.smartQueryMatch?.category, .typography)
        XCTAssertEqual(vm.smartQueryMatch?.fromUnit.id, "typo.px")
        XCTAssertEqual(vm.smartQueryMatch?.toUnit?.id, "typo.rem")

        XCTAssertTrue(vm.applySmartQuery())
        XCTAssertEqual(vm.selectedCategory, .typography)
        XCTAssertEqual(vm.fromUnit.id, "typo.px")
        XCTAssertEqual(vm.toUnit.id, "typo.rem")
        XCTAssertEqual(vm.fromValueString, "16")

        vm.smartQueryText = "pixel"
        XCTAssertTrue(vm.crossCategorySearchResults.contains { $0.unit.id == "typo.px" })

        vm.clearSmartQuery()
        XCTAssertEqual(vm.smartQueryText, "")
        XCTAssertNil(vm.smartQueryMatch)
        XCTAssertTrue(vm.crossCategorySearchResults.isEmpty)
    }
}
