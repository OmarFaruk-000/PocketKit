//
//  UnitConverterHardeningV032Tests.swift
//  PocketKitTests
//

import Foundation
import Testing
@testable import PocketKitCore

// MARK: - Shared Isolated Test Helpers

private func makeIsolatedTempDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("PocketKitV032Tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@MainActor
private func waitUntil(
    timeoutMilliseconds: Int = 500,
    condition: @MainActor () -> Bool
) async -> Bool {
    if condition() {
        return true
    }
    let deadline = ContinuousClock.now + .milliseconds(timeoutMilliseconds)
    while ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(10))
        if condition() {
            return true
        }
    }
    return condition()
}

// MARK: - Suite 1: Case-Sensitive Data Rates & Mixed-Case Conflict Guard

@MainActor
@Suite("Suite 1 — Case-Sensitive Data Rates & Mixed-Case Conflict Guard")
struct UnitConverterCaseSensitiveDataRateTests {

    @Test("100 MBps to Gbps converts Megabytes/s to Gigabits/s (0.8)")
    func megabytesPerSecondToGigabitsPerSecond() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 MBps to Gbps"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.MBps")
        #expect(match.toUnit?.id == "rate.gbps")
        #expect(abs(converted - 0.8) < 1e-12)
    }

    @Test("100 KBps to Kbps converts Kilobytes/s to Kilobits/s (800)")
    func kilobytesPerSecondToKilobitsPerSecond() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 KBps to Kbps"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.KBps")
        #expect(match.toUnit?.id == "rate.kbps")
        #expect(abs(converted - 800.0) < 1e-12)
    }

    @Test("1 GBps to Gbps converts Gigabytes/s to Gigabits/s (8)")
    func gigabytesPerSecondToGigabitsPerSecond() throws {
        let match = try #require(UnitQueryParser.shared.parse("1 GBps to Gbps"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.GBps")
        #expect(match.toUnit?.id == "rate.gbps")
        #expect(abs(converted - 8.0) < 1e-12)
    }

    @Test("100 Bps to bps converts Bytes/s to Bits/s (800)")
    func bytesPerSecondToBitsPerSecond() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 Bps to bps"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.Bps")
        #expect(match.toUnit?.id == "rate.bps")
        #expect(abs(converted - 800.0) < 1e-12)
    }

    @Test("100 Mb/s to MB/s converts Megabits/s to Megabytes/s (12.5)")
    func megabitsSlashToMegabytesSlash() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 Mb/s to MB/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.mbps")
        #expect(match.toUnit?.id == "rate.MBps")
        #expect(abs(converted - 12.5) < 1e-12)
    }

    @Test("100 Mbit/s to MB/s converts Megabits/s to Megabytes/s (12.5)")
    func mbitSlashToMegabytesSlash() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 Mbit/s to MB/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.mbps")
        #expect(match.toUnit?.id == "rate.MBps")
        #expect(abs(converted - 12.5) < 1e-12)
    }

    @Test("Preserves lowercase compatibility for 250 mbps -> mb/s (31.25)")
    func lowercaseDataRateCompatibilityPreserved() throws {
        let match = try #require(UnitQueryParser.shared.parse("250 mbps -> mb/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.mbps")
        #expect(match.toUnit?.id == "rate.MBps")
        #expect(abs(converted - 31.25) < 1e-12)
    }

    @Test("Rejects mixed-case Bit-vs-Byte conflict: 100 Mb to KB")
    func rejectsMixedCaseMbToKB() {
        let match = UnitQueryParser.shared.parse("100 Mb to KB")
        #expect(match == nil)
    }

    @Test("Rejects mixed-case Bit-vs-Byte conflict: 100 Kb to B")
    func rejectsMixedCaseKbToB() {
        let match = UnitQueryParser.shared.parse("100 Kb to B")
        #expect(match == nil)
    }

    @Test("Rejects mixed-case Bit-vs-Byte conflict: 100 Gb to MB")
    func rejectsMixedCaseGbToMB() {
        let match = UnitQueryParser.shared.parse("100 Gb to MB")
        #expect(match == nil)
    }

    @Test("Rejects mixed-case Bit-vs-Byte conflict: 100 Tb to GB")
    func rejectsMixedCaseTbToGB() {
        let match = UnitQueryParser.shared.parse("100 Tb to GB")
        #expect(match == nil)
    }

    @Test("Rejects mixed-case Bit-vs-Byte conflict: 100 Pb to TB")
    func rejectsMixedCasePbToTB() {
        let match = UnitQueryParser.shared.parse("100 Pb to TB")
        #expect(match == nil)
    }

    @Test("Rejects mixed-case Bit-vs-Byte conflicts on kilobits/kibibits tokens")
    func rejectsMixedCaseKilobitAndKibibitConflicts() {
        let kbConflict = UnitQueryParser.shared.parse("100 kB to Kb")
        let reverseKbConflict = UnitQueryParser.shared.parse("100 Kb to kb")
        let kibConflict = UnitQueryParser.shared.parse("100 Kib to KiB")
        #expect(kbConflict == nil)
        #expect(reverseKbConflict == nil)
        #expect(kibConflict == nil)
    }

    @Test("Rejects mixed-case SI milli-vs-mega conflicts: mHz, mJ, mPa")
    func rejectsMixedCaseMilliVsMegaConflicts() {
        let mhzMatch = UnitQueryParser.shared.parse("100 mHz to Hz")
        let mjMatch = UnitQueryParser.shared.parse("100 mJ to J")
        let mpaMatch = UnitQueryParser.shared.parse("100 mPa to Pa")
        #expect(mhzMatch == nil)
        #expect(mjMatch == nil)
        #expect(mpaMatch == nil)
    }

    @Test("Rejects uppercase SI-prefix inversion ML to L and pico-vs-peta pB to B")
    func rejectsMegaliterAndPicobyteConflicts() {
        let mlMatch = UnitQueryParser.shared.parse("100 ML to L")
        let pbMatch = UnitQueryParser.shared.parse("100 pB to B")
        #expect(mlMatch == nil)
        #expect(pbMatch == nil)
    }

    @Test("Accepts harmless lowercase storage and frequency queries")
    func acceptsHarmlessLowercaseQueries() throws {
        let storageMatch = try #require(UnitQueryParser.shared.parse("100 mb to kb"))
        let storageConverted = try #require(storageMatch.convertedValue)
        #expect(storageMatch.fromUnit.id == "storage.mb_si")
        #expect(storageMatch.toUnit?.id == "storage.kb_si")
        #expect(abs(storageConverted - 100_000.0) < 1e-12)

        let freqMatch = try #require(UnitQueryParser.shared.parse("100 mhz to khz"))
        let freqConverted = try #require(freqMatch.convertedValue)
        #expect(freqMatch.fromUnit.id == "freq.mhz")
        #expect(freqMatch.toUnit?.id == "freq.khz")
        #expect(abs(freqConverted - 100_000.0) < 1e-12)
    }

    @Test("Accepts exact valid mixed-case power and volume symbols: MW, mW, mL")
    func acceptsValidMixedCasePowerAndVolumeSymbols() throws {
        let megaWattMatch = try #require(UnitQueryParser.shared.parse("100 MW to kW"))
        let megaWattConverted = try #require(megaWattMatch.convertedValue)
        #expect(megaWattMatch.fromUnit.id == "power.mw_mega")
        #expect(megaWattMatch.toUnit?.id == "power.kw")
        #expect(abs(megaWattConverted - 100_000.0) < 1e-12)

        let milliWattMatch = try #require(UnitQueryParser.shared.parse("100 mW to W"))
        let milliWattConverted = try #require(milliWattMatch.convertedValue)
        #expect(milliWattMatch.fromUnit.id == "power.mw_milli")
        #expect(milliWattMatch.toUnit?.id == "power.w")
        #expect(abs(milliWattConverted - 0.1) < 1e-12)

        let milliLiterMatch = try #require(UnitQueryParser.shared.parse("100 mL to L"))
        let milliLiterConverted = try #require(milliLiterMatch.convertedValue)
        #expect(milliLiterMatch.fromUnit.id == "volume.ml")
        #expect(milliLiterMatch.toUnit?.id == "volume.l")
        #expect(abs(milliLiterConverted - 0.1) < 1e-12)
    }

    @Test("Accepts full-word mixed-case unit names and typographyBasePx forwarding")
    func acceptsFullWordNamesAndTypographyBasePx() throws {
        let wordMatch = try #require(UnitQueryParser.shared.parse("100 Megabytes to Kilobytes"))
        let wordConverted = try #require(wordMatch.convertedValue)
        #expect(wordMatch.fromUnit.id == "storage.mb_si")
        #expect(wordMatch.toUnit?.id == "storage.kb_si")
        #expect(abs(wordConverted - 100_000.0) < 1e-12)

        let remMatch = try #require(UnitQueryParser.shared.parse("2 rem to px", typographyBasePx: 20.0))
        let remConverted = try #require(remMatch.convertedValue)
        #expect(remMatch.category == .typography)
        #expect(abs(remConverted - 40.0) < 1e-12)
    }
}

// MARK: - Suite 2: POSIX Locale & Precision-Respecting Symmetric Scientific Formatting

@MainActor
@Suite("Suite 2 — POSIX Locale & Precision-Respecting Scientific Formatting")
struct UnitConverterPOSIXScientificFormattingTests {

    @Test("Scientific formatting respects decimalPrecision = 2")
    func scientificFormattingPrecision2() {
        let formatted = UnitConversionService.shared.formatValue(1.23456789e12, decimalPrecision: 2)
        #expect(formatted == "1.23e+12")
    }

    @Test("Scientific formatting respects decimalPrecision = 4")
    func scientificFormattingPrecision4() {
        let formatted = UnitConversionService.shared.formatValue(1.23456789e12, decimalPrecision: 4)
        #expect(formatted == "1.2346e+12")
    }

    @Test("Scientific formatting respects decimalPrecision = 6")
    func scientificFormattingPrecision6() {
        let formatted = UnitConversionService.shared.formatValue(1.23456789e12, decimalPrecision: 6)
        #expect(formatted == "1.234568e+12")
    }

    @Test("Scientific formatting respects decimalPrecision = 8")
    func scientificFormattingPrecision8() {
        let formatted = UnitConversionService.shared.formatValue(1.23456789e12, decimalPrecision: 8)
        #expect(formatted == "1.23456789e+12")
    }

    @Test("Negative large value uses symmetric scientific formatting")
    func negativeLargeScientificFormatting() {
        let formatted = UnitConversionService.shared.formatValue(-1.234567e12, decimalPrecision: 4)
        #expect(formatted == "-1.2346e+12")
    }

    @Test("Negative small value uses symmetric scientific formatting")
    func negativeSmallScientificFormatting() {
        let formatted = UnitConversionService.shared.formatValue(-0.0005, decimalPrecision: 2)
        #expect(formatted == "-5.00e-04")
    }

