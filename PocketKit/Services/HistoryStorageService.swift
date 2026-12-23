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
    nonisolated static let historyDidChangeNotification = Notification.Name("PocketKit.UnitConverter.HistoryDidChange")
    nonisolated static let favoritesDidChangeNotification = Notification.Name("PocketKit.UnitConverter.FavoritesDidChange")
    nonisolated static let preferencesDidChangeNotification = Notification.Name("PocketKit.UnitConverter.PreferencesDidChange")
    nonisolated static let storePathUserInfoKey = "storePath"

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
        do {
            let cappedHistory = Array(history.prefix(Self.maxHistoryEntries))
            try writeAtomically(cappedHistory, to: historyFileURL)
            ioLock.unlock()
        } catch {
            ioLock.unlock()
            throw error
        }

        postHistoryDidChange()
    }

    nonisolated func appendHistoryRecord(_ record: ConversionRecord) -> (history: [ConversionRecord], didInsert: Bool) {
        ioLock.lock()
        let current = loadHistoryLocked()

        if let latest = current.first,
           latest.category == record.category,
           latest.fromValue == record.fromValue,
           latest.fromUnit == record.fromUnit,
           latest.toValue == record.toValue,
           latest.toUnit == record.toUnit,
           latest.storageModeRawValue == record.storageModeRawValue {
            ioLock.unlock()
            return (current, false)
        }

        let updated = Array(([record] + current).prefix(Self.maxHistoryEntries))
        do {
            try writeAtomically(updated, to: historyFileURL)
        } catch {
            ioLock.unlock()
            return (current, false)
        }
        ioLock.unlock()

        postHistoryDidChange()
        return (updated, true)
    }

    nonisolated func removeHistoryRecords(ids: Set<UUID>) -> [ConversionRecord] {
        ioLock.lock()
        let current = loadHistoryLocked()
        let updated = current.filter { !ids.contains($0.id) }
        try? writeAtomically(updated, to: historyFileURL)
        ioLock.unlock()

        postHistoryDidChange()
        return updated
    }

    nonisolated func loadHistory() -> [ConversionRecord] {
        ioLock.lock()
        defer { ioLock.unlock() }

        return loadHistoryLocked()
    }

    nonisolated private func loadHistoryLocked() -> [ConversionRecord] {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: historyFileURL.path) {
            guard let data = try? Data(contentsOf: historyFileURL) else {
                return []
            }
            if let records = decodeJSON([ConversionRecord].self, from: data) {
                return records
            }
            if !data.isEmpty {
                quarantineCorruptFileIfNeeded(at: historyFileURL, rawData: data)
            }
            return []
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
              let data = try? Data(contentsOf: favoritesFileURL) else {
            return []
        }
        if let favorites = decodeJSON([PinnedConversionPair].self, from: data) {
            return favorites
        }
        if !data.isEmpty {
            quarantineCorruptFileIfNeeded(at: favoritesFileURL, rawData: data)
        }
        return []
    }

    nonisolated func saveFavorites(_ favorites: [PinnedConversionPair]) {
        ioLock.lock()
        try? writeAtomically(favorites, to: favoritesFileURL)
        ioLock.unlock()

        postFavoritesDidChange()
    }

    // MARK: - Preferences

    nonisolated func loadPreferences() -> UnitConverterPreferences {
        ioLock.lock()
        defer { ioLock.unlock() }

        guard FileManager.default.fileExists(atPath: preferencesFileURL.path),
              let data = try? Data(contentsOf: preferencesFileURL) else {
            return .default
        }
        if let preferences = decodeJSON(UnitConverterPreferences.self, from: data) {
            return preferences
        }
        if !data.isEmpty {
            quarantineCorruptFileIfNeeded(at: preferencesFileURL, rawData: data)
        }
        return .default
    }

    nonisolated func savePreferences(_ preferences: UnitConverterPreferences) {
        ioLock.lock()
        try? writeAtomically(preferences, to: preferencesFileURL)
        ioLock.unlock()

        postPreferencesDidChange()
    }

    // MARK: - Maintenance

    nonisolated func clearAllData() {
        ioLock.lock()
        let fileManager = FileManager.default
        for url in [historyFileURL, favoritesFileURL, preferencesFileURL] {
            if fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
        }
        ioLock.unlock()

        postHistoryDidChange()
        postFavoritesDidChange()
        postPreferencesDidChange()
    }

    // MARK: - Notifications & Corrupt File Quarantine

    nonisolated private func postHistoryDidChange() {
        postStoreNotification(name: Self.historyDidChangeNotification)
    }

    nonisolated private func postFavoritesDidChange() {
        postStoreNotification(name: Self.favoritesDidChangeNotification)
    }

    nonisolated private func postPreferencesDidChange() {
        postStoreNotification(name: Self.preferencesDidChangeNotification)
    }

    nonisolated private func postStoreNotification(name: Notification.Name) {
        NotificationCenter.default.post(
            name: name,
            object: nil,
            userInfo: [Self.storePathUserInfoKey: baseDirectoryURL.path]
        )
    }

    nonisolated private func quarantineCorruptFileIfNeeded(at fileURL: URL, rawData: Data) {
        guard !rawData.isEmpty else { return }

        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path) else { return }

        let stem = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension.isEmpty ? "json" : fileURL.pathExtension

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let timestamp = formatter.string(from: Date())
        let shortUUID = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()

        let backupName = "\(stem).corrupt-\(timestamp)-\(shortUUID).\(ext)"
        let backupURL = fileURL.deletingLastPathComponent().appendingPathComponent(backupName, isDirectory: false)

        try? fileManager.moveItem(at: fileURL, to: backupURL)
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
