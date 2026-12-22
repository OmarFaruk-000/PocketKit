//
//  UnitStorageAndFavoritesTests.swift
//  PocketKitTests
//

import Foundation
import XCTest
@testable import PocketKitCore

private struct IsolatedStoreEnvironment: Sendable {
    let store: HistoryStorageService
    let directoryURL: URL
    let suiteName: String
    let legacyHistoryKey: String

    nonisolated static func create(
        nestedSubpath: String? = nil,
        legacyHistoryKey: String = "conversion_history_data"
    ) -> IsolatedStoreEnvironment {
        let token = UUID().uuidString
        var directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitUnitTests-\(token)", isDirectory: true)
        if let nestedSubpath {
            directoryURL = directoryURL.appendingPathComponent(nestedSubpath, isDirectory: true)
        }

        let suiteName = "PocketKitUnitTests.\(token)"
        let defaults = UserDefaults(suiteName: suiteName)
        defaults?.removePersistentDomain(forName: suiteName)

        let store = HistoryStorageService(
            baseDirectoryURL: directoryURL,
            legacyDefaults: defaults,
            legacyHistoryKey: legacyHistoryKey
        )

        return IsolatedStoreEnvironment(
            store: store,
            directoryURL: directoryURL,
            suiteName: suiteName,
            legacyHistoryKey: legacyHistoryKey
        )
    }

    nonisolated func makeLegacyDefaults() -> UserDefaults? {
        UserDefaults(suiteName: suiteName)
    }

    nonisolated func cleanup() {
        let rootURL: URL
        if directoryURL.lastPathComponent.hasPrefix("PocketKitUnitTests-") {
            rootURL = directoryURL
        } else {
            var current = directoryURL
            while current.path != "/" && !current.lastPathComponent.hasPrefix("PocketKitUnitTests-") {
                current = current.deletingLastPathComponent()
            }
            rootURL = current.lastPathComponent.hasPrefix("PocketKitUnitTests-") ? current : directoryURL
        }

        if FileManager.default.fileExists(atPath: rootURL.path) {
            try? FileManager.default.removeItem(at: rootURL)
        }

        if let defaults = UserDefaults(suiteName: suiteName) {
            defaults.removePersistentDomain(forName: suiteName)
        }
    }
}

final class UnitStorageAndFavoritesTests: XCTestCase {

    // MARK: - Atomic Disk Store (HistoryStorageService)

    func testStorageSaveAndReloadHistory() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let timestamp = Date(timeIntervalSince1970: 1_735_000_000)
        let records = [
            ConversionRecord(
                id: UUID(),
                category: ConversionCategory.length.rawValue,
                fromValue: "5",
                fromUnit: "Kilometers (km)",
                toValue: "5,000",
                toUnit: "Meters (m)",
                timestamp: timestamp,
                fromUnitID: "length.km",
                toUnitID: "length.m",
                storageModeRawValue: nil
            ),
            ConversionRecord(
                id: UUID(),
                category: ConversionCategory.digitalStorage.rawValue,
                fromValue: "2",
                fromUnit: "Gibibytes (GiB)",
                toValue: "2,048",
                toUnit: "Mebibytes (MiB)",
                timestamp: timestamp.addingTimeInterval(-60),
                fromUnitID: "storage.gib_iec",
                toUnitID: "storage.mib_iec",
                storageModeRawValue: DigitalStorageMode.binaryIEC.rawValue
            )
        ]