    @Test("Zero precision scientific formatting omits fractional digits symmetrically")
    func zeroPrecisionScientificFormatting() {
        let positive = UnitConversionService.shared.formatValue(1e12, decimalPrecision: 0)
        let negative = UnitConversionService.shared.formatValue(-1e12, decimalPrecision: 0)
        #expect(positive == "1e+12")
        #expect(negative == "-1e+12")
    }

    @Test("POSIX decimal formatting uses ASCII digits, dot decimal, and 3-digit comma grouping")
    func posixDecimalFormattingAndEdgeValues() {
        let grouped = UnitConversionService.shared.formatValue(1_000_000.25, decimalPrecision: 2)
        let negZero = UnitConversionService.shared.formatValue(-0.0, decimalPrecision: 2)
        let nanText = UnitConversionService.shared.formatValue(.nan, decimalPrecision: 2)
        let infText = UnitConversionService.shared.formatValue(.infinity, decimalPrecision: 2)

        #expect(grouped == "1,000,000.25")
        #expect(negZero == "0")
        #expect(nanText == "")
        #expect(infText == "")
    }

    @Test("Formatted POSIX and scientific values round-trip cleanly through UnitExpressionParser")
    func formattedValuesRoundTripThroughExpressionParser() throws {
        let decimalText = UnitConversionService.shared.formatValue(1_000_000.25, decimalPrecision: 2)
        let largeSciText = UnitConversionService.shared.formatValue(1.23456789e12, decimalPrecision: 4)
        let smallNegSciText = UnitConversionService.shared.formatValue(-0.0005, decimalPrecision: 2)

        let parsedDecimal = try UnitExpressionParser.evaluate(decimalText)
        let parsedLargeSci = try UnitExpressionParser.evaluate(largeSciText)
        let parsedSmallNegSci = try UnitExpressionParser.evaluate(smallNegSciText)

        #expect(abs(parsedDecimal - 1_000_000.25) < 1e-9)
        #expect(abs(parsedLargeSci - 1.2346e12) < 1e6)
        #expect(abs(parsedSmallNegSci - (-0.0005)) < 1e-12)
    }
}

// MARK: - Suite 3: Cross-Standard Digital Storage (GiB ⇄ GB)

@MainActor
@Suite("Suite 3 — Cross-Standard Digital Storage (GiB ⇄ GB)")
struct UnitConverterCrossStandardStorageTests {

    @Test("crossStandardUnits with SI primary returns 12 unique units preserving indices 0...6")
    func crossStandardUnitsSIPrimary() {
        let siUnits = ConversionCategory.digitalStorage.units(mode: .siDecimal)
        let combined = ConversionCategory.digitalStorage.crossStandardUnits(primaryMode: .siDecimal)
        let uniqueIDs = Set(combined.map(\.id))

        #expect(combined.count == 12)
        #expect(uniqueIDs.count == 12)
        #expect(Array(combined.prefix(7)) == siUnits)
        #expect(combined[7].id == "storage.kib_iec")
        #expect(combined[9].id == "storage.gib_iec")
        #expect(combined[11].id == "storage.pib_iec")
    }

    @Test("crossStandardUnits with IEC primary returns 12 unique units preserving indices 0...6")
    func crossStandardUnitsIECPrimary() {
        let iecUnits = ConversionCategory.digitalStorage.units(mode: .binaryIEC)
        let combined = ConversionCategory.digitalStorage.crossStandardUnits(primaryMode: .binaryIEC)
        let uniqueIDs = Set(combined.map(\.id))

        #expect(combined.count == 12)
        #expect(uniqueIDs.count == 12)
        #expect(Array(combined.prefix(7)) == iecUnits)
        #expect(combined[7].id == "storage.kb_si")
        #expect(combined[9].id == "storage.gb_si")
        #expect(combined[11].id == "storage.pb_si")
    }

    @Test("crossStandardUnits for non-storage categories matches standard units")
    func crossStandardUnitsNonStorageUnchanged() {
        let standardLength = ConversionCategory.length.units(mode: .binaryIEC)
        let crossLength = ConversionCategory.length.crossStandardUnits(primaryMode: .binaryIEC)
        #expect(crossLength == standardLength)
    }

    @Test("unitIndex resolves alternate standard units only when includeCrossStandard is true")
    func unitIndexCrossStandardFlagBehavior() {
        let gbInIEC = ConversionCategory.digitalStorage.unitIndex(
            matchingStoredName: "Gigabytes (GB)",
            mode: .binaryIEC,
            includeCrossStandard: true
        )
        let gbInIECStrict = ConversionCategory.digitalStorage.unitIndex(
            matchingStoredName: "Gigabytes (GB)",
            mode: .binaryIEC,
            includeCrossStandard: false
        )
        let legacyIndex = ConversionCategory.digitalStorage.unitIndex(
            matchingStoredName: "Gigabytes/Gibibytes",
            mode: .binaryIEC,
            includeCrossStandard: true
        )

        #expect(gbInIEC == 9)
        #expect(gbInIECStrict == nil)
        #expect(legacyIndex == 4)
    }

    @Test("applySmartQuery '1 gib to gb' selects IEC mode, GiB -> GB, and outputs 1.07")
    func applySmartQueryOneGiBToGB() {
        let vm = UnitConverterViewModel()
        let applied = vm.applySmartQuery("1 gib to gb")

        #expect(applied == true)
        #expect(vm.selectedCategory == .digitalStorage)
        #expect(vm.digitalStorageMode == .binaryIEC)
        #expect(vm.fromUnit.id == "storage.gib_iec")
        #expect(vm.toUnit.id == "storage.gb_si")
        #expect(vm.toValueString == "1.07")
    }

    @Test("applySmartQuery '512 gb to gib' selects SI mode and GB -> GiB")
    func applySmartQuery512GBToGiB() {
        let vm = UnitConverterViewModel()
        let applied = vm.applySmartQuery("512 gb to gib")

        #expect(applied == true)
        #expect(vm.selectedCategory == .digitalStorage)
        #expect(vm.digitalStorageMode == .siDecimal)
        #expect(vm.fromUnit.id == "storage.gb_si")
        #expect(vm.toUnit.id == "storage.gib_iec")
        #expect(vm.toValueString == "476.84")
    }

    @Test("Pinning GiB ⇄ GB persists to isolated disk and restores both units in a fresh ViewModel")
    func pinPersistReloadAndApplyCrossStandardPair() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm1 = UnitConverterViewModel(storage: storage, persistsChanges: true)
        let applied = vm1.applySmartQuery("1 gib to gb")
        #expect(applied == true)

        let pinned = try #require(vm1.pinCurrentPair())
        #expect(pinned.fromUnitID == "storage.gib_iec")
        #expect(pinned.toUnitID == "storage.gb_si")
        #expect(pinned.storageModeRawValue == DigitalStorageMode.binaryIEC.rawValue)

        let vm2 = UnitConverterViewModel(storage: storage, persistsChanges: true)
        vm2.selectedCategory = .length
        let loadedPair = try #require(vm2.pinnedPairs.first)
        vm2.applyPinnedPair(loadedPair)

        #expect(vm2.selectedCategory == .digitalStorage)
        #expect(vm2.digitalStorageMode == .binaryIEC)
        #expect(vm2.fromUnit.id == "storage.gib_iec")
        #expect(vm2.toUnit.id == "storage.gb_si")
    }

    @Test("Saving 1 GiB -> GB to History and calling loadFromHistory restores both units")
    func saveAndLoadCrossStandardHistoryRecord() throws {
        let vm = UnitConverterViewModel()
        let applied = vm.applySmartQuery("1 gib to gb")
        #expect(applied == true)

        let savedRecord = try #require(vm.saveCurrentToHistory())
        #expect(savedRecord.fromUnitID == "storage.gib_iec")
        #expect(savedRecord.toUnitID == "storage.gb_si")
        #expect(savedRecord.storageModeRawValue == DigitalStorageMode.binaryIEC.rawValue)

        vm.selectedCategory = .temperature
        vm.digitalStorageMode = .siDecimal
        vm.loadFromHistory(savedRecord)

        #expect(vm.selectedCategory == .digitalStorage)
        #expect(vm.digitalStorageMode == .binaryIEC)
        #expect(vm.fromUnit.id == "storage.gib_iec")
        #expect(vm.toUnit.id == "storage.gb_si")
        #expect(vm.toValueString == "1.07")
    }

    @Test("Per-category Digital Storage preference persists storageModeRawValue and cross-standard units")
    func persistPerCategoryDigitalStoragePreferenceAcrossReload() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm1 = UnitConverterViewModel(storage: storage, persistsChanges: true)
        let applied = vm1.applySmartQuery("1 gib to gb")
        #expect(applied == true)

        vm1.selectedCategory = .length
        vm1.digitalStorageMode = .siDecimal

        let vm2 = UnitConverterViewModel(storage: storage, persistsChanges: true)
        #expect(vm2.selectedCategory == .length)

        vm2.selectedCategory = .digitalStorage
        #expect(vm2.digitalStorageMode == .binaryIEC)
        #expect(vm2.fromUnit.id == "storage.gib_iec")
        #expect(vm2.toUnit.id == "storage.gb_si")
    }
}

// MARK: - Suite 4: Target-Input (TO) Exact Unrounded State & Rounding Loop Elimination

@MainActor
@Suite("Suite 4 — Target-Input Exact Unrounded State & Rounding Loop Elimination")
struct UnitConverterTargetInputExactStateTests {

    private func makeMetersToFeetVM(precision: Int = 2) -> UnitConverterViewModel {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4 // Meters (m)
        vm.toUnitIndex = 7   // Feet (ft)
        vm.decimalPrecision = precision
        return vm
    }

