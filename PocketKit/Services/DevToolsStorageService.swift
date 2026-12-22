import Foundation

/// Hardened, thread-safe, 100% offline atomic JSON disk storage for PocketKit Developer Tools.
/// Manages history, snippets, pinned tools, and preferences with corrupt-file quarantine.
nonisolated final class DevToolsStorageService: Sendable {
    nonisolated static let maxHistoryEntries: Int = 200
    nonisolated static let maxSnippets: Int = 250
    nonisolated static let shared = DevToolsStorageService()

    nonisolated static let historyDidChangeNotification = Notification.Name("PocketKit.DeveloperTools.HistoryDidChange")
    nonisolated static let snippetsDidChangeNotification = Notification.Name("PocketKit.DeveloperTools.SnippetsDidChange")
    nonisolated static let pinnedToolsDidChangeNotification = Notification.Name("PocketKit.DeveloperTools.PinnedToolsDidChange")
    nonisolated static let storePathUserInfoKey = "storePath"

    nonisolated static var defaultBaseDirectoryURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("PocketKit", isDirectory: true)
            .appendingPathComponent("DeveloperTools", isDirectory: true)
    }

    nonisolated let baseDirectoryURL: URL

    nonisolated var historyFileURL: URL {
        baseDirectoryURL.appendingPathComponent("history.json", isDirectory: false)
    }

    nonisolated var snippetsFileURL: URL {
        baseDirectoryURL.appendingPathComponent("snippets.json", isDirectory: false)
    }

    nonisolated var pinnedToolsFileURL: URL {
        baseDirectoryURL.appendingPathComponent("pinned_tools.json", isDirectory: false)
    }

    nonisolated var preferencesFileURL: URL {
        baseDirectoryURL.appendingPathComponent("preferences.json", isDirectory: false)
    }

    nonisolated private let ioLock = NSLock()

    nonisolated init(baseDirectoryURL: URL = DevToolsStorageService.defaultBaseDirectoryURL) {
        self.baseDirectoryURL = baseDirectoryURL
    }

    // MARK: - Merge-Safe Atomic History APIs

    nonisolated func loadHistory() -> [DevToolHistoryEntry] {
        ioLock.withLock {
            loadDecodedUnlocked([DevToolHistoryEntry].self, from: historyFileURL, default: [])
        }
    }

    nonisolated func saveHistory(_ entries: [DevToolHistoryEntry]) {
        try? saveHistoryThrowing(entries)
    }

    nonisolated func saveHistoryThrowing(_ entries: [DevToolHistoryEntry]) throws {
        let capped = Array(entries.prefix(Self.maxHistoryEntries))
        try ioLock.withLock {
            try writeAtomically(capped, to: historyFileURL)
        }
        postHistoryDidChange()
    }

    nonisolated func appendHistoryEntry(
        _ entry: DevToolHistoryEntry
    ) -> (history: [DevToolHistoryEntry], didInsert: Bool) {
        var didWrite = false
        let result: (history: [DevToolHistoryEntry], didInsert: Bool) = ioLock.withLock {
            let current = loadDecodedUnlocked([DevToolHistoryEntry].self, from: historyFileURL, default: [])
            if current.first?.matchesContent(of: entry) == true {
                return (current, false)
            }

            let updated = Array(([entry] + current).prefix(Self.maxHistoryEntries))
            do {
                try writeAtomically(updated, to: historyFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
            return (updated, true)
        }

        if didWrite {
            postHistoryDidChange()
        }
        return result
    }

    nonisolated func removeHistoryEntries(ids: Set<UUID>) -> [DevToolHistoryEntry] {
        guard !ids.isEmpty else {
            return loadHistory()
        }

        var didWrite = false
        let updated: [DevToolHistoryEntry] = ioLock.withLock {
            let current = loadDecodedUnlocked([DevToolHistoryEntry].self, from: historyFileURL, default: [])
            let filtered = current.filter { !ids.contains($0.id) }
            guard filtered.count != current.count else {
                return current
            }

            do {
                try writeAtomically(filtered, to: historyFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
            return filtered
        }

        if didWrite {
            postHistoryDidChange()
        }
        return updated
    }

    nonisolated func clearHistory() {
        var didWrite = false
        ioLock.withLock {
            do {
                try writeAtomically([DevToolHistoryEntry](), to: historyFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
        }
        if didWrite {
            postHistoryDidChange()
        }
    }

    // MARK: - Atomic Snippets / Scratchpads APIs

    nonisolated func loadSnippets() -> [DevToolSnippet] {
        ioLock.withLock {
            loadDecodedUnlocked([DevToolSnippet].self, from: snippetsFileURL, default: [])
        }
    }

    nonisolated func saveSnippets(_ snippets: [DevToolSnippet]) {
        let capped = Array(snippets.prefix(Self.maxSnippets))
        var didWrite = false
        ioLock.withLock {
            do {
                try writeAtomically(capped, to: snippetsFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
        }
        if didWrite {
            postSnippetsDidChange()
        }
    }

    nonisolated func upsertSnippet(_ snippet: DevToolSnippet) -> [DevToolSnippet] {
        var didWrite = false
        let updated: [DevToolSnippet] = ioLock.withLock {
            var current = loadDecodedUnlocked([DevToolSnippet].self, from: snippetsFileURL, default: [])
            current.removeAll { $0.id == snippet.id }
            current.insert(snippet, at: 0)
            let capped = Array(current.prefix(Self.maxSnippets))
            do {
                try writeAtomically(capped, to: snippetsFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
            return capped
        }

        if didWrite {
            postSnippetsDidChange()
        }
        return updated
    }

    nonisolated func removeSnippets(ids: Set<UUID>) -> [DevToolSnippet] {
        guard !ids.isEmpty else {
            return loadSnippets()
        }

        var didWrite = false
        let updated: [DevToolSnippet] = ioLock.withLock {
            let current = loadDecodedUnlocked([DevToolSnippet].self, from: snippetsFileURL, default: [])
            let filtered = current.filter { !ids.contains($0.id) }
            guard filtered.count != current.count else {
                return current
            }

            do {
                try writeAtomically(filtered, to: snippetsFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
            return filtered
        }

        if didWrite {
            postSnippetsDidChange()
        }
        return updated
    }

    // MARK: - Atomic Pinned Tools APIs

    nonisolated func loadPinnedTools() -> [DeveloperTool] {
        ioLock.withLock {
            let loaded = loadDecodedUnlocked([DeveloperTool].self, from: pinnedToolsFileURL, default: [])
            return Self.deduplicatedTools(loaded)
        }
    }

    nonisolated func savePinnedTools(_ tools: [DeveloperTool]) {
        let deduplicated = Self.deduplicatedTools(tools)
        var didWrite = false
        ioLock.withLock {
            do {
                try writeAtomically(deduplicated, to: pinnedToolsFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
        }
        if didWrite {
            postPinnedToolsDidChange()
        }
    }

    nonisolated func togglePinnedTool(_ tool: DeveloperTool) -> (pinned: [DeveloperTool], isPinned: Bool) {
        var didWrite = false
        let result: (pinned: [DeveloperTool], isPinned: Bool) = ioLock.withLock {
            var current = Self.deduplicatedTools(
                loadDecodedUnlocked([DeveloperTool].self, from: pinnedToolsFileURL, default: [])
            )

            let isPinned: Bool
            if let existingIndex = current.firstIndex(of: tool) {
                current.remove(at: existingIndex)
                isPinned = false
            } else {
                current.append(tool)
                isPinned = true
            }

            do {
                try writeAtomically(current, to: pinnedToolsFileURL)
                didWrite = true
            } catch {
                didWrite = false
            }
            return (current, isPinned)
        }

        if didWrite {
            postPinnedToolsDidChange()
        }
        return result
    }

    // MARK: - Preferences & Maintenance APIs

    nonisolated func loadPreferences() -> DevToolsPreferences {
        ioLock.withLock {
            loadDecodedUnlocked(DevToolsPreferences.self, from: preferencesFileURL, default: .default)
        }
    }

    nonisolated func savePreferences(_ preferences: DevToolsPreferences) {
        ioLock.withLock {
            try? writeAtomically(preferences, to: preferencesFileURL)
        }
    }

    nonisolated func clearAllData() {
        let fileURLs = [historyFileURL, snippetsFileURL, pinnedToolsFileURL, preferencesFileURL]
        ioLock.withLock {
            let fileManager = FileManager.default
            for fileURL in fileURLs where fileManager.fileExists(atPath: fileURL.path) {
                try? fileManager.removeItem(at: fileURL)
            }
        }
        postHistoryDidChange()
        postSnippetsDidChange()
        postPinnedToolsDidChange()
    }

    // MARK: - Private I/O & Quarantine Helpers

    private nonisolated func loadDecodedUnlocked<T: Decodable>(
        _ type: T.Type,
        from fileURL: URL,
        default defaultValue: T
    ) -> T {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return defaultValue
        }
        guard let rawData = try? Data(contentsOf: fileURL) else {
            return defaultValue
        }
        // Leave 0-byte empty files untouched rather than quarantining them.
        guard !rawData.isEmpty else {
            return defaultValue
        }
        if let decoded = decodeJSON(type, from: rawData) {
            return decoded
        }
        quarantineCorruptFileIfNeeded(at: fileURL, rawData: rawData)
        return defaultValue
    }

    private nonisolated func writeAtomically<T: Encodable>(_ value: T, to fileURL: URL) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: nil
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(value)
        try data.write(to: fileURL, options: [.atomic])
    }

    private nonisolated func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        if let decoded = try? isoDecoder.decode(type, from: data) {
            return decoded
        }

        let fallbackDecoder = JSONDecoder()
        return try? fallbackDecoder.decode(type, from: data)
    }

    /// Moves an unreadable non-empty JSON file to a timestamped sibling backup so corrupt bytes
    /// are preserved for recovery without blocking future reads or writes.
    private nonisolated func quarantineCorruptFileIfNeeded(at fileURL: URL, rawData: Data) {
        guard !rawData.isEmpty else { return }
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path) else { return }

        let stem = fileURL.deletingPathExtension().lastPathComponent
        let fileExtension = fileURL.pathExtension.isEmpty ? "json" : fileURL.pathExtension

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"

        let timestamp = formatter.string(from: Date())
        let shortUUID = String(UUID().uuidString.prefix(8))
        let backupFilename = "\(stem).corrupt-\(timestamp)-\(shortUUID).\(fileExtension)"
        let backupURL = fileURL
            .deletingLastPathComponent()
            .appendingPathComponent(backupFilename, isDirectory: false)

        try? fileManager.moveItem(at: fileURL, to: backupURL)
    }

    private nonisolated static func deduplicatedTools(_ tools: [DeveloperTool]) -> [DeveloperTool] {
        var seen: Set<DeveloperTool> = []
        var result: [DeveloperTool] = []
        result.reserveCapacity(tools.count)
        for tool in tools where seen.insert(tool).inserted {
            result.append(tool)
        }
        return result
    }

    // MARK: - Private Notification Helpers (Always Called Outside `ioLock`)

    private nonisolated func postHistoryDidChange() {
        NotificationCenter.default.post(
            name: Self.historyDidChangeNotification,
            object: self,
            userInfo: [Self.storePathUserInfoKey: baseDirectoryURL.path]
        )
    }

    private nonisolated func postSnippetsDidChange() {
        NotificationCenter.default.post(
            name: Self.snippetsDidChangeNotification,
            object: self,
            userInfo: [Self.storePathUserInfoKey: baseDirectoryURL.path]
        )
    }

    private nonisolated func postPinnedToolsDidChange() {
        NotificationCenter.default.post(
            name: Self.pinnedToolsDidChangeNotification,
            object: self,
            userInfo: [Self.storePathUserInfoKey: baseDirectoryURL.path]
        )
    }
}