        env.store.saveHistory(records)

        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.historyFileURL.path))
        let loaded = env.store.loadHistory()
        XCTAssertEqual(loaded, records)
    }

    func testStorageEnforcesMaxHistoryEntriesCap() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let baseTime = Date(timeIntervalSince1970: 1_735_000_000)
        let oversized: [ConversionRecord] = (0..<250).map { index in
            ConversionRecord(
                category: ConversionCategory.length.rawValue,
                fromValue: "\(index)",
                fromUnit: "Meters (m)",
                toValue: "\(index * 100)",
                toUnit: "Centimeters (cm)",
                timestamp: baseTime.addingTimeInterval(Double(-index)),
                fromUnitID: "length.m",
                toUnitID: "length.cm"
            )
        }

        env.store.saveHistory(oversized)
        let loaded = env.store.loadHistory()

        XCTAssertEqual(loaded.count, HistoryStorageService.maxHistoryEntries)
        XCTAssertEqual(loaded.first?.fromValue, "0")
        XCTAssertEqual(loaded.last?.fromValue, "199")
    }

    func testStorageSaveAndReloadFavorites() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let createdAt = Date(timeIntervalSince1970: 1_735_100_000)
        let favorites = [
            PinnedConversionPair(
                categoryRawValue: ConversionCategory.length.rawValue,
                fromUnitID: "length.m",
                toUnitID: "length.ft",
                fromUnitName: "Meters (m)",
                toUnitName: "Feet (ft)",
                fromSymbol: "m",
                toSymbol: "ft",
                storageModeRawValue: DigitalStorageMode.siDecimal.rawValue,
                createdAt: createdAt
            ),
            PinnedConversionPair(
                categoryRawValue: ConversionCategory.digitalStorage.rawValue,
                fromUnitID: "storage.gib_iec",
                toUnitID: "storage.mib_iec",
                fromUnitName: "Gibibytes (GiB)",
                toUnitName: "Mebibytes (MiB)",
                fromSymbol: "GiB",
                toSymbol: "MiB",
                storageModeRawValue: DigitalStorageMode.binaryIEC.rawValue,
                createdAt: createdAt.addingTimeInterval(10)
            )
        ]

        env.store.saveFavorites(favorites)

        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.favoritesFileURL.path))
        XCTAssertEqual(env.store.loadFavorites(), favorites)
    }

    func testStorageSaveAndReloadPreferences() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let prefs = UnitConverterPreferences(
            lastSelectedCategoryRawValue: ConversionCategory.dataTransfer.rawValue,
            digitalStorageModeRawValue: DigitalStorageMode.binaryIEC.rawValue,
            decimalPrecision: 4,
            typographyBasePx: 18.0,
            categoryUnits: [
                ConversionCategory.length.rawValue: CategoryUnitPreference(
                    fromUnitID: "length.km",
                    toUnitID: "length.mi"
                ),
                ConversionCategory.digitalStorage.rawValue: CategoryUnitPreference(
                    fromUnitID: "storage.mib_iec",
                    toUnitID: "storage.gib_iec",
                    storageModeRawValue: DigitalStorageMode.binaryIEC.rawValue
                )
            ]
        )

        env.store.savePreferences(prefs)

        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.preferencesFileURL.path))
        XCTAssertEqual(env.store.loadPreferences(), prefs)
    }

    func testStorageClearAllDataRemovesAllThreeFiles() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        env.store.saveHistory([
            ConversionRecord(
                category: ConversionCategory.length.rawValue,
                fromValue: "1",
                fromUnit: "Meters (m)",
                toValue: "100",
                toUnit: "Centimeters (cm)",
                timestamp: Date(timeIntervalSince1970: 1_735_000_000)
            )
        ])
        env.store.saveFavorites([
            PinnedConversionPair(
                categoryRawValue: ConversionCategory.length.rawValue,
                fromUnitID: "length.m",
                toUnitID: "length.cm",
                fromUnitName: "Meters (m)",
                toUnitName: "Centimeters (cm)",
                fromSymbol: "m",
                toSymbol: "cm",
                createdAt: Date(timeIntervalSince1970: 1_735_000_000)
            )
        ])
        env.store.savePreferences(UnitConverterPreferences(decimalPrecision: 5))

        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.historyFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.favoritesFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.preferencesFileURL.path))

        env.store.clearAllData()

        XCTAssertFalse(FileManager.default.fileExists(atPath: env.store.historyFileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: env.store.favoritesFileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: env.store.preferencesFileURL.path))
        XCTAssertEqual(env.store.loadHistory(), [])
        XCTAssertEqual(env.store.loadFavorites(), [])
        XCTAssertEqual(env.store.loadPreferences(), .default)
    }

    func testStorageMissingFilesReturnEmptyAndDefaults() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        XCTAssertEqual(env.store.loadHistory(), [])
        XCTAssertEqual(env.store.loadFavorites(), [])
        XCTAssertEqual(env.store.loadPreferences(), .default)
    }

    func testStorageCreatesNestedBaseDirectoryAutomatically() throws {
        let env = IsolatedStoreEnvironment.create(nestedSubpath: "Level1/Level2/UnitConverter")
        defer { env.cleanup() }

        XCTAssertFalse(FileManager.default.fileExists(atPath: env.directoryURL.path))

        try env.store.saveHistoryThrowing([])
        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.historyFileURL.path))
    }

    // MARK: - Corrupt-File & Legacy Tolerance

    func testStorageCorruptHistoryJSONReturnsEmpty() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        try FileManager.default.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)
        try Data("{not valid json!!!".utf8).write(to: env.store.historyFileURL)

        XCTAssertEqual(env.store.loadHistory(), [])
    }

    func testStorageEmptyHistoryFileReturnsEmpty() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        try FileManager.default.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)
        try Data().write(to: env.store.historyFileURL)

        XCTAssertEqual(env.store.loadHistory(), [])
    }

    func testStorageCorruptFavoritesJSONReturnsEmpty() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        try FileManager.default.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)
        try Data("[{\"broken\": true}".utf8).write(to: env.store.favoritesFileURL)

        XCTAssertEqual(env.store.loadFavorites(), [])
    }

    func testStorageEmptyFavoritesFileReturnsEmpty() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        try FileManager.default.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)
        try Data().write(to: env.store.favoritesFileURL)

        XCTAssertEqual(env.store.loadFavorites(), [])
    }

    func testStorageCorruptPreferencesJSONReturnsDefault() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        try FileManager.default.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)
        try Data("garbage-data".utf8).write(to: env.store.preferencesFileURL)

        XCTAssertEqual(env.store.loadPreferences(), .default)
    }

    func testStoragePartialPreferencesJSONDecodesWithDefaults() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        try FileManager.default.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)
        let partialJSON = """
        {
            "decimalPrecision": 5
        }
        """
        try Data(partialJSON.utf8).write(to: env.store.preferencesFileURL)

        let loaded = env.store.loadPreferences()
        XCTAssertEqual(loaded.decimalPrecision, 5)
        XCTAssertEqual(loaded.typographyBasePx, 16.0)
        XCTAssertEqual(loaded.digitalStorageModeRawValue, DigitalStorageMode.siDecimal.rawValue)
        XCTAssertNil(loaded.lastSelectedCategoryRawValue)
        XCTAssertTrue(loaded.categoryUnits.isEmpty)
    }

    func testStorageLegacySixFieldConversionRecordDecodesCleanly() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        try FileManager.default.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)
        let recordID = UUID()
        let legacyJSON = """
        [
            {
                "id": "\(recordID.uuidString)",
                "category": "Length",
                "fromValue": "10",
                "fromUnit": "Meters (m)",
                "toValue": "32.81",
                "toUnit": "Feet (ft)",
                "timestamp": "2026-01-15T10:30:00Z"
            }
        ]
        """
        try Data(legacyJSON.utf8).write(to: env.store.historyFileURL)

        let loaded = env.store.loadHistory()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].id, recordID)
        XCTAssertEqual(loaded[0].category, "Length")
        XCTAssertEqual(loaded[0].fromValue, "10")
        XCTAssertEqual(loaded[0].fromUnit, "Meters (m)")
        XCTAssertEqual(loaded[0].toValue, "32.81")
        XCTAssertEqual(loaded[0].toUnit, "Feet (ft)")
        XCTAssertNil(loaded[0].fromUnitID)
        XCTAssertNil(loaded[0].toUnitID)
        XCTAssertNil(loaded[0].storageModeRawValue)
    }

    // MARK: - One-Time Legacy UserDefaults Migration

    func testLegacyUserDefaultsMigrationToHistoryJSONAndDeletesKey() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let defaults = try XCTUnwrap(env.makeLegacyDefaults())
        let legacyRecords = [
            ConversionRecord(
                category: ConversionCategory.weight.rawValue,
                fromValue: "1",
                fromUnit: "Kilograms (kg)",
                toValue: "2.2",
                toUnit: "Pounds (lb)",
                timestamp: Date(timeIntervalSince1970: 1_735_000_000)
            )
        ]

        let encoded = try JSONEncoder().encode(legacyRecords)
        defaults.set(encoded, forKey: env.legacyHistoryKey)
        XCTAssertNotNil(defaults.data(forKey: env.legacyHistoryKey))

        let migrated = env.store.loadHistory()
        XCTAssertEqual(migrated, legacyRecords)
        XCTAssertTrue(FileManager.default.fileExists(atPath: env.store.historyFileURL.path))
        XCTAssertNil(defaults.data(forKey: env.legacyHistoryKey))
    }

    func testLegacyUserDefaultsMigrationCapsAtMaxHistoryEntries() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let defaults = try XCTUnwrap(env.makeLegacyDefaults())
        let baseDate = Date(timeIntervalSince1970: 1_735_000_000)
        let legacyRecords: [ConversionRecord] = (0..<230).map { index in
            ConversionRecord(
                category: ConversionCategory.length.rawValue,
                fromValue: "\(index)",
                fromUnit: "Meters (m)",
                toValue: "\(index)",
                toUnit: "Meters (m)",
                timestamp: baseDate.addingTimeInterval(Double(-index))
            )
        }

        defaults.set(try JSONEncoder().encode(legacyRecords), forKey: env.legacyHistoryKey)

        let migrated = env.store.loadHistory()
        XCTAssertEqual(migrated.count, HistoryStorageService.maxHistoryEntries)
        XCTAssertNil(defaults.data(forKey: env.legacyHistoryKey))
    }

    func testLegacyUserDefaultsDoesNotOverwriteExistingHistoryJSON() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let defaults = try XCTUnwrap(env.makeLegacyDefaults())
        let newerRecord = ConversionRecord(
            category: ConversionCategory.temperature.rawValue,
            fromValue: "100",
            fromUnit: "Celsius (°C)",
            toValue: "212",
            toUnit: "Fahrenheit (°F)",
            timestamp: Date(timeIntervalSince1970: 1_736_000_000),
            fromUnitID: "temp.c",
            toUnitID: "temp.f"
        )
        env.store.saveHistory([newerRecord])

        let staleLegacyRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "999",
            fromUnit: "Meters (m)",
            toValue: "0.999",
            toUnit: "Kilometers (km)",
            timestamp: Date(timeIntervalSince1970: 1_700_000_000)
        )
        defaults.set(try JSONEncoder().encode([staleLegacyRecord]), forKey: env.legacyHistoryKey)

        let loaded = env.store.loadHistory()
        XCTAssertEqual(loaded, [newerRecord])
    }

    func testLegacyUserDefaultsCorruptDataReturnsEmptySafely() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let defaults = try XCTUnwrap(env.makeLegacyDefaults())
        defaults.set(Data("corrupt-legacy-bytes".utf8), forKey: env.legacyHistoryKey)

        XCTAssertEqual(env.store.loadHistory(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: env.store.historyFileURL.path))
    }

    // MARK: - ViewModel Initialization & Isolation

    @MainActor
    func testDefaultViewModelDoesNotReadOrWriteDisk() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let seededRecord = ConversionRecord(
            category: ConversionCategory.weight.rawValue,
            fromValue: "10",
            fromUnit: "Kilograms (kg)",
            toValue: "22.05",
            toUnit: "Pounds (lb)",
            timestamp: Date(timeIntervalSince1970: 1_735_000_000)
        )
        env.store.saveHistory([seededRecord])
        env.store.savePreferences(UnitConverterPreferences(
            lastSelectedCategoryRawValue: ConversionCategory.weight.rawValue,
            decimalPrecision: 6
        ))

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        XCTAssertEqual(viewModel.selectedCategory, .length)
        XCTAssertEqual(viewModel.decimalPrecision, 2)
        XCTAssertTrue(viewModel.history.isEmpty)
        XCTAssertTrue(viewModel.pinnedPairs.isEmpty)

        viewModel.selectedCategory = .temperature
        viewModel.decimalPrecision = 4
        viewModel.saveCurrentToHistory()
        viewModel.pinCurrentPair()

        // Disk contents must remain untouched by non-persisting ViewModel
        XCTAssertEqual(env.store.loadHistory(), [seededRecord])
        XCTAssertEqual(env.store.loadPreferences().decimalPrecision, 6)
        XCTAssertTrue(env.store.loadFavorites().isEmpty)
    }

    @MainActor
    func testPersistingViewModelLoadsStateWithoutPollutingUndoStack() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let fixedDate = Date(timeIntervalSince1970: 1_735_000_000)
        let record = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "2",
            fromUnit: "Kilometers (km)",
            toValue: "2,000",
            toUnit: "Meters (m)",
            timestamp: fixedDate,
            fromUnitID: "length.km",
            toUnitID: "length.m"
        )
        let favorite = PinnedConversionPair(
            categoryRawValue: ConversionCategory.length.rawValue,
            fromUnitID: "length.km",
            toUnitID: "length.m",
            fromUnitName: "Kilometers (km)",
            toUnitName: "Meters (m)",
            fromSymbol: "km",
            toSymbol: "m",
            createdAt: fixedDate
        )
        let prefs = UnitConverterPreferences(
            lastSelectedCategoryRawValue: ConversionCategory.digitalStorage.rawValue,
            digitalStorageModeRawValue: DigitalStorageMode.binaryIEC.rawValue,
            decimalPrecision: 4,
            typographyBasePx: 20.0,
            categoryUnits: [
                ConversionCategory.digitalStorage.rawValue: CategoryUnitPreference(
                    fromUnitID: "storage.gib_iec",
                    toUnitID: "storage.mib_iec",
                    storageModeRawValue: DigitalStorageMode.binaryIEC.rawValue
                )
            ]
        )

        env.store.saveHistory([record])
        env.store.saveFavorites([favorite])
        env.store.savePreferences(prefs)

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)

        XCTAssertEqual(viewModel.selectedCategory, .digitalStorage)
        XCTAssertEqual(viewModel.digitalStorageMode, .binaryIEC)
        XCTAssertEqual(viewModel.decimalPrecision, 4)
        XCTAssertEqual(viewModel.typographyBasePx, 20.0)
        XCTAssertEqual(viewModel.fromUnit.id, "storage.gib_iec")
        XCTAssertEqual(viewModel.toUnit.id, "storage.mib_iec")
        XCTAssertEqual(viewModel.toValueString, "1,024")
        XCTAssertEqual(viewModel.history, [record])
        XCTAssertEqual(viewModel.pinnedPairs, [favorite])
        XCTAssertFalse(viewModel.canUndo)
        XCTAssertFalse(viewModel.canRedo)
    }

    @MainActor
    func testTypographyBasePxClampingAndConversionEffect() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.selectedCategory = .typography

        let remIndex = viewModel.currentUnits.firstIndex(where: { $0.id == "typo.rem" }) ?? 3
        let pxIndex = viewModel.currentUnits.firstIndex(where: { $0.id == "typo.px" }) ?? 0
        viewModel.fromUnitIndex = remIndex
        viewModel.toUnitIndex = pxIndex
        viewModel.fromValueString = "2"

        XCTAssertEqual(viewModel.toValueString, "32")

        viewModel.typographyBasePx = 20.0
        XCTAssertEqual(viewModel.toValueString, "40")

        viewModel.typographyBasePx = 0.25
        XCTAssertEqual(viewModel.typographyBasePx, 1.0)
        XCTAssertEqual(viewModel.toValueString, "2")

        viewModel.typographyBasePx = .nan
        XCTAssertEqual(viewModel.typographyBasePx, 16.0)

        viewModel.typographyBasePx = 24.0
        let reloaded = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        XCTAssertEqual(reloaded.typographyBasePx, 24.0)
        XCTAssertEqual(reloaded.toValueString, "24")
    }

    // MARK: - ViewModel History Management

    @MainActor
    func testSaveCurrentToHistoryInsertsAtTopWithUnitIDsAndPersists() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromUnitIndex = 5 // Kilometers
        viewModel.toUnitIndex = 4   // Meters
        viewModel.fromValueString = "3"

        let saved = try XCTUnwrap(viewModel.saveCurrentToHistory())
        XCTAssertEqual(saved.category, ConversionCategory.length.rawValue)
        XCTAssertEqual(saved.fromUnitID, "length.km")
        XCTAssertEqual(saved.toUnitID, "length.m")
        XCTAssertNil(saved.storageModeRawValue)
        XCTAssertEqual(saved.fromValue, "3")
        XCTAssertEqual(saved.toValue, "3,000")
        XCTAssertEqual(viewModel.history.count, 1)
        XCTAssertEqual(viewModel.history.first?.id, saved.id)

        let reloaded = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        XCTAssertEqual(reloaded.history.count, 1)
        XCTAssertEqual(reloaded.history.first?.fromUnitID, "length.km")
        XCTAssertEqual(reloaded.history.first?.toUnitID, "length.m")
    }

    @MainActor
    func testSaveCurrentToHistoryStoresDigitalStorageModeOnlyForDigitalStorage() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.selectedCategory = .digitalStorage
        viewModel.digitalStorageMode = .binaryIEC
        viewModel.fromUnitIndex = 4 // GiB
        viewModel.toUnitIndex = 3   // MiB
        viewModel.fromValueString = "2"

        let iecRecord = try XCTUnwrap(viewModel.saveCurrentToHistory())
        XCTAssertEqual(iecRecord.storageModeRawValue, DigitalStorageMode.binaryIEC.rawValue)
        XCTAssertEqual(iecRecord.fromUnitID, "storage.gib_iec")
        XCTAssertEqual(iecRecord.toUnitID, "storage.mib_iec")

        viewModel.selectedCategory = .length
        let lengthRecord = try XCTUnwrap(viewModel.saveCurrentToHistory())
        XCTAssertNil(lengthRecord.storageModeRawValue)
    }

    @MainActor
    func testSaveCurrentToHistoryDeduplicatesConsecutiveIdenticalEntries() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromUnitIndex = 4 // m
        viewModel.toUnitIndex = 3   // cm
        viewModel.fromValueString = "5"

        let first = viewModel.saveCurrentToHistory()
        let duplicate = viewModel.saveCurrentToHistory()

        XCTAssertNotNil(first)
        XCTAssertNil(duplicate)
        XCTAssertEqual(viewModel.history.count, 1)

        viewModel.fromValueString = "6"
        let second = viewModel.saveCurrentToHistory()
        XCTAssertNotNil(second)
        XCTAssertEqual(viewModel.history.count, 2)
        XCTAssertEqual(viewModel.history.first?.fromValue, "6")
    }

    @MainActor
    func testSaveCurrentToHistoryEnforcesMaxEntriesCap() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        viewModel.fromUnitIndex = 4
        viewModel.toUnitIndex = 3

        for value in 1...215 {
            viewModel.fromValueString = "\(value)"
            viewModel.saveCurrentToHistory()
        }

        XCTAssertEqual(viewModel.history.count, HistoryStorageService.maxHistoryEntries)
        XCTAssertEqual(viewModel.history.first?.fromValue, "215")
        XCTAssertEqual(viewModel.history.last?.fromValue, "16")
    }

    @MainActor
    func testSaveCurrentToHistoryReturnsNilForInvalidInput() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromValueString = ""
        XCTAssertNil(viewModel.saveCurrentToHistory())

        viewModel.fromValueString = "not a number"
        XCTAssertNil(viewModel.saveCurrentToHistory())
        XCTAssertTrue(viewModel.history.isEmpty)
    }

    @MainActor
    func testFilteredHistoryMatchesCategoryUnitValueAndEquation() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        viewModel.selectedCategory = .length
        viewModel.fromUnitIndex = 5 // km
        viewModel.toUnitIndex = 9   // mi
        viewModel.fromValueString = "10"
        viewModel.saveCurrentToHistory()

        viewModel.selectedCategory = .temperature
        viewModel.fromUnitIndex = 0 // C
        viewModel.toUnitIndex = 1   // F
        viewModel.fromValueString = "100"
        viewModel.saveCurrentToHistory()

        viewModel.historySearchText = "   "
        XCTAssertEqual(viewModel.filteredHistory.count, 2)

        viewModel.historySearchText = "temperature"
        XCTAssertEqual(viewModel.filteredHistory.count, 1)
        XCTAssertEqual(viewModel.filteredHistory.first?.category, "Temperature")

        viewModel.historySearchText = "miles"
        XCTAssertEqual(viewModel.filteredHistory.count, 1)
        XCTAssertEqual(viewModel.filteredHistory.first?.category, "Length")

        viewModel.historySearchText = "212"
        XCTAssertEqual(viewModel.filteredHistory.count, 1)
        XCTAssertEqual(viewModel.filteredHistory.first?.toValue, "212")

        viewModel.historySearchText = "100 °c = 212 °f"
        XCTAssertEqual(viewModel.filteredHistory.count, 1)
        XCTAssertEqual(viewModel.filteredHistory.first?.category, "Temperature")

        viewModel.historySearchText = "nonexistent-unit-xyz"
        XCTAssertTrue(viewModel.filteredHistory.isEmpty)
    }

    @MainActor
    func testDeleteHistoryItemRemovesAndPersists() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromValueString = "10"
        let first = try XCTUnwrap(viewModel.saveCurrentToHistory())
        viewModel.fromValueString = "20"
        let second = try XCTUnwrap(viewModel.saveCurrentToHistory())

        viewModel.isEditingHistory = true
        viewModel.toggleHistorySelection(first.id)
        viewModel.deleteHistoryItem(first)

        XCTAssertEqual(viewModel.history.map(\.id), [second.id])
        XCTAssertFalse(viewModel.selectedHistoryIDs.contains(first.id))
        XCTAssertTrue(viewModel.isEditingHistory)
        XCTAssertEqual(env.store.loadHistory().map(\.id), [second.id])

        viewModel.deleteHistoryItem(second)
        XCTAssertTrue(viewModel.history.isEmpty)
        XCTAssertFalse(viewModel.isEditingHistory)
        XCTAssertTrue(env.store.loadHistory().isEmpty)
    }

    @MainActor
    func testDeleteSelectedHistoryOwnedAndInoutOverloads() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromValueString = "1"
        let r1 = try XCTUnwrap(viewModel.saveCurrentToHistory())
        viewModel.fromValueString = "2"
        let r2 = try XCTUnwrap(viewModel.saveCurrentToHistory())
        viewModel.fromValueString = "3"
        let r3 = try XCTUnwrap(viewModel.saveCurrentToHistory())

        viewModel.isEditingHistory = true
        viewModel.toggleHistorySelection(r1.id)
        viewModel.toggleHistorySelection(r3.id)
        viewModel.deleteSelectedHistory()

        XCTAssertEqual(viewModel.history.map(\.id), [r2.id])
        XCTAssertTrue(viewModel.selectedHistoryIDs.isEmpty)
        XCTAssertTrue(viewModel.isEditingHistory)
        XCTAssertEqual(env.store.loadHistory().map(\.id), [r2.id])

        // Verify legacy inout overload remains backward compatible
        var externalHistory = [r1, r2]
        viewModel.selectAllHistory(externalHistory)
        viewModel.deleteSelectedHistory(from: &externalHistory)
        XCTAssertTrue(externalHistory.isEmpty)
        XCTAssertFalse(viewModel.isEditingHistory)
    }

    @MainActor
    func testClearHistoryEmptiesAndPersists() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromValueString = "42"
        let saved = try XCTUnwrap(viewModel.saveCurrentToHistory())
        viewModel.isEditingHistory = true
        viewModel.toggleHistorySelection(saved.id)

        viewModel.clearHistory()

        XCTAssertTrue(viewModel.history.isEmpty)
        XCTAssertTrue(viewModel.selectedHistoryIDs.isEmpty)
        XCTAssertFalse(viewModel.isEditingHistory)
        XCTAssertTrue(env.store.loadHistory().isEmpty)
    }

    @MainActor
    func testCopyableValueEquationAndLoadFromHistoryRestoresStorageModeAndUnitIDs() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let session1 = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        session1.selectedCategory = .digitalStorage
        session1.digitalStorageMode = .binaryIEC
        session1.fromUnitIndex = 4 // GiB
        session1.toUnitIndex = 3   // MiB
        session1.fromValueString = "3"
        let savedRecord = try XCTUnwrap(session1.saveCurrentToHistory())

        XCTAssertEqual(session1.copyableValue(for: savedRecord), "3,072")
        XCTAssertEqual(session1.copyableEquation(for: savedRecord), "3 GiB = 3,072 MiB")

        let session2 = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        session2.selectedCategory = .length
        session2.digitalStorageMode = .siDecimal
        session2.fromValueString = "99"

        let loadedRecord = try XCTUnwrap(session2.history.first)
        session2.loadFromHistory(loadedRecord)

        XCTAssertEqual(session2.selectedCategory, .digitalStorage)
        XCTAssertEqual(session2.digitalStorageMode, .binaryIEC)
        XCTAssertEqual(session2.fromUnit.id, "storage.gib_iec")
        XCTAssertEqual(session2.toUnit.id, "storage.mib_iec")
        XCTAssertEqual(session2.fromValueString, "3")
        XCTAssertEqual(session2.toValueString, "3,072")
    }

    @MainActor
    func testLoadFromHistoryFallsBackToStoredNameWhenUnitIDsAreNil() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        let legacyRecord = ConversionRecord(
            category: ConversionCategory.weight.rawValue,
            fromValue: "2",
            fromUnit: "Kilograms (kg)",
            toValue: "2,000",
            toUnit: "Grams (g)",
            timestamp: Date(timeIntervalSince1970: 1_735_000_000)
        )

        viewModel.loadFromHistory(legacyRecord)

        XCTAssertEqual(viewModel.selectedCategory, .weight)
        XCTAssertEqual(viewModel.fromUnit.id, "weight.kg")
        XCTAssertEqual(viewModel.toUnit.id, "weight.g")
        XCTAssertEqual(viewModel.fromValueString, "2")
        XCTAssertEqual(viewModel.toValueString, "2,000")
    }

    // MARK: - Pinned Favorites

    @MainActor
    func testPinCurrentPairInsertsAndDeduplicatesBySignature() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromUnitIndex = 4 // m
        viewModel.toUnitIndex = 7   // ft

        XCTAssertFalse(viewModel.isCurrentPairPinned)

        let pinned1 = try XCTUnwrap(viewModel.pinCurrentPair())
        XCTAssertTrue(viewModel.isCurrentPairPinned)
        XCTAssertEqual(viewModel.pinnedPairs.count, 1)
        XCTAssertEqual(pinned1.pairSignature, viewModel.currentPairSignature)

        let pinned2 = try XCTUnwrap(viewModel.pinCurrentPair())
        XCTAssertEqual(pinned2.id, pinned1.id)
        XCTAssertEqual(viewModel.pinnedPairs.count, 1)
    }

    @MainActor
    func testTogglePinCurrentPairTogglesOnAndOffAndPersists() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.selectedCategory = .temperature
        viewModel.fromUnitIndex = 0 // C
        viewModel.toUnitIndex = 1   // F

        viewModel.togglePinCurrentPair()
        XCTAssertTrue(viewModel.isCurrentPairPinned)
        XCTAssertEqual(env.store.loadFavorites().count, 1)

        viewModel.togglePinCurrentPair()
        XCTAssertFalse(viewModel.isCurrentPairPinned)
        XCTAssertTrue(viewModel.pinnedPairs.isEmpty)
        XCTAssertTrue(env.store.loadFavorites().isEmpty)
    }

    @MainActor
    func testUnpinPairByIDAndByValue() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromUnitIndex = 4
        viewModel.toUnitIndex = 5
        let pairA = try XCTUnwrap(viewModel.pinCurrentPair())

        viewModel.fromUnitIndex = 6
        viewModel.toUnitIndex = 7
        let pairB = try XCTUnwrap(viewModel.pinCurrentPair())

        XCTAssertEqual(viewModel.pinnedPairs.count, 2)

        viewModel.unpinPair(id: pairA.id)
        XCTAssertEqual(viewModel.pinnedPairs.map(\.id), [pairB.id])
        XCTAssertEqual(env.store.loadFavorites().map(\.id), [pairB.id])

        viewModel.unpinPair(pairB)
        XCTAssertTrue(viewModel.pinnedPairs.isEmpty)
        XCTAssertTrue(env.store.loadFavorites().isEmpty)
    }

    @MainActor
    func testMovePinnedPairReordersSafelyAndPersists() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromUnitIndex = 0; viewModel.toUnitIndex = 1
        let pair1 = try XCTUnwrap(viewModel.pinCurrentPair())
        viewModel.fromUnitIndex = 2; viewModel.toUnitIndex = 3
        let pair2 = try XCTUnwrap(viewModel.pinCurrentPair())
        viewModel.fromUnitIndex = 4; viewModel.toUnitIndex = 5
        let pair3 = try XCTUnwrap(viewModel.pinCurrentPair())

        // Insert-at-0 order: [pair3, pair2, pair1]
        XCTAssertEqual(viewModel.pinnedPairs.map(\.id), [pair3.id, pair2.id, pair1.id])

        viewModel.movePinnedPair(from: 0, to: 2)
        XCTAssertEqual(viewModel.pinnedPairs.map(\.id), [pair2.id, pair1.id, pair3.id])

        viewModel.movePinnedPair(from: 2, to: 1)
        XCTAssertEqual(viewModel.pinnedPairs.map(\.id), [pair2.id, pair3.id, pair1.id])

        let reloaded = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        XCTAssertEqual(reloaded.pinnedPairs.map(\.id), [pair2.id, pair3.id, pair1.id])
    }

    @MainActor
    func testMovePinnedPairIgnoresOutOfBoundsAndNoOpIndices() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        viewModel.movePinnedPair(from: 0, to: 0) // empty array

        viewModel.fromUnitIndex = 0; viewModel.toUnitIndex = 1
        let pair1 = try XCTUnwrap(viewModel.pinCurrentPair())
        viewModel.fromUnitIndex = 2; viewModel.toUnitIndex = 3
        let pair2 = try XCTUnwrap(viewModel.pinCurrentPair())

        let expected = [pair2.id, pair1.id]
        viewModel.movePinnedPair(from: -1, to: 0)
        viewModel.movePinnedPair(from: 0, to: -1)
        viewModel.movePinnedPair(from: 0, to: 5)
        viewModel.movePinnedPair(from: 5, to: 0)
        viewModel.movePinnedPair(from: 1, to: 1)

        XCTAssertEqual(viewModel.pinnedPairs.map(\.id), expected)
    }

    @MainActor
    func testApplyPinnedPairSwitchesCategoryStorageModeAndUnits() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.selectedCategory = .digitalStorage
        viewModel.digitalStorageMode = .binaryIEC
        viewModel.fromUnitIndex = 4 // GiB
        viewModel.toUnitIndex = 3   // MiB
        let iecPair = try XCTUnwrap(viewModel.pinCurrentPair())

        viewModel.selectedCategory = .length
        viewModel.digitalStorageMode = .siDecimal
        viewModel.fromValueString = "4"
        let undoCountBefore = viewModel.undoStack.count

        viewModel.applyPinnedPair(iecPair)

        XCTAssertEqual(viewModel.selectedCategory, .digitalStorage)
        XCTAssertEqual(viewModel.digitalStorageMode, .binaryIEC)
        XCTAssertEqual(viewModel.fromUnit.id, "storage.gib_iec")
        XCTAssertEqual(viewModel.toUnit.id, "storage.mib_iec")
        XCTAssertEqual(viewModel.fromValueString, "4")
        XCTAssertEqual(viewModel.toValueString, "4,096")
        XCTAssertEqual(viewModel.undoStack.count, undoCountBefore + 1)
    }

    @MainActor
    func testPinnedPairsSurviveReloadAndDistinguishSIvsIEC() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.selectedCategory = .digitalStorage
        viewModel.digitalStorageMode = .siDecimal
        viewModel.fromUnitIndex = 0 // Bits
        viewModel.toUnitIndex = 1   // Bytes
        let siPair = try XCTUnwrap(viewModel.pinCurrentPair())

        viewModel.digitalStorageMode = .binaryIEC
        viewModel.fromUnitIndex = 0 // Bits
        viewModel.toUnitIndex = 1   // Bytes
        XCTAssertFalse(viewModel.isCurrentPairPinned)
        let iecPair = try XCTUnwrap(viewModel.pinCurrentPair())

        XCTAssertNotEqual(siPair.pairSignature, iecPair.pairSignature)
        XCTAssertEqual(viewModel.pinnedPairs.count, 2)

        let reloaded = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        XCTAssertEqual(reloaded.pinnedPairs.count, 2)
        XCTAssertEqual(Set(reloaded.pinnedPairs.map(\.pairSignature)), Set([siPair.pairSignature, iecPair.pairSignature]))
    }

    // MARK: - Per-Category Last-Used Units & Preferences

    @MainActor
    func testPerCategoryLastUsedUnitsRememberedAcrossCategorySwitches() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        viewModel.selectedCategory = .length
        viewModel.fromUnitIndex = 5 // km
        viewModel.toUnitIndex = 9   // mi

        viewModel.selectedCategory = .dataTransfer
        viewModel.fromUnitIndex = 2 // Mbps
        viewModel.toUnitIndex = 7   // MB/s

        // Switch back to length -> restores km -> mi
        viewModel.selectedCategory = .length
        XCTAssertEqual(viewModel.fromUnit.id, "length.km")
        XCTAssertEqual(viewModel.toUnit.id, "length.mi")

        // Switch back to dataTransfer -> restores Mbps -> MB/s
        viewModel.selectedCategory = .dataTransfer
        XCTAssertEqual(viewModel.fromUnit.id, "rate.mbps")
        XCTAssertEqual(viewModel.toUnit.id, "rate.MBps")
    }

    @MainActor
    func testPerCategoryLastUsedUnitsSurviveViewModelReload() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let session1 = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        session1.selectedCategory = .length
        session1.fromUnitIndex = 4 // m
        session1.toUnitIndex = 7   // ft

        session1.selectedCategory = .dataTransfer
        session1.fromUnitIndex = 3 // Gbps
        session1.toUnitIndex = 7   // MB/s

        let session2 = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        XCTAssertEqual(session2.selectedCategory, .dataTransfer)
        XCTAssertEqual(session2.fromUnit.id, "rate.gbps")
        XCTAssertEqual(session2.toUnit.id, "rate.MBps")

        session2.selectedCategory = .length
        XCTAssertEqual(session2.fromUnit.id, "length.m")
        XCTAssertEqual(session2.toUnit.id, "length.ft")
    }

    @MainActor
    func testUnvisitedCategoryFallsBackToDefaultIndices() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        viewModel.fromUnitIndex = 5
        viewModel.toUnitIndex = 8

        viewModel.selectedCategory = .pressure
        XCTAssertEqual(viewModel.fromUnitIndex, 0)
        XCTAssertEqual(viewModel.toUnitIndex, 1)
    }

    @MainActor
    func testPreferencesPersistPrecisionStorageModeAndTypographyBaseAcrossReload() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let session1 = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        session1.decimalPrecision = 5
        session1.digitalStorageMode = .binaryIEC
        session1.typographyBasePx = 18.0
        session1.selectedCategory = .energy

        let session2 = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        XCTAssertEqual(session2.decimalPrecision, 5)
        XCTAssertEqual(session2.digitalStorageMode, .binaryIEC)
        XCTAssertEqual(session2.typographyBasePx, 18.0)
        XCTAssertEqual(session2.selectedCategory, .energy)
    }

    // MARK: - Unit Swapping & 50-Step Undo / Redo

    @MainActor
    func testSwapUnitsSwapsAtomicallyInSingleUndoStep() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.fromUnitIndex = 5 // km
        viewModel.toUnitIndex = 4   // m
        viewModel.fromValueString = "2000"
        XCTAssertEqual(viewModel.toValueString, "2,000,000")

        let undoCountBeforeSwap = viewModel.undoStack.count
        viewModel.swapUnits()

        XCTAssertEqual(viewModel.fromUnitIndex, 4)
        XCTAssertEqual(viewModel.toUnitIndex, 5)
        XCTAssertEqual(viewModel.toValueString, "2")
        XCTAssertEqual(viewModel.undoStack.count, undoCountBeforeSwap + 1)

        // Verify swapped pair persisted in categoryUnits
        let savedPref = env.store.loadPreferences().categoryUnits[ConversionCategory.length.rawValue]
        XCTAssertEqual(savedPref?.fromUnitID, "length.m")
        XCTAssertEqual(savedPref?.toUnitID, "length.km")

        // Single undo restores pre-swap pair cleanly
        viewModel.undo()
        XCTAssertEqual(viewModel.fromUnitIndex, 5)
        XCTAssertEqual(viewModel.toUnitIndex, 4)
        XCTAssertEqual(viewModel.toValueString, "2,000,000")
    }

    @MainActor
    func testSwapUnitsNoOpWhenFromEqualsTo() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        viewModel.fromUnitIndex = 4
        viewModel.toUnitIndex = 4
        let undoCountBefore = viewModel.undoStack.count

        viewModel.swapUnits()

        XCTAssertEqual(viewModel.fromUnitIndex, 4)
        XCTAssertEqual(viewModel.toUnitIndex, 4)
        XCTAssertEqual(viewModel.undoStack.count, undoCountBefore)
    }

    @MainActor
    func testUndoRedoAcrossCategoryUnitAndPrecisionChanges() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        let s0 = viewModel.currentSnapshot()

        viewModel.fromUnitIndex = 4 // m
        let s1 = viewModel.currentSnapshot()

        viewModel.toUnitIndex = 5 // km
        let s2 = viewModel.currentSnapshot()

        viewModel.decimalPrecision = 4
        let s3 = viewModel.currentSnapshot()

        viewModel.selectedCategory = .temperature
        let s4 = viewModel.currentSnapshot()

        XCTAssertEqual(viewModel.undoStack.count, 4)
        XCTAssertTrue(viewModel.canUndo)
        XCTAssertFalse(viewModel.canRedo)

        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), s3)
        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), s2)
        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), s1)
        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), s0)
        XCTAssertFalse(viewModel.canUndo)
        XCTAssertTrue(viewModel.canRedo)

        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), s1)
        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), s2)
        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), s3)
        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), s4)
        XCTAssertFalse(viewModel.canRedo)
    }

    @MainActor
    func testUndoRedoAfterSmartQueryAndSearchResult() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        let initialSnapshot = viewModel.currentSnapshot()

        let applied = viewModel.applySmartQuery("100 f to c")
        XCTAssertTrue(applied)
        XCTAssertEqual(viewModel.selectedCategory, .temperature)
        XCTAssertEqual(viewModel.fromUnit.id, "temp.f")
        XCTAssertEqual(viewModel.toUnit.id, "temp.c")
        XCTAssertEqual(viewModel.fromValueString, "100")
        XCTAssertEqual(viewModel.undoStack.count, 1)

        let afterQuerySnapshot = viewModel.currentSnapshot()

        let searchResult = try XCTUnwrap(
            UnitQueryParser.shared.searchUnits(matching: "kWh", limit: 5)
                .first(where: { $0.unit.id == "energy.kwh" })
        )
        viewModel.selectSearchResult(searchResult)
        XCTAssertEqual(viewModel.selectedCategory, .energy)
        XCTAssertEqual(viewModel.fromUnit.id, "energy.kwh")
        XCTAssertEqual(viewModel.undoStack.count, 2)

        let afterSearchSnapshot = viewModel.currentSnapshot()

        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), afterQuerySnapshot)

        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), initialSnapshot)

        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), afterQuerySnapshot)

        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), afterSearchSnapshot)
    }

    @MainActor
    func testUndoRedoAfterLoadFromHistoryAndApplyPinnedPair() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        let startSnapshot = viewModel.currentSnapshot()

        let historyRecord = ConversionRecord(
            category: ConversionCategory.speed.rawValue,
            fromValue: "60",
            fromUnit: "Miles per Hour (mph)",
            toValue: "96.56",
            toUnit: "Kilometers per Hour (km/h)",
            timestamp: Date(timeIntervalSince1970: 1_735_000_000),
            fromUnitID: "speed.mph",
            toUnitID: "speed.kmh"
        )
        viewModel.loadFromHistory(historyRecord)
        XCTAssertEqual(viewModel.undoStack.count, 1)
        let afterHistorySnapshot = viewModel.currentSnapshot()

        let pinnedPair = PinnedConversionPair(
            categoryRawValue: ConversionCategory.weight.rawValue,
            fromUnitID: "weight.kg",
            toUnitID: "weight.lb",
            fromUnitName: "Kilograms (kg)",
            toUnitName: "Pounds (lb)",
            fromSymbol: "kg",
            toSymbol: "lb",
            createdAt: Date(timeIntervalSince1970: 1_735_000_000)
        )
        viewModel.applyPinnedPair(pinnedPair)
        XCTAssertEqual(viewModel.undoStack.count, 2)
        let afterPinSnapshot = viewModel.currentSnapshot()

        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), afterHistorySnapshot)

        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), startSnapshot)

        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), afterHistorySnapshot)

        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), afterPinSnapshot)
    }

    @MainActor
    func testNewEditClearsRedoStack() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        viewModel.fromUnitIndex = 4
        viewModel.toUnitIndex = 5

        viewModel.undo()
        XCTAssertTrue(viewModel.canRedo)

        viewModel.decimalPrecision = 6
        XCTAssertFalse(viewModel.canRedo)
        XCTAssertTrue(viewModel.redoStack.isEmpty)
    }

    @MainActor
    func testUndoStackCapsAtMaxUndoDepth50() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)

        for step in 3...67 {
            viewModel.decimalPrecision = step
        }

        XCTAssertEqual(viewModel.undoStack.count, UnitConverterViewModel.maxUndoDepth)
        XCTAssertEqual(viewModel.decimalPrecision, 67)

        var undoSteps = 0
        while viewModel.canUndo {
            viewModel.undo()
            undoSteps += 1
        }

        XCTAssertEqual(undoSteps, UnitConverterViewModel.maxUndoDepth)
        XCTAssertEqual(viewModel.decimalPrecision, 17)
        XCTAssertEqual(viewModel.redoStack.count, UnitConverterViewModel.maxUndoDepth)

        var redoSteps = 0
        while viewModel.canRedo {
            viewModel.redo()
            redoSteps += 1
        }

        XCTAssertEqual(redoSteps, UnitConverterViewModel.maxUndoDepth)
        XCTAssertEqual(viewModel.decimalPrecision, 67)
    }

    @MainActor
    func testUndoRedoWhenEmptyAreSafeNoOps() {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: false)
        let initial = viewModel.currentSnapshot()

        viewModel.undo()
        XCTAssertEqual(viewModel.currentSnapshot(), initial)
        XCTAssertFalse(viewModel.canUndo)
        XCTAssertFalse(viewModel.canRedo)

        viewModel.redo()
        XCTAssertEqual(viewModel.currentSnapshot(), initial)
        XCTAssertFalse(viewModel.canUndo)
        XCTAssertFalse(viewModel.canRedo)
    }

    // MARK: - Hardening: Corrupt JSON Quarantine & Cross-Surface Sync

    func testStorageQuarantinesCorruptNonEmptyFilesAndAllowsFreshSaveWithoutDeletingBackup() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: env.directoryURL, withIntermediateDirectories: true)

        func quarantineBackups(withPrefix prefix: String) throws -> [URL] {
            let contents = try fileManager.contentsOfDirectory(
                at: env.directoryURL,
                includingPropertiesForKeys: nil
            )
            return contents.filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix(prefix) && name.hasSuffix(".json")
            }
        }

        // 1. Corrupt history.json
        let corruptHistoryData = Data("{corrupt-history-json!!!".utf8)
        try corruptHistoryData.write(to: env.store.historyFileURL)

        XCTAssertEqual(env.store.loadHistory(), [])
        XCTAssertFalse(fileManager.fileExists(atPath: env.store.historyFileURL.path))

        let historyBackups = try quarantineBackups(withPrefix: "history.corrupt-")
        XCTAssertEqual(historyBackups.count, 1)
        let historyBackupURL = try XCTUnwrap(historyBackups.first)
        XCTAssertEqual(try Data(contentsOf: historyBackupURL), corruptHistoryData)

        let freshRecord = ConversionRecord(
            category: ConversionCategory.length.rawValue,
            fromValue: "5",
            fromUnit: "Meters (m)",
            toValue: "500",
            toUnit: "Centimeters (cm)",
            timestamp: Date(timeIntervalSince1970: 1_735_000_000),
            fromUnitID: "length.m",
            toUnitID: "length.cm"
        )
        env.store.saveHistory([freshRecord])
        XCTAssertEqual(env.store.loadHistory(), [freshRecord])
        XCTAssertTrue(fileManager.fileExists(atPath: historyBackupURL.path))
        XCTAssertEqual(try Data(contentsOf: historyBackupURL), corruptHistoryData)

        // 2. Corrupt favorites.json
        let corruptFavoritesData = Data("[{\"broken\": true}".utf8)
        try corruptFavoritesData.write(to: env.store.favoritesFileURL)

        XCTAssertEqual(env.store.loadFavorites(), [])
        XCTAssertFalse(fileManager.fileExists(atPath: env.store.favoritesFileURL.path))

        let favoritesBackups = try quarantineBackups(withPrefix: "favorites.corrupt-")
        XCTAssertEqual(favoritesBackups.count, 1)
        let favoritesBackupURL = try XCTUnwrap(favoritesBackups.first)
        XCTAssertEqual(try Data(contentsOf: favoritesBackupURL), corruptFavoritesData)

        let freshFavorite = PinnedConversionPair(
            categoryRawValue: ConversionCategory.length.rawValue,
            fromUnitID: "length.m",
            toUnitID: "length.ft",
            fromUnitName: "Meters (m)",
            toUnitName: "Feet (ft)",
            fromSymbol: "m",
            toSymbol: "ft",
            createdAt: Date(timeIntervalSince1970: 1_735_000_000)
        )
        env.store.saveFavorites([freshFavorite])
        XCTAssertEqual(env.store.loadFavorites(), [freshFavorite])
        XCTAssertTrue(fileManager.fileExists(atPath: favoritesBackupURL.path))
        XCTAssertEqual(try Data(contentsOf: favoritesBackupURL), corruptFavoritesData)

        // 3. Corrupt preferences.json
        let corruptPreferencesData = Data("not-valid-preferences-json".utf8)
        try corruptPreferencesData.write(to: env.store.preferencesFileURL)

        XCTAssertEqual(env.store.loadPreferences(), .default)
        XCTAssertFalse(fileManager.fileExists(atPath: env.store.preferencesFileURL.path))

        let preferencesBackups = try quarantineBackups(withPrefix: "preferences.corrupt-")
        XCTAssertEqual(preferencesBackups.count, 1)
        let preferencesBackupURL = try XCTUnwrap(preferencesBackups.first)
        XCTAssertEqual(try Data(contentsOf: preferencesBackupURL), corruptPreferencesData)

        let freshPrefs = UnitConverterPreferences(decimalPrecision: 4)
        env.store.savePreferences(freshPrefs)
        XCTAssertEqual(env.store.loadPreferences().decimalPrecision, 4)
        XCTAssertTrue(fileManager.fileExists(atPath: preferencesBackupURL.path))
        XCTAssertEqual(try Data(contentsOf: preferencesBackupURL), corruptPreferencesData)

        // 4. Empty 0-byte files are left untouched (no quarantine backup created)
        try Data().write(to: env.store.historyFileURL)
        XCTAssertEqual(env.store.loadHistory(), [])
        XCTAssertTrue(fileManager.fileExists(atPath: env.store.historyFileURL.path))
        XCTAssertEqual(try quarantineBackups(withPrefix: "history.corrupt-").count, 1)
    }

    @MainActor
    func testCrossSurfaceHistorySyncAndMergeSafetyPreservesExternalRecord() throws {
        let env = IsolatedStoreEnvironment.create()
        defer { env.cleanup() }

        let otherEnv = IsolatedStoreEnvironment.create()
        defer { otherEnv.cleanup() }

        let viewModel = UnitConverterViewModel(storage: env.store, persistsChanges: true)
        viewModel.selectedCategory = .length
        viewModel.fromUnitIndex = 4 // Meters (m)
        viewModel.toUnitIndex = 3   // Centimeters (cm)
        viewModel.fromValueString = "2"

        let localRecord1 = try XCTUnwrap(viewModel.saveCurrentToHistory())
        XCTAssertEqual(viewModel.history.map(\.id), [localRecord1.id])

        // Simulate Menu Bar saving a conversion externally into the same store
        let externalRecord = ConversionRecord(
            category: ConversionCategory.temperature.rawValue,
            fromValue: "100",
            fromUnit: "Celsius (°C)",
            toValue: "212",
            toUnit: "Fahrenheit (°F)",
            timestamp: Date(timeIntervalSince1970: 1_735_000_100),
            fromUnitID: "temp.c",
            toUnitID: "temp.f"
        )
        let appendResult = env.store.appendHistoryRecord(externalRecord)
        XCTAssertTrue(appendResult.didInsert)
        XCTAssertEqual(appendResult.history.map(\.id), [externalRecord.id, localRecord1.id])

        // ViewModel must receive the external record live via notification
        XCTAssertEqual(viewModel.history.map(\.id), [externalRecord.id, localRecord1.id])

        // Consecutive duplicate via appendHistoryRecord is ignored
        let duplicateResult = env.store.appendHistoryRecord(externalRecord)
        XCTAssertFalse(duplicateResult.didInsert)
        XCTAssertEqual(duplicateResult.history.map(\.id), [externalRecord.id, localRecord1.id])

        // Notification from a different store path must NOT affect this ViewModel
        let unrelatedRecord = ConversionRecord(
            category: ConversionCategory.weight.rawValue,
            fromValue: "1",
            fromUnit: "Kilograms (kg)",
            toValue: "1,000",
            toUnit: "Grams (g)",
            timestamp: Date(timeIntervalSince1970: 1_735_000_200),
            fromUnitID: "weight.kg",
            toUnitID: "weight.g"
        )
        let _ = otherEnv.store.appendHistoryRecord(unrelatedRecord)
        XCTAssertEqual(viewModel.history.map(\.id), [externalRecord.id, localRecord1.id])

        // Subsequent saveCurrentToHistory() on ViewModel must merge cleanly and preserve externalRecord
        viewModel.fromValueString = "5"
        let localRecord2 = try XCTUnwrap(viewModel.saveCurrentToHistory())
        XCTAssertEqual(viewModel.history.map(\.id), [localRecord2.id, externalRecord.id, localRecord1.id])
        XCTAssertEqual(env.store.loadHistory().map(\.id), [localRecord2.id, externalRecord.id, localRecord1.id])

        // Deleting a single item on ViewModel must preserve externalRecord
        viewModel.deleteHistoryItem(localRecord1)
        XCTAssertEqual(viewModel.history.map(\.id), [localRecord2.id, externalRecord.id])
        XCTAssertEqual(env.store.loadHistory().map(\.id), [localRecord2.id, externalRecord.id])

        // Batch deleting selected items on ViewModel must also preserve externalRecord
        viewModel.isEditingHistory = true
        viewModel.toggleHistorySelection(localRecord2.id)
        viewModel.deleteSelectedHistory()
        XCTAssertEqual(viewModel.history.map(\.id), [externalRecord.id])
        XCTAssertEqual(env.store.loadHistory().map(\.id), [externalRecord.id])
        XCTAssertTrue(viewModel.selectedHistoryIDs.isEmpty)
        XCTAssertTrue(viewModel.isEditingHistory)
    }
}