    @Test("Target input '1' ft formats source meters to '0.3' while preserving exact target side")
    func targetInputFormatsSourceMeters() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"

        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "0.3")
        #expect(vm.toValueString == "1")
    }

    @Test("Compare matrix in target mode uses unrounded source (Feet == '1', Inches == '12')")
    func targetInputCompareMatrixHasZeroRoundingDrift() throws {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"

        let feetRow = try #require(vm.allConversions.first(where: { $0.name == "Feet (ft)" }))
        let inchesRow = try #require(vm.allConversions.first(where: { $0.name == "Inches (in)" }))

        #expect(feetRow.value == "1")
        #expect(inchesRow.value == "12")
    }

    @Test("Compound readout in target mode uses unrounded source ('1 ft 0 in')")
    func targetInputCompoundReadoutUsesExactSource() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"

        let compoundFormatted = vm.activeCompoundReadout?.formatted
        #expect(compoundFormatted == "1 ft 0 in")
    }

    @Test("Changing decimalPrecision in target mode recomputes source from exact target")
    func precisionChangeInTargetModeUpdatesSourceWithoutDriftingTarget() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        #expect(vm.fromValueString == "0.3")

        vm.decimalPrecision = 4
        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3048")
    }

    @Test("Below absolute zero check uses exact unrounded value in target mode (-459.671 °F)")
    func targetInputBelowAbsoluteZeroUsesExactValue() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .temperature
        vm.fromUnitIndex = 0 // Celsius (°C)
        vm.toUnitIndex = 1   // Fahrenheit (°F)
        vm.decimalPrecision = 2
        vm.toValueString = "-459.671"

        #expect(vm.fromValueString == "-273.15")
        #expect(vm.isBelowAbsoluteZero == true)
    }

    @Test("makeRecord in target mode emits mathematically true target->source equation")
    func makeRecordInTargetModeRecordsTrueDirection() throws {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"

        let record = try #require(vm.makeRecord())
        #expect(record.category == ConversionCategory.length.rawValue)
        #expect(record.fromValue == "1")
        #expect(record.fromUnit == "Feet (ft)")
        #expect(record.toValue == "0.3")
        #expect(record.toUnit == "Meters (m)")
        #expect(record.fromUnitID == "length.ft")
        #expect(record.toUnitID == "length.m")
        #expect(record.storageModeRawValue == nil)
    }

    @Test("isExpressionInput reflects target expression when activeInputSide is .target")
    func isExpressionInputTracksActiveTargetSide() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "10 + 5"
        #expect(vm.activeInputSide == .target)
        #expect(vm.isExpressionInput == true)

        vm.toValueString = "15"
        #expect(vm.isExpressionInput == false)
    }

    @Test("Changing typographyBasePx in target mode updates rem source without drifting px target")
    func typographyBasePxChangeInTargetModePreservesTarget() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .typography
        vm.fromUnitIndex = 3 // Root em (rem)
        vm.toUnitIndex = 0   // Pixels (px)
        vm.typographyBasePx = 16.0
        vm.toValueString = "40"

        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "2.5")
        #expect(vm.toValueString == "40")

        vm.typographyBasePx = 20.0
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "2")
        #expect(vm.toValueString == "40")
    }

    @Test("Empty target input clears source output, compare matrix, and record eligibility")
    func emptyTargetInputClearsDerivedState() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        vm.toValueString = ""

        #expect(vm.fromValueString == "")
        #expect(vm.allConversions.isEmpty)
        #expect(vm.makeRecord() == nil)
    }
}

// MARK: - Suite 5: Feet & Inches Swap, Atomic Compare From, Undo Completeness & Hero Input Guard

@MainActor
@Suite("Suite 5 — Feet & Inches Swap, Atomic Compare, Undo Completeness & Hero Guard")
struct UnitConverterSwapUndoAndHeroGuardTests {

    @Test("Swapping 5' 11\" out of Feet normalizes input and Undo restores verbatim")
    func swapUnitsNormalizesFeetInchesAndUndoRestoresVerbatim() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 4   // Meters (m)
        vm.fromValueString = "5' 11\""
        vm.undoStack.removeAll()

        vm.swapUnits()

        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toUnit.id == "length.ft")
        #expect(vm.fromValueString == "5.91666667")
        #expect(!vm.toValueString.isEmpty)
        #expect(!vm.allConversions.isEmpty)

        vm.undo()

        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.toUnit.id == "length.m")
        #expect(vm.fromValueString == "5' 11\"")
    }

    @Test("Changing fromUnitIndex away from Feet normalizes 5' 11\" cleanly")
    func switchingFromUnitAwayFromFeetNormalizesInput() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 3   // Centimeters (cm)
        vm.fromValueString = "5' 11\""
        vm.undoStack.removeAll()

        vm.fromUnitIndex = 4 // Meters (m)

        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.fromValueString == "5.91666667")
        #expect(!vm.toValueString.isEmpty)

        vm.undo()

        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.fromValueString == "5' 11\"")
    }

    @Test("Swapping Feet & Inches with typographic curly and prime quotes normalizes cleanly")
    func swapUnitsNormalizesCurlyAndPrimeQuotes() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7
        vm.toUnitIndex = 4
        vm.fromValueString = "5\u{2019} 11\u{201D}"

        vm.swapUnits()
        #expect(vm.fromValueString == "5.91666667")
        #expect(!vm.toValueString.isEmpty)

        vm.undo()
        vm.fromValueString = "5\u{2032} 11\u{2033}"
        vm.swapUnits()
        #expect(vm.fromValueString == "5.91666667")
        #expect(!vm.toValueString.isEmpty)
    }

    @Test("setSourceFromCompare updates unit and converted value in a single Undo step")
    func setSourceFromCompareIsAtomicUndoStep() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4 // Meters (m)
        vm.toUnitIndex = 7   // Feet (ft)
        vm.fromValueString = "1"
        vm.undoStack.removeAll()

        vm.setSourceFromCompare(unitIndex: 6) // Inches (in)

        #expect(vm.undoStack.count == 1)
        #expect(vm.fromUnit.id == "length.in")
        #expect(vm.fromValueString == "39.37007874")
        #expect(vm.toValueString == "3.28")

        vm.undo()

        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.fromValueString == "1")
    }

    @Test("setSourceFromCompare safely no-ops for same index and out-of-bounds indices")
    func setSourceFromCompareNoOpsForInvalidIndices() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4
        vm.toUnitIndex = 7
        vm.fromValueString = "10"
        vm.undoStack.removeAll()

        vm.setSourceFromCompare(unitIndex: 4)
        vm.setSourceFromCompare(unitIndex: -1)
        vm.setSourceFromCompare(unitIndex: 999)

        #expect(vm.undoStack.isEmpty)
        #expect(vm.fromUnitIndex == 4)
        #expect(vm.fromValueString == "10")
    }

    @Test("clearSourceToZero resets expression to '0' and records Undo")
    func clearSourceToZeroRecordsUndoAndNoOpsWhenZero() {
        let vm = UnitConverterViewModel()
        vm.fromValueString = "1920 / 2"
        vm.undoStack.removeAll()

        vm.clearSourceToZero()
        #expect(vm.fromValueString == "0")
        #expect(vm.undoStack.count == 1)

        // Repeated clear when already "0" must not push another snapshot.
        vm.clearSourceToZero()
        #expect(vm.undoStack.count == 1)

        vm.undo()
        #expect(vm.fromValueString == "1920 / 2")
    }

    @Test("typographyBasePx change is captured in Undo/Redo snapshots")
    func typographyBasePxUndoAndRedoRoundTrip() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .typography
        vm.fromUnitIndex = 3 // Root em (rem)
        vm.toUnitIndex = 0   // Pixels (px)
        vm.fromValueString = "1"
        vm.undoStack.removeAll()
        vm.redoStack.removeAll()

        #expect(vm.typographyBasePx == 16.0)
        #expect(vm.toValueString == "16")

        vm.typographyBasePx = 20.0
        #expect(vm.typographyBasePx == 20.0)
        #expect(vm.toValueString == "20")

        vm.undo()
        #expect(vm.typographyBasePx == 16.0)
        #expect(vm.toValueString == "16")

        vm.redo()
        #expect(vm.typographyBasePx == 20.0)
        #expect(vm.toValueString == "20")
    }

    @Test("typographyBasePx clamps non-positive and non-finite inputs safely")
    func typographyBasePxClampsInvalidValues() {
        let vm = UnitConverterViewModel()
        vm.typographyBasePx = 0.0
        #expect(vm.typographyBasePx == 1.0)

        vm.typographyBasePx = .nan
        #expect(vm.typographyBasePx == 16.0)
    }

    @Test("Hero input guard allows valid scientific notation including trailing decimal before exponent")
    func heroInputGuardAllowsValidScientificNotation() {
        let a = UnitConverterHeroCard.isAllowedInput("1.e3", allowsFeetInches: false)
        let b = UnitConverterHeroCard.isAllowedInput("1.5e3", allowsFeetInches: false)
        let c = UnitConverterHeroCard.isAllowedInput("1.e-2", allowsFeetInches: false)
        let d = UnitConverterHeroCard.isAllowedInput("1.e+4", allowsFeetInches: false)
        let e = UnitConverterHeroCard.isAllowedInput("2E5", allowsFeetInches: false)

        #expect(a == true)
        #expect(b == true)
        #expect(c == true)
        #expect(d == true)
        #expect(e == true)
    }

    @Test("Hero input guard rejects malformed scientific notation and non-numeric letters")
    func heroInputGuardRejectsMalformedScientificNotation() {
        let leadingDotExp = UnitConverterHeroCard.isAllowedInput(".e3", allowsFeetInches: false)
        let bareExpDigits = UnitConverterHeroCard.isAllowedInput("e3", allowsFeetInches: false)
        let loneExp = UnitConverterHeroCard.isAllowedInput("e", allowsFeetInches: false)
        let doubleDotExp = UnitConverterHeroCard.isAllowedInput("1..e3", allowsFeetInches: false)
        let signBeforeExp = UnitConverterHeroCard.isAllowedInput("+e2", allowsFeetInches: false)
        let trailingLetters = UnitConverterHeroCard.isAllowedInput("1e3abc", allowsFeetInches: false)

        #expect(leadingDotExp == false)
        #expect(bareExpDigits == false)
        #expect(loneExp == false)
        #expect(doubleDotExp == false)
        #expect(signBeforeExp == false)
        #expect(trailingLetters == false)
    }

    @Test("Hero input guard enforces allowsFeetInches for straight, curly, and prime quotes")
    func heroInputGuardEnforcesFeetInchesQuotes() {
        let straightAllowed = UnitConverterHeroCard.isAllowedInput("5' 11\"", allowsFeetInches: true)
        let straightBlocked = UnitConverterHeroCard.isAllowedInput("5' 11\"", allowsFeetInches: false)
        let curlyAllowed = UnitConverterHeroCard.isAllowedInput("5\u{2019} 11\u{201D}", allowsFeetInches: true)
        let curlyBlocked = UnitConverterHeroCard.isAllowedInput("5\u{2019} 11\u{201D}", allowsFeetInches: false)
        let primeAllowed = UnitConverterHeroCard.isAllowedInput("5\u{2032} 11\u{2033}", allowsFeetInches: true)
        let primeBlocked = UnitConverterHeroCard.isAllowedInput("5\u{2032} 11\u{2033}", allowsFeetInches: false)

        #expect(straightAllowed == true)
        #expect(straightBlocked == false)
        #expect(curlyAllowed == true)
        #expect(curlyBlocked == false)
        #expect(primeAllowed == true)
        #expect(primeBlocked == false)
    }
}

// MARK: - Suite 6: Save Outcome, Live Cross-Surface Sync & History Hygiene

@MainActor
@Suite("Suite 6 — Save Outcome, Live Cross-Surface Sync & History Hygiene")
struct UnitConverterSaveSyncAndHygieneTests {

    @Test("saveCurrentToHistoryOutcome distinguishes .saved from consecutive .duplicate")
    func saveOutcomeDistinguishesSavedAndDuplicate() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4
        vm.toUnitIndex = 7
        vm.fromValueString = "10"

        let firstOutcome = vm.saveCurrentToHistoryOutcome()
        let firstWasSaved: Bool
        switch firstOutcome {
        case .saved:
            firstWasSaved = true
        case .duplicate, .invalid:
            firstWasSaved = false
        }
        #expect(firstWasSaved == true)
        #expect(vm.history.count == 1)

