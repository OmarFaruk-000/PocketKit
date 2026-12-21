//
//  UnitConverterShortcutsAndMenuBarTests.swift
//  PocketKitTests
//

import Foundation
import Testing
@testable import PocketKitCore

@Suite("Unit Converter Shortcuts & Menu Bar Quick Convert")
struct UnitConverterShortcutsAndMenuBarTests {

    // MARK: - Helpers

    private func makeIsolatedStorage() throws -> (storage: HistoryStorageService, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitUnitShortcutsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let storage = HistoryStorageService(baseDirectoryURL: directory, legacyDefaults: nil)
        return (storage, directory)
    }

    private func unit(
        in category: ConversionCategory,
        mode: DigitalStorageMode = .siDecimal,
        symbol: String
    ) -> NamedDimension? {
        category.units(mode: mode).first { $0.symbol == symbol }
    }

    // MARK: - UnitConverterCommandTarget (@MainActor)

    @Test("UnitConverterCommandTarget uses reference identity for equality")
    @MainActor
    func commandTargetReferenceEquality() {
        let first = UnitConverterCommandTarget()
        let second = UnitConverterCommandTarget()

        #expect(first == first)
        #expect(first != second)

        first.canSave = true
        first.canSwap = true
        #expect(first == first)
        #expect(first != second)
    }

    @Test("UnitConverterCommandTarget defaults all state flags to disabled")
    @MainActor
    func commandTargetDefaultsAreDisabled() {
        let target = UnitConverterCommandTarget()

        #expect(target.canSave == false)
        #expect(target.canCopyResult == false)
        #expect(target.canSwap == false)
        #expect(target.canUndo == false)
        #expect(target.canRedo == false)
    }

    @Test("UnitConverterCommandTarget updates capability flags accurately")
    @MainActor
    func commandTargetUpdatesCapabilityFlags() {
        let target = UnitConverterCommandTarget()

        target.canSave = true
        target.canCopyResult = true
        target.canSwap = true
        target.canUndo = true
        target.canRedo = true

        #expect(target.canSave)
        #expect(target.canCopyResult)
        #expect(target.canSwap)
        #expect(target.canUndo)
        #expect(target.canRedo)

        target.canUndo = false
        target.canSave = false
        #expect(target.canUndo == false)
        #expect(target.canSave == false)
    }

    @Test("UnitConverterCommandTarget fires all primary conversion action closures")
    @MainActor
    func commandTargetFiresPrimaryConversionClosures() {
        let target = UnitConverterCommandTarget()
        var focusCount = 0
        var swapCount = 0
        var saveCount = 0
        var copyResultCount = 0
        var copyEquationCount = 0
        var togglePinCount = 0

        target.focusSmartBar = { focusCount += 1 }
        target.swapUnits = { swapCount += 1 }
        target.saveToHistory = { saveCount += 1 }
        target.copyResult = { copyResultCount += 1 }
        target.copyEquation = { copyEquationCount += 1 }
        target.togglePin = { togglePinCount += 1 }

        target.focusSmartBar()
        target.swapUnits()
        target.saveToHistory()
        target.copyResult()
        target.copyEquation()
        target.togglePin()

        #expect(focusCount == 1)
        #expect(swapCount == 1)
        #expect(saveCount == 1)
        #expect(copyResultCount == 1)
        #expect(copyEquationCount == 1)
        #expect(togglePinCount == 1)
    }

    @Test("UnitConverterCommandTarget fires popover and undo/redo action closures")
    @MainActor
    func commandTargetFiresPopoverAndUndoRedoClosures() {
        let target = UnitConverterCommandTarget()
        var historyCount = 0
        var favoritesCount = 0
        var guideCount = 0
        var undoCount = 0
        var redoCount = 0

        target.toggleHistory = { historyCount += 1 }
        target.toggleFavorites = { favoritesCount += 1 }
        target.toggleGuide = { guideCount += 1 }
        target.undo = { undoCount += 1 }
        target.redo = { redoCount += 1 }

        target.toggleHistory()
        target.toggleFavorites()
        target.toggleGuide()
        target.undo()
        target.redo()

        #expect(historyCount == 1)
        #expect(favoritesCount == 1)
        #expect(guideCount == 1)
        #expect(undoCount == 1)
        #expect(redoCount == 1)
    }

