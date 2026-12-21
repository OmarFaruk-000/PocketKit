//
//  HistoryStorageService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

final class HistoryStorageService: Sendable {
    nonisolated static let maxHistoryEntries: Int = 200
    nonisolated static let shared = HistoryStorageService()

    nonisolated static var defaultBaseDirectoryURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("PocketKit", isDirectory: true)
            .appendingPathComponent("UnitConverter", isDirectory: true)
    }

    nonisolated let baseDirectoryURL: URL
    nonisolated(unsafe) private let legacyDefaults: UserDefaults?
    nonisolated private let legacyHistoryKey: String
    nonisolated private let ioLock = NSLock()

    nonisolated var historyFileURL: URL {
        baseDirectoryURL.appendingPathComponent("history.json", isDirectory: false)
    }

    nonisolated var favoritesFileURL: URL {
        baseDirectoryURL.appendingPathComponent("favorites.json", isDirectory: false)
    }

    nonisolated var preferencesFileURL: URL {
        baseDirectoryURL.appendingPathComponent("preferences.json", isDirectory: false)
    }

    nonisolated init(
        baseDirectoryURL: URL = HistoryStorageService.defaultBaseDirectoryURL,
        legacyDefaults: UserDefaults? = .standard,
        legacyHistoryKey: String = "conversion_history_data"
    ) {
        self.baseDirectoryURL = baseDirectoryURL
        self.legacyDefaults = legacyDefaults
        self.legacyHistoryKey = legacyHistoryKey
    }

    // MARK: - History

    nonisolated func saveHistory(_ history: [ConversionRecord]) {
        try? saveHistoryThrowing(history)
    }

    nonisolated func saveHistoryThrowing(_ history: [ConversionRecord]) throws {
        ioLock.lock()
        defer { ioLock.unlock() }

        let cappedHistory = Array(history.prefix(Self.maxHistoryEntries))
        try writeAtomically(cappedHistory, to: historyFileURL)
    }

    nonisolated func loadHistory() -> [ConversionRecord] {
        ioLock.lock()
        defer { ioLock.unlock() }

        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: historyFileURL.path) {
            guard let data = try? Data(contentsOf: historyFileURL),
                  let records = decodeJSON([ConversionRecord].self, from: data) else {
                return []
            }
            return records
        }

        // One-time migration from legacy UserDefaults storage when history.json does not exist yet
        guard let legacyDefaults,
              let legacyData = legacyDefaults.data(forKey: legacyHistoryKey),
              let decodedLegacy = decodeJSON([ConversionRecord].self, from: legacyData) else {
            return []
        }

        let migrated = Array(decodedLegacy.prefix(Self.maxHistoryEntries))
        if (try? writeAtomically(migrated, to: historyFileURL)) != nil {
            legacyDefaults.removeObject(forKey: legacyHistoryKey)
        }
        return migrated
    }

    // MARK: - Pinned Favorites

    nonisolated func loadFavorites() -> [PinnedConversionPair] {
        ioLock.lock()
        defer { ioLock.unlock() }

        guard FileManager.default.fileExists(atPath: favoritesFileURL.path),
              let data = try? Data(contentsOf: favoritesFileURL),
              let favorites = decodeJSON([PinnedConversionPair].self, from: data) else {
            return []
        }
        return favorites
    }

    nonisolated func saveFavorites(_ favorites: [PinnedConversionPair]) {
        ioLock.lock()
        defer { ioLock.unlock() }

        try? writeAtomically(favorites, to: favoritesFileURL)
    }

    // MARK: - Preferences

    nonisolated func loadPreferences() -> UnitConverterPreferences {
        ioLock.lock()
        defer { ioLock.unlock() }

        guard FileManager.default.fileExists(atPath: preferencesFileURL.path),
              let data = try? Data(contentsOf: preferencesFileURL),
              let preferences = decodeJSON(UnitConverterPreferences.self, from: data) else {
            return .default
        }
        return preferences
    }

    nonisolated func savePreferences(_ preferences: UnitConverterPreferences) {
        ioLock.lock()
        defer { ioLock.unlock() }

        try? writeAtomically(preferences, to: preferencesFileURL)
    }

    // MARK: - Maintenance

    nonisolated func clearAllData() {
        ioLock.lock()
        defer { ioLock.unlock() }

        let fileManager = FileManager.default
        for url in [historyFileURL, favoritesFileURL, preferencesFileURL] {
            if fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    // MARK: - Atomic JSON Helpers

    nonisolated private func writeAtomically<T: Encodable>(_ value: T, to fileURL: URL) throws {
        let fileManager = FileManager.default
        let directoryURL = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(value)
        try data.write(to: fileURL, options: .atomic)
    }

    nonisolated private func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        guard !data.isEmpty else { return nil }

        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        if let decoded = try? isoDecoder.decode(type, from: data) {
            return decoded
        }

        let fallbackDecoder = JSONDecoder()
        return try? fallbackDecoder.decode(type, from: data)
    }
}