        let secondOutcome = vm.saveCurrentToHistoryOutcome()
        #expect(secondOutcome == .duplicate)
        #expect(vm.history.count == 1)

        vm.fromValueString = "20"
        let thirdOutcome = vm.saveCurrentToHistoryOutcome()
        let thirdWasSaved: Bool
        switch thirdOutcome {
        case .saved:
            thirdWasSaved = true
        case .duplicate, .invalid:
            thirdWasSaved = false
        }
        #expect(thirdWasSaved == true)
        #expect(vm.history.count == 2)
    }

    @Test("saveCurrentToHistoryOutcome returns .invalid on empty or malformed input")
    func saveOutcomeReturnsInvalidForEmptyOrMalformedInput() {
        let vm = UnitConverterViewModel()
        vm.fromValueString = ""
        #expect(vm.saveCurrentToHistoryOutcome() == .invalid)

        vm.fromValueString = "1 +"
        #expect(vm.saveCurrentToHistoryOutcome() == .invalid)
    }

    @Test("favoritesDidChangeNotification live-syncs pinnedPairs without polluting undoStack")
    func favoritesNotificationLiveSyncsWithoutUndoPollution() async throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm = UnitConverterViewModel(storage: storage, persistsChanges: true)
        vm.undoStack.removeAll()

        let externalPair = PinnedConversionPair(
            categoryRawValue: ConversionCategory.digitalStorage.rawValue,
            fromUnitID: "storage.gib_iec",
            toUnitID: "storage.gb_si",
            fromUnitName: "Gibibytes (GiB)",
            toUnitName: "Gigabytes (GB)",
            fromSymbol: "GiB",
            toSymbol: "GB",
            storageModeRawValue: DigitalStorageMode.binaryIEC.rawValue,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        storage.saveFavorites([externalPair])

        let synced = await waitUntil {
            vm.pinnedPairs == [externalPair]
        }
        #expect(synced == true)
        #expect(vm.undoStack.isEmpty)
    }

    @Test("preferencesDidChangeNotification live-syncs decimalPrecision and typographyBasePx without polluting undoStack")
    func preferencesNotificationLiveSyncsWithoutUndoPollution() async throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm = UnitConverterViewModel(storage: storage, persistsChanges: true)
        vm.selectedCategory = .typography
        vm.fromUnitIndex = 3 // Root em (rem)
        vm.toUnitIndex = 0   // Pixels (px)
        vm.fromValueString = "1"
        vm.undoStack.removeAll()

        var updatedPrefs = storage.loadPreferences()
        updatedPrefs.decimalPrecision = 4
        updatedPrefs.typographyBasePx = 20.0
        storage.savePreferences(updatedPrefs)

        let synced = await waitUntil {
            vm.decimalPrecision == 4 && vm.typographyBasePx == 20.0
        }
        #expect(synced == true)
        #expect(vm.toValueString == "20")
        #expect(vm.undoStack.isEmpty)
    }

    @Test("historyDidChangeNotification live-syncs history without polluting undoStack")
    func historyNotificationLiveSyncsWithoutUndoPollution() async throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm = UnitConverterViewModel(storage: storage, persistsChanges: true)
        vm.undoStack.removeAll()

        let externalRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "5",
            fromUnit: "Feet (ft)",
            toValue: "1.52",
            toUnit: "Meters (m)",
            timestamp: Date(),
            fromUnitID: "length.ft",
            toUnitID: "length.m",
            storageModeRawValue: nil
        )
        let appendResult = storage.appendHistoryRecord(externalRecord)
        #expect(appendResult.didInsert == true)

        let synced = await waitUntil {
            vm.history.count == 1 && vm.history.first?.id == externalRecord.id
        }
        #expect(synced == true)
        #expect(vm.undoStack.isEmpty)
    }

    @Test("Notifications from a different store path are ignored")
    func notificationsFromDifferentStorePathAreIgnored() async throws {
        let tempDirA = try makeIsolatedTempDirectory()
        let tempDirB = try makeIsolatedTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: tempDirA)
            try? FileManager.default.removeItem(at: tempDirB)
        }

        let storageA = HistoryStorageService(baseDirectoryURL: tempDirA, legacyDefaults: nil)
        let storageB = HistoryStorageService(baseDirectoryURL: tempDirB, legacyDefaults: nil)

        let vmA = UnitConverterViewModel(storage: storageA, persistsChanges: true)
        #expect(vmA.decimalPrecision == 2)
        #expect(vmA.typographyBasePx == 16.0)
        #expect(vmA.pinnedPairs.isEmpty)
        #expect(vmA.history.isEmpty)

        let foreignPair = PinnedConversionPair(
            categoryRawValue: ConversionCategory.length.rawValue,
            fromUnitID: "length.m",
            toUnitID: "length.ft",
            fromUnitName: "Meters (m)",
            toUnitName: "Feet (ft)",
            fromSymbol: "m",
            toSymbol: "ft"
        )
        storageB.saveFavorites([foreignPair])
        storageB.savePreferences(
            UnitConverterPreferences(
                decimalPrecision: 6,
                typographyBasePx: 24.0
            )
        )
        let _ = storageB.appendHistoryRecord(
            ConversionRecord(
                category: ConversionCategory.length.rawValue,
                fromValue: "1",
                fromUnit: "Meters (m)",
                toValue: "3.28",
                toUnit: "Feet (ft)",
                timestamp: Date()
            )
        )

        try? await Task.sleep(for: .milliseconds(60))

        #expect(vmA.pinnedPairs.isEmpty)
        #expect(vmA.decimalPrecision == 2)
        #expect(vmA.typographyBasePx == 16.0)
        #expect(vmA.history.isEmpty)
    }

    @Test("Non-Digital-Storage makeRecord leaves storageModeRawValue nil")
    func nonDigitalStorageRecordHasNilStorageMode() throws {
        let vm = UnitConverterViewModel()
        vm.digitalStorageMode = .binaryIEC
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4
        vm.toUnitIndex = 7
        vm.fromValueString = "5"

        let record = try #require(vm.makeRecord())
        #expect(record.storageModeRawValue == nil)
    }

    @Test("Loading a non-Digital-Storage history record with nil storageModeRawValue preserves binaryIEC mode")
    func loadingNonDigitalStorageHistoryPreservesBinaryIECMode() {
        let vm = UnitConverterViewModel()
        vm.digitalStorageMode = .binaryIEC

        let lengthRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "10",
            fromUnit: "Meters (m)",
            toValue: "32.81",
            toUnit: "Feet (ft)",
            timestamp: Date(),
            fromUnitID: "length.m",
            toUnitID: "length.ft",
            storageModeRawValue: nil
        )

        vm.loadFromHistory(lengthRecord)

        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toUnit.id == "length.ft")
        #expect(vm.digitalStorageMode == .binaryIEC)
    }
}

// MARK: - Suite 7: Final Seal Audit Regressions

@MainActor
@Suite("Unit Converter v0.3.2 Final Seal Audit Regressions")
struct UnitConverterFinalSealAuditRegressionTests {

    private func makeMetersToFeetVM(precision: Int = 2) -> UnitConverterViewModel {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4 // Meters (m)
        vm.toUnitIndex = 7   // Feet (ft)
        vm.decimalPrecision = precision
        return vm
    }

    // MARK: - 1. TO-Side Fidelity Across Unit Changes, Swap, and Undo/Redo