    @Test("UnitConverterCommandTarget default closures and clearHandlers are safe no-ops")
    @MainActor
    func commandTargetClearHandlersResetsClosures() {
        let target = UnitConverterCommandTarget()
        var invoked = false

        target.focusSmartBar = { invoked = true }
        target.swapUnits = { invoked = true }
        target.saveToHistory = { invoked = true }
        target.copyResult = { invoked = true }
        target.copyEquation = { invoked = true }
        target.togglePin = { invoked = true }
        target.toggleHistory = { invoked = true }
        target.toggleFavorites = { invoked = true }
        target.toggleGuide = { invoked = true }
        target.undo = { invoked = true }
        target.redo = { invoked = true }

        target.clearHandlers()

        target.focusSmartBar()
        target.swapUnits()
        target.saveToHistory()
        target.copyResult()
        target.copyEquation()
        target.togglePin()
        target.toggleHistory()
        target.toggleFavorites()
        target.toggleGuide()
        target.undo()
        target.redo()

        #expect(invoked == false)
    }

    // MARK: - Natural Queries (Menu Bar Quick Convert)

    @Test("Natural query parses 180 cm to ft")
    func naturalQueryCentimetersToFeet() {
        let match = UnitQueryParser.parse("180 cm to ft")
        #expect(match != nil)
        #expect(match?.category == .length)
        #expect(match?.fromUnit.symbol == "cm")
        #expect(match?.toUnit?.symbol == "ft")

        let converted = match?.convertedValue ?? 0
        #expect(abs(converted - (180.0 / 30.48)) < 1e-6)
    }

    @Test("Natural query parses 250 mbps -> mb/s")
    func naturalQueryMbpsToMBPerSecond() {
        let match = UnitQueryParser.parse("250 mbps -> mb/s")
        #expect(match != nil)
        #expect(match?.category == .dataTransfer)
        #expect(match?.toUnit != nil)

        let converted = match?.convertedValue ?? 0
        #expect(abs(converted - 31.25) < 1e-6)
    }

    @Test("Natural query parses 5' 11\" to cm")
    func naturalQueryFeetAndInchesToCentimeters() {
        let match = UnitQueryParser.parse("5' 11\" to cm")
        #expect(match != nil)
        #expect(match?.category == .length)
        #expect(match?.toUnit?.symbol == "cm")

        let expectedFeet = 5.0 + (11.0 / 12.0)
        #expect(abs((match?.value ?? 0) - expectedFeet) < 1e-9)
        #expect(abs((match?.convertedValue ?? 0) - 180.34) < 0.01)
    }

    @Test("Natural query parses 1 gib to gb")
    func naturalQueryGibibyteToGigabyte() {
        let match = UnitQueryParser.parse("1 gib to gb")
        #expect(match != nil)
        #expect(match?.category == .digitalStorage)
        #expect(match?.fromUnit.symbol == "GiB")
        #expect(match?.toUnit?.symbol == "GB")

        let converted = match?.convertedValue ?? 0
        #expect(abs(converted - 1.073741824) < 1e-6)
    }

    @Test("Natural query rejects empty and non-unit text")
    func naturalQueryRejectsInvalidQueries() {
        #expect(UnitQueryParser.parse("") == nil)
        #expect(UnitQueryParser.parse("   ") == nil)
        #expect(UnitQueryParser.parse("not a conversion query") == nil)
    }

    // MARK: - Inline Math Expressions & Smart-Quoted Feet/Inches

    @Test("Inline math evaluates (100 + 25) * 2")
    func inlineMathParenthesesAndMultiplication() throws {
        #expect(UnitExpressionParser.isExpression("(100 + 25) * 2"))
        let result = try UnitExpressionParser.evaluate("(100 + 25) * 2")
        #expect(result == 250.0)
    }

    @Test("Inline math evaluates 1920 / 2")
    func inlineMathDivision() throws {
        #expect(UnitExpressionParser.isExpression("1920 / 2"))
        let result = try UnitExpressionParser.evaluate("1920 / 2")
        #expect(result == 960.0)
    }

    @Test("Smart-quoted macOS feet and inches 5’11” parses accurately")
    func smartQuotedFeetAndInches() {
        let smartQuoted = "5\u{2019}11\u{201D}"
        let parsedFeet = UnitExpressionParser.parseFeetAndInches(smartQuoted)
        let expectedFeet = 5.0 + (11.0 / 12.0)

        #expect(parsedFeet != nil)
        #expect(abs((parsedFeet ?? 0) - expectedFeet) < 1e-9)

        let queryMatch = UnitQueryParser.parse("\(smartQuoted) to cm")
        #expect(queryMatch?.category == .length)
        #expect(abs((queryMatch?.convertedValue ?? 0) - 180.34) < 0.01)
    }

    @Test("Plain numeric input is parsed without expression flag")
    func plainNumberExpressionDetection() {
        #expect(UnitExpressionParser.isExpression("42.5") == false)
        #expect(UnitExpressionParser.parseValue("42.5") == 42.5)
    }