    @Test("TO mode: changing fromUnitIndex from m to cm preserves exact target '1 ft' and outputs '30.48'")
    func targetModeChangingFromUnitPreservesExactTarget() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "0.3")

        vm.fromUnitIndex = 3 // Centimeters (cm)

        #expect(vm.activeInputSide == .target)
        #expect(vm.fromUnit.id == "length.cm")
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "30.48")
    }

    @Test("TO mode: changing fromUnitIndex supports faithful Undo and Redo")
    func targetModeChangingFromUnitUndoAndRedo() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        vm.undoStack.removeAll()
        vm.redoStack.removeAll()

        vm.fromUnitIndex = 3 // Centimeters (cm)
        #expect(vm.fromValueString == "30.48")

        vm.undo()
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3")

        vm.redo()
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromUnit.id == "length.cm")
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "30.48")
    }

    @Test("TO mode: Undo after decimalPrecision 2 -> 4 restores target '1', source '0.3', and exact compare matrix")
    func targetModePrecisionChangeUndoRestoresExactTargetAndMatrix() throws {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        vm.undoStack.removeAll()

        vm.decimalPrecision = 4
        #expect(vm.fromValueString == "0.3048")
        #expect(vm.toValueString == "1")

        vm.undo()

        #expect(vm.decimalPrecision == 2)
        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3")

        let feetRow = try #require(vm.allConversions.first(where: { $0.name == "Feet (ft)" }))
        let inchesRow = try #require(vm.allConversions.first(where: { $0.name == "Inches (in)" }))
        #expect(feetRow.value == "1")
        #expect(inchesRow.value == "12")
    }

    @Test("TO mode: Undo after typographyBasePx change restores exact target and source")
    func targetModeTypographyBasePxUndoRestoresTargetState() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .typography
        vm.fromUnitIndex = 3 // Root em (rem)
        vm.toUnitIndex = 0   // Pixels (px)
        vm.typographyBasePx = 16.0
        vm.toValueString = "40"
        vm.undoStack.removeAll()

        vm.typographyBasePx = 20.0
        #expect(vm.fromValueString == "2")
        #expect(vm.toValueString == "40")

        vm.undo()
        #expect(vm.typographyBasePx == 16.0)
        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "40")
        #expect(vm.fromValueString == "2.5")
    }

    @Test("TO mode: swapUnits preserves full unrounded 0.3048 source precision and Undo restores TO mode")
    func targetModeSwapUnitsPreservesUnroundedPrecision() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        #expect(vm.fromValueString == "0.3")
        vm.undoStack.removeAll()

        vm.swapUnits()

        #expect(vm.activeInputSide == .source)
        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.toUnit.id == "length.m")
        #expect(vm.fromValueString == "0.3048")

        let expectedPrec2 = UnitConversionService.shared.formatValue(
            UnitConversionService.shared.convert(value: 0.3048, from: vm.fromUnit, to: vm.toUnit),
            decimalPrecision: 2
        )
        #expect(vm.toValueString == expectedPrec2)

        vm.decimalPrecision = 4
        let expectedPrec4 = UnitConversionService.shared.formatValue(
            UnitConversionService.shared.convert(value: 0.3048, from: vm.fromUnit, to: vm.toUnit),
            decimalPrecision: 4
        )
        #expect(expectedPrec4 == "0.0929")
        #expect(vm.toValueString == expectedPrec4)

        vm.undo() // undo precision
        vm.undo() // undo swap
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toUnit.id == "length.ft")
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3")
    }

    @Test("TO mode: changing toUnitIndex away from Feet normalizes 5' 11\" cleanly and supports Undo")
    func targetModeFeetInchesToUnitChangeNormalizesCleanly() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "5' 11\""
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "1.8")
        vm.undoStack.removeAll()

        vm.toUnitIndex = 3 // Centimeters (cm)

        #expect(vm.activeInputSide == .target)
        #expect(vm.toUnit.id == "length.cm")
        #expect(vm.toValueString == "5.91666667")
        #expect(vm.fromValueString == "0.06")
        #expect(!vm.allConversions.isEmpty)

        vm.undo()
        #expect(vm.activeInputSide == .target)
        #expect(vm.toUnit.id == "length.ft")
        #expect(vm.toValueString == "5' 11\"")
        #expect(vm.fromValueString == "1.8")
    }

    @Test("TO mode: changing toUnitIndex with numeric input keeps target value exact and recomputes source")
    func targetModeNumericToUnitChangeRecomputesFromTarget() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "10"
        #expect(vm.fromValueString == "3.05")

        vm.toUnitIndex = 6 // Inches (in)

        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "10")
        #expect(vm.fromValueString == "0.25")
    }

    @Test("UnitConverterSnapshot keeps backward-compatible defaults and distinguishes target-mode state")
    func snapshotBackwardCompatibleDefaultsAndEquality() {
        let legacySnapshot = UnitConverterSnapshot(
            category: .length,
            digitalStorageMode: .siDecimal,
            fromUnitIndex: 4,
            toUnitIndex: 7,
            fromValueString: "0.3",
            decimalPrecision: 2
        )
        #expect(legacySnapshot.typographyBasePx == 16.0)
        #expect(legacySnapshot.toValueString == "")
        #expect(legacySnapshot.activeInputSideIsTarget == false)

        let targetSnapshot = UnitConverterSnapshot(
            category: .length,
            digitalStorageMode: .siDecimal,
            fromUnitIndex: 4,
            toUnitIndex: 7,
            fromValueString: "0.3",
            decimalPrecision: 2,
            typographyBasePx: 16.0,
            toValueString: "1",
            activeInputSideIsTarget: true
        )
        #expect(legacySnapshot != targetSnapshot)
    }

    // MARK: - 2. Digital Storage Mode Persistence & Pinned Pair Safety

    @Test("Digital Storage SI -> IEC toggle persists categoryUnits so switching categories preserves IEC")
    func digitalStorageTogglePersistsAcrossCategorySwitch() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .digitalStorage
        #expect(vm.digitalStorageMode == .siDecimal)

        vm.digitalStorageMode = .binaryIEC
        #expect(
            vm.preferences.categoryUnits[ConversionCategory.digitalStorage.rawValue]?.storageModeRawValue
                == DigitalStorageMode.binaryIEC.rawValue
        )

        vm.selectedCategory = .length
        vm.selectedCategory = .digitalStorage
        #expect(vm.digitalStorageMode == .binaryIEC)
    }

    @Test("Digital Storage SI -> IEC -> SI toggles persist across isolated disk reload")
    func digitalStorageTogglePersistsAcrossDiskReload() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm1 = UnitConverterViewModel(storage: storage, persistsChanges: true)
        vm1.selectedCategory = .digitalStorage
        vm1.digitalStorageMode = .binaryIEC
        vm1.selectedCategory = .length

        let vm2 = UnitConverterViewModel(storage: storage, persistsChanges: true)
        #expect(vm2.selectedCategory == .length)
        vm2.selectedCategory = .digitalStorage
        #expect(vm2.digitalStorageMode == .binaryIEC)

        vm2.digitalStorageMode = .siDecimal
        vm2.selectedCategory = .weight
        vm2.selectedCategory = .digitalStorage
        #expect(vm2.digitalStorageMode == .siDecimal)
    }

    @Test("applyPinnedPair switching from Length 5' 11\" to Data Rate normalizes input and computes output")
    func applyPinnedPairLeavingLengthFeetNormalizesFeetInches() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 4   // Meters (m)
        vm.fromValueString = "5' 11\""
        vm.undoStack.removeAll()

        let dataRatePair = PinnedConversionPair(
            categoryRawValue: ConversionCategory.dataTransfer.rawValue,
            fromUnitID: "rate.mbps",
            toUnitID: "rate.MBps",
            fromUnitName: "Megabits per Second (Mbps)",
            toUnitName: "Megabytes per Second (MB/s)",
            fromSymbol: "Mbps",
            toSymbol: "MB/s"
        )

        vm.applyPinnedPair(dataRatePair)

        #expect(vm.selectedCategory == .dataTransfer)
        #expect(vm.fromUnit.id == "rate.mbps")
        #expect(vm.toUnit.id == "rate.MBps")
        #expect(vm.activeInputSide == .source)
        #expect(vm.fromValueString == "5.91666667")
        #expect(!vm.toValueString.isEmpty)
        #expect(!vm.allConversions.isEmpty)

        vm.undo()
        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.fromValueString == "5' 11\"")
    }

    @Test("applyPinnedPair staying on Length Feet preserves 5' 11\" verbatim")
    func applyPinnedPairStayingOnLengthFeetPreservesFeetInches() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 4   // Meters (m)
        vm.fromValueString = "5' 11\""

        let feetToCmPair = PinnedConversionPair(
            categoryRawValue: ConversionCategory.length.rawValue,
            fromUnitID: "length.ft",
            toUnitID: "length.cm",
            fromUnitName: "Feet (ft)",
            toUnitName: "Centimeters (cm)",
            fromSymbol: "ft",
            toSymbol: "cm"
        )

        vm.applyPinnedPair(feetToCmPair)

        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.toUnit.id == "length.cm")
        #expect(vm.fromValueString == "5' 11\"")
        #expect(vm.toValueString == "180.34")
    }

    @Test("applyPinnedPair from TO mode resets activeInputSide to .source and Undo restores TO mode")
    func applyPinnedPairFromTargetModeResetsSideAndUndoes() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        vm.undoStack.removeAll()

        let weightPair = PinnedConversionPair(
            categoryRawValue: ConversionCategory.weight.rawValue,
            fromUnitID: "weight.kg",
            toUnitID: "weight.lb",
            fromUnitName: "Kilograms (kg)",
            toUnitName: "Pounds (lb)",
            fromSymbol: "kg",
            toSymbol: "lb"
        )

        vm.applyPinnedPair(weightPair)

        #expect(vm.selectedCategory == .weight)
        #expect(vm.activeInputSide == .source)
        #expect(!vm.toValueString.isEmpty)

        vm.undo()
        #expect(vm.selectedCategory == .length)
        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3")
    }

    // MARK: - 3. Mixed-Case /sec Data-Rate Alias Guard

    @Test("UnitQueryParser: 100 Mb/sec to MB/s converts Megabits/s to Megabytes/s (12.5)")
    func queryParserMbPerSecToMBPerSec() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 Mb/sec to MB/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.mbps")
        #expect(match.toUnit?.id == "rate.MBps")
        #expect(abs(converted - 12.5) < 1e-12)
    }

    @Test("UnitQueryParser: 100 Gb/sec to GB/s converts Gigabits/s to Gigabytes/s (12.5)")
    func queryParserGbPerSecToGBPerSec() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 Gb/sec to GB/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.gbps")
        #expect(match.toUnit?.id == "rate.GBps")
        #expect(abs(converted - 12.5) < 1e-12)
    }

    @Test("UnitQueryParser: 100 Kb/sec to KB/s converts Kilobits/s to Kilobytes/s (12.5)")
    func queryParserKbPerSecToKBPerSec() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 Kb/sec to KB/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.kbps")
        #expect(match.toUnit?.id == "rate.KBps")
        #expect(abs(converted - 12.5) < 1e-12)
    }

    @Test("UnitQueryParser: uppercase MB/sec, KB/sec, GB/sec convert Bytes/s to Bits/s (800)")
    func queryParserBytePerSecToBitsPerSec() throws {
        let mbMatch = try #require(UnitQueryParser.shared.parse("100 MB/sec to Mbps"))
        #expect(mbMatch.fromUnit.id == "rate.MBps")
        #expect(mbMatch.toUnit?.id == "rate.mbps")
        #expect(abs(try #require(mbMatch.convertedValue) - 800.0) < 1e-12)

        let kbMatch = try #require(UnitQueryParser.shared.parse("100 KB/sec to Kbps"))
        #expect(kbMatch.fromUnit.id == "rate.KBps")
        #expect(kbMatch.toUnit?.id == "rate.kbps")
        #expect(abs(try #require(kbMatch.convertedValue) - 800.0) < 1e-12)

        let gbMatch = try #require(UnitQueryParser.shared.parse("100 GB/sec to Gbps"))
        #expect(gbMatch.fromUnit.id == "rate.GBps")
        #expect(gbMatch.toUnit?.id == "rate.gbps")
        #expect(abs(try #require(gbMatch.convertedValue) - 800.0) < 1e-12)
    }

    @Test("UnitQueryParser: rejects 100 TB/sec to GB/s while supporting 100 Tb/sec to GB/s (12500)")
    func queryParserRejectsTBPerSecAndSupportsTbPerSec() throws {
        #expect(UnitQueryParser.shared.parse("100 TB/sec to GB/s") == nil)

        let tbMatch = try #require(UnitQueryParser.shared.parse("100 Tb/sec to GB/s"))
        let converted = try #require(tbMatch.convertedValue)
        #expect(tbMatch.fromUnit.id == "rate.tbps")
        #expect(tbMatch.toUnit?.id == "rate.GBps")
        #expect(abs(converted - 12_500.0) < 1e-9)
    }

    @Test("UnitQueryParser: preserves all-lowercase compatibility for 100 mb/sec to gb/s")
    func queryParserLowercasePerSecCompatibility() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 mb/sec to gb/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.MBps")
        #expect(match.toUnit?.id == "rate.GBps")
        #expect(abs(converted - 0.1) < 1e-12)
    }

    // MARK: - 4. Clear-to-Zero Guard & Search Filter Hygiene

    @Test("clearSourceToZero from TO mode resets to .source '0' even when formatted source was already '0'")
    func clearSourceToZeroFromTargetModeResetsCleanly() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .temperature
        vm.fromUnitIndex = 0 // Celsius (°C)
        vm.toUnitIndex = 1   // Fahrenheit (°F)
        vm.decimalPrecision = 2
        vm.toValueString = "32"
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "0")
        #expect(vm.toValueString == "32")
        vm.undoStack.removeAll()

        vm.clearSourceToZero()

        #expect(vm.activeInputSide == .source)
        #expect(vm.fromValueString == "0")
        #expect(vm.toValueString == "32")
        #expect(vm.canUndo == true)
        #expect(vm.undoStack.count == 1)

        vm.undo()
        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "32")
        #expect(vm.fromValueString == "0")
    }

    @Test("clearSourceToZero from TO mode with non-zero source resets both sides to '0' in .source mode")
    func clearSourceToZeroFromTargetModeWithNonZeroSource() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "10"
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "3.05")
        vm.undoStack.removeAll()

        vm.clearSourceToZero()

        #expect(vm.activeInputSide == .source)
        #expect(vm.fromValueString == "0")
        #expect(vm.toValueString == "0")
        #expect(vm.canUndo == true)
        #expect(vm.undoStack.count == 1)

        vm.undo()
        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "10")
        #expect(vm.fromValueString == "3.05")
    }

    @Test("searchText updates per-category filter without mutating allConversions")
    func searchTextDoesNotRecomputeOrMutateAllConversions() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        let beforeNames = vm.allConversions.map(\.name)
        let beforeValues = vm.allConversions.map(\.value)

        vm.searchText = "feet"

        #expect(vm.searchText == "feet")
        #expect(vm.allConversions.map(\.name) == beforeNames)
        #expect(vm.allConversions.map(\.value) == beforeValues)
    }
}

// MARK: - Suite 8: Final Polish Pass 5 Regressions

@MainActor
@Suite("Unit Converter v0.3.2 Final Polish Pass 5 Regressions")
struct UnitConverterFinalPolishPass5RegressionTests {

    private func makeMetersToFeetVM(precision: Int = 2) -> UnitConverterViewModel {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4 // Meters (m)
        vm.toUnitIndex = 7   // Feet (ft)
        vm.decimalPrecision = precision
        return vm
    }

    @Test("parseFeetAndInches accepts left curly quotes U+2018 and U+201C")
    func parseFeetAndInchesSupportsLeftCurlyQuotes() throws {
        let value = try #require(UnitExpressionParser.parseFeetAndInches("5\u{2018} 11\u{201C}"))
        let expected = 5.0 + (11.0 / 12.0)
        #expect(abs(value - expected) < 1e-12)

        let decimalValue = try #require(UnitExpressionParser.parseFeetAndInches("6\u{2018} 2.5\u{201C}"))
        let expectedDecimal = 6.0 + (2.5 / 12.0)
        #expect(abs(decimalValue - expectedDecimal) < 1e-12)
    }

    @Test("UnitQueryParser parses left curly quote feet-and-inches query to centimeters")
    func queryParserSupportsLeftCurlyQuotesToCentimeters() throws {
        let match = try #require(UnitQueryParser.shared.parse("5\u{2018} 11\u{201C} to cm"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .length)
        #expect(match.fromUnit.id == "length.ft")
        #expect(match.toUnit?.id == "length.cm")
        #expect(abs(converted - 180.34) < 1e-9)
    }

    @Test("canonicalFeetAndInchesQuoteString formats word-style, grouped, decimal, and curly-quote inputs cleanly")
    func canonicalFeetAndInchesQuoteStringFormatsInputsCleanly() {
        #expect(UnitExpressionParser.canonicalFeetAndInchesQuoteString("5 ft 11 in") == "5' 11\"")
        #expect(UnitExpressionParser.canonicalFeetAndInchesQuoteString("5 feet 11.5 inches") == "5' 11.5\"")
        #expect(UnitExpressionParser.canonicalFeetAndInchesQuoteString("1,000 ft 6 in") == "1000' 6\"")
        #expect(UnitExpressionParser.canonicalFeetAndInchesQuoteString("5 ft 11.0 in") == "5' 11\"")
        #expect(UnitExpressionParser.canonicalFeetAndInchesQuoteString("5\u{2018} 11\u{201C}") == "5' 11\"")
        #expect(UnitExpressionParser.canonicalFeetAndInchesQuoteString("123") == nil)
        #expect(UnitExpressionParser.canonicalFeetAndInchesQuoteString("5' -2\"") == nil)
    }

    @Test("applySmartQuery canonicalizes '5 ft 11 in to cm' to quote notation allowed by HeroCard")
    func applySmartQueryWordStyleFeetInchesCanonicalizesForHeroEditing() {
        let vm = UnitConverterViewModel()
        let applied = vm.applySmartQuery("5 ft 11 in to cm")

        #expect(applied == true)
        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.toUnit.id == "length.cm")
        #expect(vm.fromValueString == "5' 11\"")
        #expect(vm.toValueString == "180.34")
        #expect(UnitConverterHeroCard.isAllowedInput(vm.fromValueString, allowsFeetInches: true) == true)
    }

    @Test("applySmartQuery numeric fallback cleans floating-point noise from input string")
    func applySmartQueryNumericFallbackEliminatesFloatingPointNoise() {
        let vm = UnitConverterViewModel()
        let applied = vm.applySmartQuery("0.30000000000000004 m to cm")

        #expect(applied == true)
        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toUnit.id == "length.cm")
        #expect(vm.fromValueString == "0.3")
        #expect(vm.toValueString == "30")
    }

    @Test("loadFromHistory canonicalizes word-style feet-and-inches record for HeroCard editing")
    func loadFromHistoryCanonicalizesWordStyleFeetInches() {
        let vm = UnitConverterViewModel()
        let record = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "5 feet 11.5 inches",
            fromUnit: "Feet (ft)",
            toValue: "181.61",
            toUnit: "Centimeters (cm)",
            timestamp: Date(),
            fromUnitID: "length.ft",
            toUnitID: "length.cm",
            storageModeRawValue: nil
        )

        vm.loadFromHistory(record)

        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.toUnit.id == "length.cm")
        #expect(vm.fromValueString == "5' 11.5\"")
        #expect(vm.toValueString == "181.61")
        #expect(UnitConverterHeroCard.isAllowedInput(vm.fromValueString, allowsFeetInches: true) == true)
    }

    @Test("selectSearchResult switching from Feet to Meters within Length normalizes '5' 11\"' cleanly")
    func selectSearchResultLeavingFeetWithinLengthNormalizesFeetInches() throws {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 3   // Centimeters (cm)
        vm.fromValueString = "5' 11\""
        vm.undoStack.removeAll()

        let metersResult = try #require(
            UnitQueryParser.shared.searchUnits(
                matching: "meters",
                preferredStorageMode: vm.digitalStorageMode,
                limit: 12
            ).first(where: { $0.category == .length && $0.unit.id == "length.m" })
        )

        vm.selectSearchResult(metersResult)

        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.fromValueString == "5.91666667")
        #expect(!vm.toValueString.isEmpty)
        #expect(!vm.allConversions.isEmpty)

        vm.undo()

        #expect(vm.fromUnit.id == "length.ft")
        #expect(vm.fromValueString == "5' 11\"")
    }

    @Test("applySmartQuery leaving .target mode records Undo even when formatted source already matches")
    func applySmartQueryLeavingTargetModeRecordsUndoSnapshot() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "0.3")
        vm.undoStack.removeAll()

        let applied = vm.applySmartQuery("0.3 m to ft")

        #expect(applied == true)
        #expect(vm.activeInputSide == .source)
        #expect(vm.fromValueString == "0.3")
        #expect(vm.toValueString == "0.98")
        #expect(vm.canUndo == true)
        #expect(vm.undoStack.count == 1)

        vm.undo()

        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3")
    }

    @Test("selectSearchResult leaving .target mode records Undo even when unit is unchanged")
    func selectSearchResultLeavingTargetModeRecordsUndoSnapshot() throws {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "0.3")
        vm.undoStack.removeAll()

        let metersResult = try #require(
            UnitQueryParser.shared.searchUnits(
                matching: "meters",
                preferredStorageMode: vm.digitalStorageMode,
                limit: 12
            ).first(where: { $0.category == .length && $0.unit.id == "length.m" })
        )

        vm.selectSearchResult(metersResult)

        #expect(vm.activeInputSide == .source)
        #expect(vm.canUndo == true)
        #expect(vm.undoStack.count == 1)

        vm.undo()

        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3")
    }

    @Test("loadFromHistory leaving .target mode records Undo even when source string matches")
    func loadFromHistoryLeavingTargetModeRecordsUndoSnapshot() {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.toValueString = "1"
        #expect(vm.activeInputSide == .target)
        #expect(vm.fromValueString == "0.3")
        vm.undoStack.removeAll()

        let matchingRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "0.3",
            fromUnit: "Meters (m)",
            toValue: "0.98",
            toUnit: "Feet (ft)",
            timestamp: Date(),
            fromUnitID: "length.m",
            toUnitID: "length.ft",
            storageModeRawValue: nil
        )

        vm.loadFromHistory(matchingRecord)

        #expect(vm.activeInputSide == .source)
        #expect(vm.canUndo == true)
        #expect(vm.undoStack.count == 1)

        vm.undo()

        #expect(vm.activeInputSide == .target)
        #expect(vm.toValueString == "1")
        #expect(vm.fromValueString == "0.3")
    }

    @Test("loadFromHistory with legacy Length record carrying stale storageModeRawValue preserves binaryIEC")
    func loadFromHistoryLegacyLengthRecordPreservesBinaryIEC() {
        let vm = UnitConverterViewModel()
        vm.digitalStorageMode = .binaryIEC

        let legacyLengthRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "10",
            fromUnit: "Meters (m)",
            toValue: "32.81",
            toUnit: "Feet (ft)",
            timestamp: Date(),
            fromUnitID: "length.m",
            toUnitID: "length.ft",
            storageModeRawValue: DigitalStorageMode.siDecimal.rawValue
        )

        vm.loadFromHistory(legacyLengthRecord)

        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toUnit.id == "length.ft")
        #expect(vm.digitalStorageMode == .binaryIEC)
    }

    @Test("makeRecord trims surrounding whitespace so ' 100 ' and '100' deduplicate cleanly")
    func makeRecordTrimsWhitespaceAndDeduplicatesCleanly() throws {
        let vm = makeMetersToFeetVM(precision: 2)
        vm.fromValueString = " 100 "

        let trimmedRecord = try #require(vm.makeRecord())
        #expect(trimmedRecord.fromValue == "100")
        #expect(trimmedRecord.toValue == "328.08")

        let firstOutcome = vm.saveCurrentToHistoryOutcome()
        let firstWasSaved: Bool
        switch firstOutcome {
        case .saved:
            firstWasSaved = true
        case .duplicate, .invalid:
            firstWasSaved = false
        }
        #expect(firstWasSaved == true)
        #expect(vm.history.count == 1)

        vm.fromValueString = "100"
        #expect(vm.saveCurrentToHistoryOutcome() == .duplicate)
        #expect(vm.history.count == 1)

        vm.toValueString = " 1 "
        let targetRecord = try #require(vm.makeRecord())
        #expect(targetRecord.fromValue == "1")
        #expect(targetRecord.toValue == "0.3")
    }
}

// MARK: - Final 4 Edge-Case Regressions

@MainActor
@Suite("Unit Converter Final 4 Edge-Case Regressions")
struct UnitConverterFinalEdgeCaseRegressionTests {