    // MARK: - Digital Storage SI vs IEC & Temperature Absolute Zero

    @Test("Digital storage SI decimal vs IEC binary conversion factors")
    func digitalStorageSIVsIEC() throws {
        let siGB = try #require(unit(in: .digitalStorage, mode: .siDecimal, symbol: "GB"))
        let siMB = try #require(unit(in: .digitalStorage, mode: .siDecimal, symbol: "MB"))
        let iecGiB = try #require(unit(in: .digitalStorage, mode: .binaryIEC, symbol: "GiB"))
        let iecMiB = try #require(unit(in: .digitalStorage, mode: .binaryIEC, symbol: "MiB"))

        let siResult = UnitConversionService.shared.convert(value: 1.0, from: siGB, to: siMB)
        let iecResult = UnitConversionService.shared.convert(value: 1.0, from: iecGiB, to: iecMiB)
        let crossResult = UnitConversionService.shared.convert(value: 1.0, from: iecGiB, to: siGB)

        #expect(siResult == 1000.0)
        #expect(iecResult == 1024.0)
        #expect(abs(crossResult - 1.073741824) < 1e-9)
    }

    @Test("Typed isBelowAbsoluteZero validates Celsius and Fahrenheit bounds")
    func belowAbsoluteZeroCelsiusAndFahrenheit() throws {
        let celsius = try #require(unit(in: .temperature, symbol: "°C"))
        let fahrenheit = try #require(unit(in: .temperature, symbol: "°F"))

        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -273.15, unit: celsius) == false)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -273.16, unit: celsius) == true)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: 0.0, unit: celsius) == false)

        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -459.67, unit: fahrenheit) == false)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -459.68, unit: fahrenheit) == true)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: 32.0, unit: fahrenheit) == false)
    }

    @Test("Typed isBelowAbsoluteZero validates Kelvin and Rankine bounds")
    func belowAbsoluteZeroKelvinAndRankine() throws {
        let kelvin = try #require(unit(in: .temperature, symbol: "K"))
        let rankine = try #require(unit(in: .temperature, symbol: "°R"))

        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: 0.0, unit: kelvin) == false)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -0.01, unit: kelvin) == true)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: 273.15, unit: kelvin) == false)

        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: 0.0, unit: rankine) == false)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -0.01, unit: rankine) == true)
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: 491.67, unit: rankine) == false)
    }

    @Test("Typed isBelowAbsoluteZero returns false for linear non-temperature units")
    func belowAbsoluteZeroFalseForLinearUnits() throws {
        let meter = try #require(unit(in: .length, symbol: "m"))
        #expect(UnitConversionService.shared.isBelowAbsoluteZero(value: -10_000.0, unit: meter) == false)
    }

    // MARK: - Compound Readout Outputs

    @Test("Compound readout formats 180 cm as feet and inches")
    func compoundReadout180Centimeters() throws {
        let cm = try #require(unit(in: .length, symbol: "cm"))
        let readout = try #require(
            UnitFormulaAndCompoundService.shared.compoundReadout(
                value: 180.0,
                unit: cm,
                category: .length
            )
        )

        #expect(readout.label == "Feet & Inches")
        #expect(readout.formatted == "5 ft 10.87 in")
    }

    @Test("Compound readout formats 2.5 kg as pounds and ounces")
    func compoundReadout2Point5Kilograms() throws {
        let kg = try #require(unit(in: .weight, symbol: "kg"))
        let readout = try #require(
            UnitFormulaAndCompoundService.shared.compoundReadout(
                value: 2.5,
                unit: kg,
                category: .weight
            )
        )

        #expect(readout.label == "Pounds & Ounces")
        #expect(readout.formatted == "5 lb 8.18 oz")
    }

    @Test("Compound readout formats 90061 s as days, hours, minutes, seconds")
    func compoundReadout90061Seconds() throws {
        let seconds = try #require(unit(in: .time, symbol: "s"))
        let readout = try #require(
            UnitFormulaAndCompoundService.shared.compoundReadout(
                value: 90_061.0,
                unit: seconds,
                category: .time
            )
        )

        #expect(readout.label == "Duration")
        #expect(readout.formatted.contains("1d"))
        #expect(readout.formatted.contains("1h"))
        #expect(readout.formatted.contains("1m"))
        #expect(readout.formatted.contains("1s"))
    }

    // MARK: - Isolated Storage: Pinned Pairs, Full Unit IDs & Deduplication

    @Test("Pinned pair persists, loads, and applies cleanly in isolated storage")
    @MainActor
    func isolatedStoragePinnedPairLookupAndApply() throws {
        let (storage, directory) = try makeIsolatedStorage()
        defer { try? FileManager.default.removeItem(at: directory) }

        let writer = UnitConverterViewModel(storage: storage, persistsChanges: true)
        writer.selectedCategory = .length
        let cmIndex = try #require(writer.currentUnits.firstIndex { $0.symbol == "cm" })
        let ftIndex = try #require(writer.currentUnits.firstIndex { $0.symbol == "ft" })
        writer.fromUnitIndex = cmIndex
        writer.toUnitIndex = ftIndex

        let pinned = try #require(writer.pinCurrentPair())
        #expect(writer.isCurrentPairPinned)
        #expect(pinned.fromUnitID == writer.fromUnit.id)
        #expect(pinned.toUnitID == writer.toUnit.id)
        #expect(pinned.fromSymbol == "cm")
        #expect(pinned.toSymbol == "ft")

        let persistedFavorites = storage.loadFavorites()
        #expect(persistedFavorites.count == 1)
        #expect(persistedFavorites.first?.pairSignature == pinned.pairSignature)

        let reader = UnitConverterViewModel(storage: storage, persistsChanges: true)
        reader.selectedCategory = .weight
        let loadedPair = try #require(reader.pinnedPairs.first)
        reader.applyPinnedPair(loadedPair)

        #expect(reader.selectedCategory == .length)
        #expect(reader.fromUnit.id == pinned.fromUnitID)
        #expect(reader.toUnit.id == pinned.toUnitID)
    }

    @Test("Saving ConversionRecord stores full unit IDs and deduplicates consecutive identical saves")
    @MainActor
    func isolatedStorageHistorySaveWithFullUnitIDsAndDeduplication() throws {
        let (storage, directory) = try makeIsolatedStorage()
        defer { try? FileManager.default.removeItem(at: directory) }

        let viewModel = UnitConverterViewModel(storage: storage, persistsChanges: true)
        viewModel.selectedCategory = .digitalStorage
        viewModel.digitalStorageMode = .binaryIEC
        let gibIndex = try #require(viewModel.currentUnits.firstIndex { $0.symbol == "GiB" })
        let mibIndex = try #require(viewModel.currentUnits.firstIndex { $0.symbol == "MiB" })
        viewModel.fromUnitIndex = gibIndex
        viewModel.toUnitIndex = mibIndex
        viewModel.fromValueString = "2"

        let savedFirst = try #require(viewModel.saveCurrentToHistory())
        #expect(savedFirst.fromUnitID == viewModel.fromUnit.id)
        #expect(savedFirst.toUnitID == viewModel.toUnit.id)
        #expect(savedFirst.storageModeRawValue == DigitalStorageMode.binaryIEC.rawValue)
        #expect(viewModel.history.count == 1)
        #expect(storage.loadHistory().count == 1)

        // Immediate duplicate save should be deduplicated.
        let duplicate = viewModel.saveCurrentToHistory()
        #expect(duplicate == nil)
        #expect(viewModel.history.count == 1)
        #expect(storage.loadHistory().count == 1)

        // Distinct conversion should persist and prepend to history.
        viewModel.fromValueString = "4"
        let savedSecond = try #require(viewModel.saveCurrentToHistory())
        #expect(savedSecond.fromValue == "4")
        #expect(savedSecond.fromUnitID == viewModel.fromUnit.id)
        #expect(savedSecond.toUnitID == viewModel.toUnit.id)
        #expect(viewModel.history.count == 2)
        #expect(storage.loadHistory().count == 2)
    }

    @Test("UnitConverterViewModel undo and redo stack transitions stay consistent")
    @MainActor
    func viewModelUndoRedoStackConsistency() {
        let viewModel = UnitConverterViewModel(persistsChanges: false)
        let originalFromIndex = viewModel.fromUnitIndex
        let originalToIndex = viewModel.toUnitIndex

        #expect(viewModel.canUndo == false)
        #expect(viewModel.canRedo == false)

        viewModel.swapUnits()
        #expect(viewModel.fromUnitIndex == originalToIndex)
        #expect(viewModel.toUnitIndex == originalFromIndex)
        #expect(viewModel.canUndo == true)
        #expect(viewModel.canRedo == false)

        viewModel.undo()
        #expect(viewModel.fromUnitIndex == originalFromIndex)
        #expect(viewModel.toUnitIndex == originalToIndex)
        #expect(viewModel.canRedo == true)

        viewModel.redo()
        #expect(viewModel.fromUnitIndex == originalToIndex)
        #expect(viewModel.toUnitIndex == originalFromIndex)
        #expect(viewModel.canRedo == false)
    }
}