    @Test("100 B/sec to bps resolves Bytes/s to Bits/s (800)")
    func bytesPerSecToBitsPerSecond() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 B/sec to bps"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.Bps")
        #expect(match.toUnit?.id == "rate.bps")
        #expect(abs(converted - 800.0) < 1e-12)
    }

    @Test("800 b/sec to B/s resolves Bits/s to Bytes/s (100)")
    func bitsPerSecToBytesPerSecond() throws {
        let match = try #require(UnitQueryParser.shared.parse("800 b/sec to B/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.bps")
        #expect(match.toUnit?.id == "rate.Bps")
        #expect(abs(converted - 100.0) < 1e-12)
    }

    @Test("100 B/sec to B/s resolves Bytes/s identity (100)")
    func bytesPerSecToBytesPerSecondIdentity() throws {
        let match = try #require(UnitQueryParser.shared.parse("100 B/sec to B/s"))
        let converted = try #require(match.convertedValue)
        #expect(match.category == .dataTransfer)
        #expect(match.fromUnit.id == "rate.Bps")
        #expect(match.toUnit?.id == "rate.Bps")
        #expect(abs(converted - 100.0) < 1e-12)
    }

    @Test("loadFromHistory with unknown category is a clean no-op without mutating state or undoStack")
    func loadFromHistoryUnknownCategoryIsCleanNoOp() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4 // Meters (m)
        vm.toUnitIndex = 7   // Feet (ft)
        vm.decimalPrecision = 2
        vm.fromValueString = "10"
        let expectedToValue = vm.toValueString
        vm.undoStack.removeAll()

        let unknownRecord = ConversionRecord(
            category: "UnknownLegacyCategory",
            fromValue: "999",
            fromUnit: "BogusFrom",
            toValue: "123",
            toUnit: "BogusTo",
            timestamp: Date(),
            fromUnitID: "bogus.from",
            toUnitID: "bogus.to",
            storageModeRawValue: nil
        )

        vm.loadFromHistory(unknownRecord)

        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnitIndex == 4)
        #expect(vm.toUnitIndex == 7)
        #expect(vm.fromValueString == "10")
        #expect(vm.toValueString == expectedToValue)
        #expect(vm.undoStack.isEmpty)
    }

    @Test("applySavedOrDefaultUnitsForSelectedCategory(recompute: false) skips premature recompute while applySmartQuery and selectSearchResult compute accurately")
    func applySavedOrDefaultUnitsRecomputeFlagAndCallSites() throws {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 4 // Meters (m)
        vm.toUnitIndex = 7   // Feet (ft)
        vm.decimalPrecision = 2
        vm.fromValueString = "10"
        #expect(vm.toValueString == "32.81")

        vm.performBatchUpdate {
            vm.fromUnitIndex = 0
            vm.toUnitIndex = 1
            vm.fromValueString = "99"
            vm.toValueString = "SENTINEL"
        }

        vm.applySavedOrDefaultUnitsForSelectedCategory(resetInputValue: true, recompute: false)

        #expect(vm.fromUnitIndex == 4)
        #expect(vm.toUnitIndex == 7)
        #expect(vm.fromValueString == "1")
        #expect(vm.toValueString == "SENTINEL")

        let applied = vm.applySmartQuery("100 c to f")
        #expect(applied == true)
        #expect(vm.selectedCategory == .temperature)
        #expect(vm.fromUnit.id == "temp.c")
        #expect(vm.toUnit.id == "temp.f")
        #expect(vm.toValueString == "212")
        #expect(vm.allConversions.count == vm.currentUnits.count)
        #expect(vm.allConversions.first(where: { $0.name == "Fahrenheit (°F)" })?.value == "212")

        let metersResult = try #require(
            UnitQueryParser.shared.searchUnits(
                matching: "meters",
                preferredStorageMode: vm.digitalStorageMode,
                limit: 12
            ).first(where: { $0.category == .length && $0.unit.id == "length.m" })
        )
        vm.selectSearchResult(metersResult)

        #expect(vm.selectedCategory == .length)
        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toUnit.id == "length.ft")
        #expect(vm.fromValueString == "1")
        #expect(vm.toValueString == "3.28")
        #expect(vm.allConversions.count == vm.currentUnits.count)
        #expect(vm.allConversions.first(where: { $0.name == "Centimeters (cm)" })?.value == "100")
        #expect(vm.allConversions.first(where: { $0.name == "Feet (ft)" })?.value == "3.28")
    }

    @Test("Canonicalized word-style '5 ft 11 in' deduplicates identically with quote-entered '5\' 11\"'")
    func canonicalizedWordStyleFeetInchesDeduplicatesWithQuoteEntered() throws {
        let canonical = try #require(
            UnitExpressionParser.canonicalFeetAndInchesQuoteString("5 ft 11 in")
        )
        #expect(canonical == "5' 11\"")

        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)

        let wordStyleRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: canonical,
            fromUnit: "Feet (ft)",
            toValue: "180.34",
            toUnit: "Centimeters (cm)",
            timestamp: Date(),
            fromUnitID: "length.ft",
            toUnitID: "length.cm",
            storageModeRawValue: nil
        )
        let quoteStyleRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "5' 11\"",
            fromUnit: "Feet (ft)",
            toValue: "180.34",
            toUnit: "Centimeters (cm)",
            timestamp: Date(),
            fromUnitID: "length.ft",
            toUnitID: "length.cm",
            storageModeRawValue: nil
        )

        let firstInsert = storage.appendHistoryRecord(wordStyleRecord)
        let secondInsert = storage.appendHistoryRecord(quoteStyleRecord)

        #expect(firstInsert.didInsert == true)
        #expect(secondInsert.didInsert == false)
        #expect(storage.loadHistory().count == 1)
    }
}


// MARK: - Suite 8: v0.3.4 Deep Audit Regressions

@MainActor
@Suite("Unit Converter v0.3.4 Deep Audit Regressions")
struct UnitConverterDeepAuditV034RegressionTests {

    @Test("Leaving Length/ft with incomplete '5\\'' via fromUnitIndex normalizes to '5'")
    func leavingFeetInchesWithIncompleteQuoteViaFromUnitIndex() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 4   // Meters (m)
        vm.fromValueString = "5'"

        vm.fromUnitIndex = 4 // Meters (m)

        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.fromValueString == "5")
        let allowed = UnitConverterHeroCard.isAllowedInput(vm.fromValueString, allowsFeetInches: false)
        #expect(allowed == true)
    }

    @Test("Leaving Length/ft with incomplete '5\\'' via swapUnits normalizes to '5'")
    func leavingFeetInchesWithIncompleteQuoteViaSwapUnits() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 4   // Meters (m)
        vm.fromValueString = "5'"

        vm.swapUnits()

        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.toUnit.id == "length.ft")
        #expect(vm.fromValueString == "5")
        let allowed = UnitConverterHeroCard.isAllowedInput(vm.fromValueString, allowsFeetInches: false)
        #expect(allowed == true)
    }

    @Test("Leaving Length/ft with incomplete quote via applyPinnedPair normalizes cleanly")
    func leavingFeetInchesWithIncompleteQuoteViaApplyPinnedPair() {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 4   // Meters (m)
        vm.fromValueString = "5' "

        let pinnedPair = PinnedConversionPair(
            categoryRawValue: ConversionCategory.length.rawValue,
            fromUnitID: "length.m",
            toUnitID: "length.cm",
            fromUnitName: "Meters (m)",
            toUnitName: "Centimeters (cm)",
            fromSymbol: "m",
            toSymbol: "cm"
        )
        vm.applyPinnedPair(pinnedPair)

        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.fromValueString == "5")
        let allowed = UnitConverterHeroCard.isAllowedInput(vm.fromValueString, allowsFeetInches: false)
        #expect(allowed == true)
    }

    @Test("Leaving Length/ft with incomplete quote via selectSearchResult normalizes cleanly")
    func leavingFeetInchesWithIncompleteQuoteViaSelectSearchResult() throws {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .length
        vm.fromUnitIndex = 7 // Feet (ft)
        vm.toUnitIndex = 4   // Meters (m)
        vm.fromValueString = "12\""

        let metersResult = try #require(
            UnitQueryParser.shared.searchUnits(
                matching: "meters",
                preferredStorageMode: vm.digitalStorageMode,
                limit: 12
            ).first(where: { $0.category == .length && $0.unit.id == "length.m" })
        )
        vm.selectSearchResult(metersResult)

        #expect(vm.fromUnit.id == "length.m")
        #expect(vm.fromValueString == "12")
        let allowed = UnitConverterHeroCard.isAllowedInput(vm.fromValueString, allowsFeetInches: false)
        #expect(allowed == true)
    }

    @Test("Toggling digitalStorageMode SI -> IEC -> SI preserves fromValueString and unit IDs")
    func togglingDigitalStorageModePreservesInputAndUnits() throws {
        let vm = UnitConverterViewModel()
        vm.selectedCategory = .digitalStorage
        vm.digitalStorageMode = .siDecimal

        let siUnits = vm.currentUnits
        let gibIndex = try #require(siUnits.firstIndex(where: { $0.id == "storage.gib_iec" }))
        let gbIndex = try #require(siUnits.firstIndex(where: { $0.id == "storage.gb_si" }))

        vm.fromUnitIndex = gibIndex
        vm.toUnitIndex = gbIndex
        vm.fromValueString = "512"

        vm.digitalStorageMode = .binaryIEC
        #expect(vm.fromValueString == "512")
        #expect(vm.fromUnit.id == "storage.gib_iec")
        #expect(vm.toUnit.id == "storage.gb_si")
        #expect(!vm.toValueString.isEmpty)

        vm.digitalStorageMode = .siDecimal
        #expect(vm.fromValueString == "512")
        #expect(vm.fromUnit.id == "storage.gib_iec")
        #expect(vm.toUnit.id == "storage.gb_si")
        #expect(!vm.toValueString.isEmpty)
    }

    @Test("reloadPreferencesFromStorage syncs external digitalStorageMode without polluting undoStack")
    func reloadPreferencesSyncsDigitalStorageModeWithoutUndoPollution() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm = UnitConverterViewModel(storage: storage, persistsChanges: true)
        vm.selectedCategory = .digitalStorage
        vm.digitalStorageMode = .siDecimal

        let gibIndex = try #require(vm.currentUnits.firstIndex(where: { $0.id == "storage.gib_iec" }))
        let gbIndex = try #require(vm.currentUnits.firstIndex(where: { $0.id == "storage.gb_si" }))
        vm.fromUnitIndex = gibIndex
        vm.toUnitIndex = gbIndex
        vm.fromValueString = "256"
        vm.undoStack.removeAll()

        var externalPrefs = storage.loadPreferences()
        externalPrefs.digitalStorageModeRawValue = DigitalStorageMode.binaryIEC.rawValue
        storage.savePreferences(externalPrefs)

        vm.reloadPreferencesFromStorage()

        #expect(vm.digitalStorageMode == .binaryIEC)
        #expect(vm.fromUnit.id == "storage.gib_iec")
        #expect(vm.toUnit.id == "storage.gb_si")
        #expect(vm.fromValueString == "256")
        #expect(vm.undoStack.isEmpty)
    }

    @Test("Volume aliases cc, cm3, and cm³ resolve to Milliliters (mL)")
    func volumeCubicCentimeterAliasesParseCleanly() throws {
        let ccMatch = try #require(UnitQueryParser.shared.parse("500 cc to L"))
        let ccConverted = try #require(ccMatch.convertedValue)
        #expect(ccMatch.category == .volume)
        #expect(ccMatch.fromUnit.id == "volume.ml")
        #expect(ccMatch.toUnit?.id == "volume.l")
        #expect(abs(ccConverted - 0.5) < 1e-12)

        let cm3Match = try #require(UnitQueryParser.shared.parse("250 cm3 to mL"))
        let cm3Converted = try #require(cm3Match.convertedValue)
        #expect(cm3Match.fromUnit.id == "volume.ml")
        #expect(cm3Match.toUnit?.id == "volume.ml")
        #expect(abs(cm3Converted - 250.0) < 1e-12)

        let cmSuperMatch = try #require(UnitQueryParser.shared.parse("250 cm³ to mL"))
        let cmSuperConverted = try #require(cmSuperMatch.convertedValue)
        #expect(cmSuperMatch.fromUnit.id == "volume.ml")
        #expect(cmSuperMatch.toUnit?.id == "volume.ml")
        #expect(abs(cmSuperConverted - 250.0) < 1e-12)
    }

    @Test("Spaced caret exponents ('100 m ^ 2 to ft ^ 2' and '250 cm ^ 3 to mL') parse cleanly")
    func spacedCaretExponentsParseCleanly() throws {
        let areaMatch = try #require(UnitQueryParser.shared.parse("100 m ^ 2 to ft ^ 2"))
        #expect(areaMatch.category == .area)
        #expect(areaMatch.fromUnit.id == "area.m2")
        #expect(areaMatch.toUnit?.id == "area.ft2")
        #expect(areaMatch.convertedValue != nil)

        let volMatch = try #require(UnitQueryParser.shared.parse("250 cm ^ 3 to mL"))
        let volConverted = try #require(volMatch.convertedValue)
        #expect(volMatch.category == .volume)
        #expect(volMatch.fromUnit.id == "volume.ml")
        #expect(volMatch.toUnit?.id == "volume.ml")
        #expect(abs(volConverted - 250.0) < 1e-12)
    }

    @Test("Below-absolute-zero detection matches Smart Bar warning parity for '-300 c to k'")
    func belowAbsoluteZeroDetectionForSmartBarParity() throws {
        let celsius = try #require(
            ConversionCategory.temperature.units(mode: .siDecimal).first(where: { $0.id == "temp.c" })
        )
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -300, unit: celsius) == true)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -273.15, unit: celsius) == false)

        let match = try #require(UnitQueryParser.shared.parse("-300 c to k"))
        #expect(match.category == .temperature)
        #expect(match.fromUnit.id == "temp.c")
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: match.value, unit: match.fromUnit) == true)
    }
}

// MARK: - Unit Converter v0.3.6 Final Seal Regressions

@MainActor
@Suite("Unit Converter v0.3.6 Final Seal Regressions")
struct UnitConverterFinalSealV036Tests {

    @Test("459.67 °R to °F eliminates floating-point cancellation noise to exact 0.0 and '0'")
    func rankine45967ToFahrenheitIsExactZero() throws {
        let units = ConversionCategory.temperature.units(mode: .siDecimal)
        let rankine = try #require(units.first(where: { $0.id == "temp.r" }))
        let fahrenheit = try #require(units.first(where: { $0.id == "temp.f" }))

        let result = UnitConversionService.shared.convert(value: 459.67, from: rankine, to: fahrenheit)
        #expect(result == 0.0)
        #expect(UnitConversionService.shared.formatValue(result, decimalPrecision: 2) == "0")
    }

    @Test("491.67 °R to °C and -459.67 °F to K remain exact 0.0")
    func temperatureZeroCancellationGuardsHoldAcrossScales() throws {
        let units = ConversionCategory.temperature.units(mode: .siDecimal)
        let rankine = try #require(units.first(where: { $0.id == "temp.r" }))
        let celsius = try #require(units.first(where: { $0.id == "temp.c" }))
        let fahrenheit = try #require(units.first(where: { $0.id == "temp.f" }))
        let kelvin = try #require(units.first(where: { $0.id == "temp.k" }))

        let rToC = UnitConversionService.shared.convert(value: 491.67, from: rankine, to: celsius)
        #expect(rToC == 0.0)
        #expect(UnitConversionService.shared.formatValue(rToC, decimalPrecision: 2) == "0")

        let fToK = UnitConversionService.shared.convert(value: -459.67, from: fahrenheit, to: kelvin)
        #expect(fToK == 0.0)
    }

    @Test("HeroCard isAllowedInput accepts valid word-style feet and inches pastes when enabled")
    func heroCardAllowsWordStyleFeetAndInchesPaste() {
        #expect(UnitConverterHeroCard.isAllowedInput("5 ft 11 in", allowsFeetInches: true) == true)
        #expect(UnitConverterHeroCard.isAllowedInput("6 feet 2 inches", allowsFeetInches: true) == true)
        #expect(UnitConverterHeroCard.isAllowedInput("1 foot 0.5 inch", allowsFeetInches: true) == true)
        #expect(UnitConverterHeroCard.isAllowedInput("5 ft 11", allowsFeetInches: true) == true)
    }

    @Test("HeroCard isAllowedInput rejects word-style feet and inches when disabled or malformed")
    func heroCardRejectsWordStyleFeetWhenDisabledOrInvalid() {
        #expect(UnitConverterHeroCard.isAllowedInput("5 ft 11 in", allowsFeetInches: false) == false)
        #expect(UnitConverterHeroCard.isAllowedInput("6 feet 2 inches", allowsFeetInches: false) == false)
        #expect(UnitConverterHeroCard.isAllowedInput("abc", allowsFeetInches: true) == false)
        #expect(UnitConverterHeroCard.isAllowedInput("5 ft", allowsFeetInches: true) == false)
        #expect(UnitConverterHeroCard.isAllowedInput("5 ft -2 in", allowsFeetInches: true) == false)
    }

    @Test("In-memory history deduplication distinguishes SI vs IEC storage mode for 8 Bits -> 1 Byte")
    func inMemoryHistoryDeduplicationDistinguishesStorageMode() throws {
        let vm = UnitConverterViewModel(persistsChanges: false)
        vm.selectedCategory = .digitalStorage
        vm.digitalStorageMode = .siDecimal

        let bitIndex = try #require(vm.currentUnits.firstIndex(where: { $0.id == "storage.b" }))
        let byteIndex = try #require(vm.currentUnits.firstIndex(where: { $0.id == "storage.B" }))
        vm.fromUnitIndex = bitIndex
        vm.toUnitIndex = byteIndex
        vm.fromValueString = "8"

        let firstSaved = vm.saveCurrentToHistory()
        #expect(firstSaved != nil)
        #expect(firstSaved?.storageModeRawValue == DigitalStorageMode.siDecimal.rawValue)
        #expect(vm.history.count == 1)

        // Switching to IEC mode with the same 8 Bits -> 1 Byte must NOT be falsely deduplicated
        vm.digitalStorageMode = .binaryIEC
        let secondSaved = vm.saveCurrentToHistory()
        #expect(secondSaved != nil)
        #expect(secondSaved?.storageModeRawValue == DigitalStorageMode.binaryIEC.rawValue)
        #expect(vm.history.count == 2)

        // Saving the exact same IEC conversion consecutively IS a duplicate
        let duplicateIEC = vm.saveCurrentToHistory()
        #expect(duplicateIEC == nil)
        #expect(vm.history.count == 2)
    }

    @Test("Disk HistoryStorageService deduplication distinguishes SI vs IEC storage mode for 8 Bits -> 1 Byte")
    func diskHistoryDeduplicationDistinguishesStorageMode() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = HistoryStorageService(baseDirectoryURL: tempDir, legacyDefaults: nil)
        let vm = UnitConverterViewModel(storage: storage, persistsChanges: true)
        vm.selectedCategory = .digitalStorage
        vm.digitalStorageMode = .siDecimal

        let bitIndex = try #require(vm.currentUnits.firstIndex(where: { $0.id == "storage.b" }))
        let byteIndex = try #require(vm.currentUnits.firstIndex(where: { $0.id == "storage.B" }))
        vm.fromUnitIndex = bitIndex
        vm.toUnitIndex = byteIndex
        vm.fromValueString = "8"

        let savedSI = vm.saveCurrentToHistory()
        #expect(savedSI != nil)
        #expect(vm.history.count == 1)

        vm.digitalStorageMode = .binaryIEC
        let savedIEC = vm.saveCurrentToHistory()
        #expect(savedIEC != nil)
        #expect(vm.history.count == 2)

        let reloaded = storage.loadHistory()
        #expect(reloaded.count == 2)
        #expect(reloaded[0].storageModeRawValue == DigitalStorageMode.binaryIEC.rawValue)
        #expect(reloaded[1].storageModeRawValue == DigitalStorageMode.siDecimal.rawValue)
    }

    @Test("HistoryStorageService appendHistoryRecord returns didInsert false when disk write fails")
    func diskHistoryAppendWriteFailureReturnsFalse() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blockingFileURL = tempDir.appendingPathComponent("not-a-directory", isDirectory: false)
        try Data("block".utf8).write(to: blockingFileURL)

        let storage = HistoryStorageService(baseDirectoryURL: blockingFileURL, legacyDefaults: nil)
        let record = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "1",
            fromUnit: "Meters (m)",
            toValue: "100",
            toUnit: "Centimeters (cm)",
            timestamp: Date(),
            fromUnitID: "length.m",
            toUnitID: "length.cm"
        )

        let result = storage.appendHistoryRecord(record)
        #expect(result.didInsert == false)
        #expect(result.history.isEmpty)
    }

    @Test("ConvertedValue preserves unitID as id while maintaining legacy init compatibility")
    func convertedValuePreservesUnitIDAndLegacyInitializer() {
        let withID = ConvertedValue(unitID: "length.m", name: "Meters (m)", value: "1")
        #expect(withID.unitID == "length.m")
        #expect(withID.id == "length.m")
        #expect(withID.name == "Meters (m)")
        #expect(withID.value == "1")

        let legacy = ConvertedValue(name: "Meters (m)", value: "1")
        #expect(legacy.unitID == nil)
        #expect(legacy.id == "Meters (m)")
        #expect(legacy.name == "Meters (m)")
        #expect(legacy.value == "1")
    }

    @Test("UnitConverterViewModel allConversions populates non-nil unitID for every unit in category")
    func viewModelAllConversionsPopulatesUnitIDForEveryUnit() {
        let vm = UnitConverterViewModel(persistsChanges: false)
        vm.selectedCategory = .length
        vm.fromValueString = "10"

        #expect(vm.allConversions.count == vm.currentUnits.count)
        let allHaveUnitID = vm.allConversions.allSatisfy { $0.unitID != nil }
        #expect(allHaveUnitID)
        let populatedIDs = vm.allConversions.compactMap(\.unitID)
        let expectedIDs = vm.currentUnits.map(\.id)
        #expect(populatedIDs == expectedIDs)
    }
}
