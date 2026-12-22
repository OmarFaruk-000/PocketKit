import Foundation
import Testing
@testable import PocketKitCore

// MARK: - Isolated Temp Storage Helper

private struct IsolatedDevToolsStore: Sendable {
    let directoryURL: URL
    let storage: DevToolsStorageService

    init(prefix: String = "PocketKitDevToolsPersistenceTests") {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        self.directoryURL = url
        self.storage = DevToolsStorageService(baseDirectoryURL: url)
    }

    func siblingStorage() -> DevToolsStorageService {
        DevToolsStorageService(baseDirectoryURL: directoryURL)
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: directoryURL)
    }

    func quarantineFiles(forStem stem: String) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else {
            return []
        }
        let items = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        )
        return items.filter { $0.lastPathComponent.hasPrefix("\(stem).corrupt-") }
    }
}

// MARK: - Model Tests

@Suite("DevTools Persistence Models")
struct DevToolsPersistenceModelsTests {
    @Test("History entry under field cap preserves exact strings and sets wasTruncated false")
    func historyEntryUnderCapPreservesExactFields() {
        let entry = DevToolHistoryEntry(
            tool: .json,
            input: "{\"hello\":\"world\"}",
            secondaryInput: "secondary",
            output: "{\n  \"hello\" : \"world\"\n}",
            options: ["indent": "2"]
        )

        #expect(entry.input == "{\"hello\":\"world\"}")
        #expect(entry.secondaryInput == "secondary")
        #expect(entry.output == "{\n  \"hello\" : \"world\"\n}")
        #expect(entry.options == ["indent": "2"])
        #expect(entry.wasTruncated == false)
    }

    @Test("History entry at exact maxStoredFieldCharacters is not truncated")
    func historyEntryAtExactCapIsNotTruncated() {
        let exact = String(repeating: "a", count: DevToolHistoryEntry.maxStoredFieldCharacters)
        let entry = DevToolHistoryEntry(
            tool: .base64,
            input: exact,
            secondaryInput: exact,
            output: exact
        )

        #expect(entry.input.count == DevToolHistoryEntry.maxStoredFieldCharacters)
        #expect(entry.secondaryInput.count == DevToolHistoryEntry.maxStoredFieldCharacters)
        #expect(entry.output.count == DevToolHistoryEntry.maxStoredFieldCharacters)
        #expect(entry.wasTruncated == false)
    }

    @Test("History entry exceeding maxStoredFieldCharacters truncates cleanly and sets flag")
    func historyEntryOverCapTruncatesCleanly() {
        let oversized = String(repeating: "x", count: DevToolHistoryEntry.maxStoredFieldCharacters + 500)
        let entry = DevToolHistoryEntry(
            tool: .json,
            input: oversized,
            secondaryInput: "ok",
            output: oversized
        )

        #expect(entry.input.count == DevToolHistoryEntry.maxStoredFieldCharacters)
        #expect(entry.secondaryInput == "ok")
        #expect(entry.output.count == DevToolHistoryEntry.maxStoredFieldCharacters)
        #expect(entry.wasTruncated == true)
    }

    @Test("History entry truncates secondaryInput alone and sets wasTruncated")
    func historyEntryTruncatesSecondaryInputAlone() {
        let oversizedSecondary = String(repeating: "z", count: DevToolHistoryEntry.maxStoredFieldCharacters + 10)
        let entry = DevToolHistoryEntry(
            tool: .diffInspector,
            input: "left",
            secondaryInput: oversizedSecondary,
            output: "diff"
        )

        #expect(entry.input == "left")
        #expect(entry.secondaryInput.count == DevToolHistoryEntry.maxStoredFieldCharacters)
        #expect(entry.wasTruncated == true)
    }

    @Test("History entry builds auto-summary and honors explicit summary")
    func historyEntrySummaryGeneration() {
        let autoEntry = DevToolHistoryEntry(
            tool: .sqlAndText,
            input: "  SELECT   *\nFROM   users\nWHERE active = 1  "
        )
        #expect(autoEntry.summary == "SQL & Text: SELECT * FROM users WHERE active = 1")

        let longInput = String(repeating: "token ", count: 30)
        let truncatedSummaryEntry = DevToolHistoryEntry(tool: .json, input: longInput)
        #expect(truncatedSummaryEntry.summary.hasPrefix("JSON: "))
        #expect(truncatedSummaryEntry.summary.hasSuffix("…"))

        let customEntry = DevToolHistoryEntry(
            tool: .url,
            input: "https://example.com",
            summary: "  Parse production URL  "
        )
        #expect(customEntry.summary == "Parse production URL")
    }

    @Test("History entry matchesContent compares semantic fields and ignores metadata")
    func historyEntryMatchesContent() {
        let base = DevToolHistoryEntry(
            id: UUID(),
            tool: .json,
            input: "{\"a\":1}",
            secondaryInput: "",
            output: "{\n  \"a\" : 1\n}",
            options: ["indent": "2"],
            summary: "First",
            timestamp: Date(timeIntervalSince1970: 100)
        )
        let sameContent = DevToolHistoryEntry(
            id: UUID(),
            tool: .json,
            input: "{\"a\":1}",
            secondaryInput: "",
            output: "{\n  \"a\" : 1\n}",
            options: ["indent": "2"],
            summary: "Different summary",
            timestamp: Date(timeIntervalSince1970: 200)
        )
        let differentTool = DevToolHistoryEntry(
            tool: .base64,
            input: base.input,
            secondaryInput: base.secondaryInput,
            output: base.output,
            options: base.options
        )
        let differentOptions = DevToolHistoryEntry(
            tool: .json,
            input: base.input,
            secondaryInput: base.secondaryInput,
            output: base.output,
            options: ["indent": "4"]
        )

        #expect(base.matchesContent(of: sameContent) == true)
        #expect(base.matchesContent(of: differentTool) == false)
        #expect(base.matchesContent(of: differentOptions) == false)
    }

    @Test("Preferences decode partial and empty JSON with resilient defaults")
    func preferencesPartialJSONDecoding() throws {
        let emptyJSON = Data("{}".utf8)
        let decodedEmpty = try JSONDecoder().decode(DevToolsPreferences.self, from: emptyJSON)
        #expect(decodedEmpty == .default)

        let partialJSON = Data(
            """
            {
              "isHistoryPaused": true,
              "lastSelectedToolRawValue": "Regex Lab"
            }
            """.utf8
        )
        let decodedPartial = try JSONDecoder().decode(DevToolsPreferences.self, from: partialJSON)
        #expect(decodedPartial.isHistoryPaused == true)
        #expect(decodedPartial.lastSelectedToolRawValue == "Regex Lab")
        #expect(decodedPartial.excludeSensitiveToolsFromHistory == true)
        #expect(decodedPartial.smartPasteAutoBannerEnabled == true)
        #expect(decodedPartial.perToolOptions.isEmpty)
    }

    @Test("Snippet defaults updatedAt to createdAt when omitted")
    func snippetDefaultTimestamps() {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let snippet = DevToolSnippet(
            title: "Healthcheck",
            tool: .json,
            input: "{\"ok\":true}",
            createdAt: created
        )
        #expect(snippet.createdAt == created)
        #expect(snippet.updatedAt == created)
    }
}

// MARK: - Atomic Storage & Quarantine Tests

@Suite("DevTools Atomic Storage")
struct DevToolsStorageServiceTests {
    @Test("Missing storage files return safe empty collections and default preferences")
    func missingFilesReturnDefaults() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        #expect(isolated.storage.loadHistory().isEmpty)
        #expect(isolated.storage.loadSnippets().isEmpty)
        #expect(isolated.storage.loadPinnedTools().isEmpty)
        #expect(isolated.storage.loadPreferences() == .default)
        #expect(FileManager.default.fileExists(atPath: isolated.directoryURL.path) == false)
    }

    @Test("Nested non-existent directory is created automatically on save")
    func nestedDirectoryAutoCreation() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitNested-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let nested = root
            .appendingPathComponent("Level1", isDirectory: true)
            .appendingPathComponent("Level2", isDirectory: true)
        let storage = DevToolsStorageService(baseDirectoryURL: nested)

        storage.savePreferences(DevToolsPreferences(isHistoryPaused: true))
        #expect(FileManager.default.fileExists(atPath: storage.preferencesFileURL.path))
        #expect(storage.loadPreferences().isHistoryPaused == true)
    }

    @Test("History round-trip preserves entries and fields")
    func historyRoundTrip() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let entry = DevToolHistoryEntry(
            tool: .diffInspector,
            input: "old line",
            secondaryInput: "new line",
            output: "- old line\n+ new line",
            options: ["mode": "inline"],
            summary: "Diff check",
            timestamp: Date(timeIntervalSince1970: 1_735_689_600)
        )

        isolated.storage.saveHistory([entry])
        let loaded = isolated.storage.loadHistory()
        #expect(loaded.count == 1)
        #expect(loaded.first == entry)
    }

    @Test("History save caps entries at maxHistoryEntries")
    func historySaveCapsAtMax() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let total = DevToolsStorageService.maxHistoryEntries + 25
        let entries = (0..<total).map { index in
            DevToolHistoryEntry(tool: .json, input: "{\"idx\":\(index)}")
        }

        isolated.storage.saveHistory(entries)
        let loaded = isolated.storage.loadHistory()
        #expect(loaded.count == DevToolsStorageService.maxHistoryEntries)
        #expect(loaded.first?.input == "{\"idx\":0}")
        #expect(loaded.last?.input == "{\"idx\":\(DevToolsStorageService.maxHistoryEntries - 1)}")
    }

    @Test("appendHistoryEntry suppresses consecutive duplicates but allows non-consecutive repeats")
    func appendHistoryEntryDuplicateSuppression() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let first = DevToolHistoryEntry(tool: .base64, input: "hello", output: "aGVsbG8=")
        let duplicate = DevToolHistoryEntry(tool: .base64, input: "hello", output: "aGVsbG8=")
        let different = DevToolHistoryEntry(tool: .base64, input: "world", output: "d29ybGQ=")
        let repeatedLater = DevToolHistoryEntry(tool: .base64, input: "hello", output: "aGVsbG8=")

        let r1 = isolated.storage.appendHistoryEntry(first)
        #expect(r1.didInsert == true)
        #expect(r1.history.count == 1)

        let r2 = isolated.storage.appendHistoryEntry(duplicate)
        #expect(r2.didInsert == false)
        #expect(r2.history.count == 1)

        let r3 = isolated.storage.appendHistoryEntry(different)
        #expect(r3.didInsert == true)
        #expect(r3.history.count == 2)

        let r4 = isolated.storage.appendHistoryEntry(repeatedLater)
        #expect(r4.didInsert == true)
        #expect(r4.history.count == 3)
        #expect(r4.history.first?.id == repeatedLater.id)
    }

    @Test("appendHistoryEntry caps stored history at maxHistoryEntries")
    func appendHistoryEntryCapsAtMax() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let seed = (0..<DevToolsStorageService.maxHistoryEntries).map { index in
            DevToolHistoryEntry(tool: .json, input: "{\"seed\":\(index)}")
        }
        isolated.storage.saveHistory(seed)

        let newest = DevToolHistoryEntry(tool: .json, input: "{\"newest\":true}")
        let result = isolated.storage.appendHistoryEntry(newest)
        #expect(result.didInsert == true)
        #expect(result.history.count == DevToolsStorageService.maxHistoryEntries)
        #expect(result.history.first?.id == newest.id)
    }

    @Test("removeHistoryEntries removes only requested IDs and is merge-safe")
    func removeHistoryEntriesMergeSafe() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let a = DevToolHistoryEntry(tool: .json, input: "A")
        let b = DevToolHistoryEntry(tool: .url, input: "B")
        let c = DevToolHistoryEntry(tool: .base64, input: "C")
        isolated.storage.saveHistory([a, b, c])

        let afterEmpty = isolated.storage.removeHistoryEntries(ids: [])
        #expect(afterEmpty.count == 3)

        let afterUnknown = isolated.storage.removeHistoryEntries(ids: [UUID()])
        #expect(afterUnknown.count == 3)

        let afterRemove = isolated.storage.removeHistoryEntries(ids: [b.id])
        let remainingIDs = afterRemove.map(\.id)
        #expect(remainingIDs == [a.id, c.id])
    }

    @Test("clearHistory removes all stored history entries")
    func clearHistoryEmptiesStore() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        _ = isolated.storage.appendHistoryEntry(DevToolHistoryEntry(tool: .json, input: "{\"a\":1}"))
        #expect(isolated.storage.loadHistory().count == 1)

        isolated.storage.clearHistory()
        #expect(isolated.storage.loadHistory().isEmpty)
    }

    @Test("Snippets round-trip and upsertSnippet inserts new vs updates existing ID in place")
    func snippetsUpsertInsertAndUpdate() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let s1 = DevToolSnippet(title: "First", tool: .json, input: "{\"v\":1}", tags: ["api"])
        let s2 = DevToolSnippet(title: "Second", tool: .sqlAndText, input: "SELECT 1;", tags: ["sql"])

        let after1 = isolated.storage.upsertSnippet(s1)
        #expect(after1.count == 1)
        let after2 = isolated.storage.upsertSnippet(s2)
        #expect(after2.map(\.id) == [s2.id, s1.id])

        var updatedS1 = s1
        updatedS1.title = "First Updated"
        updatedS1.input = "{\"v\":2}"
        let afterUpdate = isolated.storage.upsertSnippet(updatedS1)
        #expect(afterUpdate.count == 2)
        #expect(afterUpdate.first?.id == s1.id)
        #expect(afterUpdate.first?.title == "First Updated")
        #expect(isolated.storage.loadSnippets().first?.input == "{\"v\":2}")
    }

    @Test("Snippets storage caps at maxSnippets")
    func snippetsCapAtMax() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let total = DevToolsStorageService.maxSnippets + 20
        let list = (0..<total).map { index in
            DevToolSnippet(title: "Snippet \(index)", tool: .json, input: "{\"n\":\(index)}")
        }
        isolated.storage.saveSnippets(list)
        let loaded = isolated.storage.loadSnippets()
        #expect(loaded.count == DevToolsStorageService.maxSnippets)

        let extra = DevToolSnippet(title: "Newest", tool: .regexLab, input: "[a-z]+")
        let afterUpsert = isolated.storage.upsertSnippet(extra)
        #expect(afterUpsert.count == DevToolsStorageService.maxSnippets)
        #expect(afterUpsert.first?.id == extra.id)
    }

    @Test("removeSnippets deletes only specified IDs")
    func removeSnippetsTargetedDeletion() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let s1 = DevToolSnippet(title: "One", tool: .json, input: "{}")
        let s2 = DevToolSnippet(title: "Two", tool: .url, input: "https://example.com")
        let s3 = DevToolSnippet(title: "Three", tool: .base64, input: "abc")
        isolated.storage.saveSnippets([s1, s2, s3])

        let remaining = isolated.storage.removeSnippets(ids: [s1.id, s3.id])
        #expect(remaining.map(\.id) == [s2.id])
    }

    @Test("Pinned tools round-trip with order-preserving deduplication")
    func pinnedToolsRoundTripAndDedup() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        isolated.storage.savePinnedTools([.regexLab, .json, .regexLab, .url, .json])
        let loaded = isolated.storage.loadPinnedTools()
        #expect(loaded == [.regexLab, .json, .url])
    }

    @Test("togglePinnedTool adds and removes tools atomically")
    func togglePinnedToolAtomically() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let added1 = isolated.storage.togglePinnedTool(.json)
        #expect(added1.isPinned == true)
        #expect(added1.pinned == [.json])

        let added2 = isolated.storage.togglePinnedTool(.colorAndContrast)
        #expect(added2.isPinned == true)
        #expect(added2.pinned == [.json, .colorAndContrast])

        let removed1 = isolated.storage.togglePinnedTool(.json)
        #expect(removed1.isPinned == false)
        #expect(removed1.pinned == [.colorAndContrast])
    }

    @Test("Preferences round-trip and clearAllData wipes all four store files")
    func preferencesRoundTripAndClearAllData() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let prefs = DevToolsPreferences(
            lastSelectedToolRawValue: DeveloperTool.timestampAndCron.rawValue,
            isHistoryPaused: true,
            excludeSensitiveToolsFromHistory: false,
            smartPasteAutoBannerEnabled: false,
            perToolOptions: [DeveloperTool.json.rawValue: ["indent": "4"]]
        )
        isolated.storage.savePreferences(prefs)
        _ = isolated.storage.appendHistoryEntry(DevToolHistoryEntry(tool: .json, input: "{}"))
        _ = isolated.storage.upsertSnippet(DevToolSnippet(title: "S", tool: .json, input: "{}"))
        _ = isolated.storage.togglePinnedTool(.json)

        #expect(isolated.storage.loadPreferences() == prefs)

        isolated.storage.clearAllData()
        #expect(isolated.storage.loadHistory().isEmpty)
        #expect(isolated.storage.loadSnippets().isEmpty)
        #expect(isolated.storage.loadPinnedTools().isEmpty)
        #expect(isolated.storage.loadPreferences() == .default)
    }

    @Test("Corrupt history.json quarantines exact bytes and allows fresh writes without deleting backup")
    func corruptHistoryJSONQuarantines() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        try FileManager.default.createDirectory(at: isolated.directoryURL, withIntermediateDirectories: true)
        let corruptBytes = Data("{ not valid history json !!!".utf8)
        try corruptBytes.write(to: isolated.storage.historyFileURL)

        let loaded = isolated.storage.loadHistory()
        #expect(loaded.isEmpty)

        let backups = try isolated.quarantineFiles(forStem: "history")
        #expect(backups.count == 1)
        let backupURL = try #require(backups.first)
        let backupBytes = try Data(contentsOf: backupURL)
        #expect(backupBytes == corruptBytes)

        let fresh = DevToolHistoryEntry(tool: .json, input: "{\"recovered\":true}")
        let appendResult = isolated.storage.appendHistoryEntry(fresh)
        #expect(appendResult.didInsert == true)
        #expect(isolated.storage.loadHistory().count == 1)
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test("Corrupt snippets.json quarantines exact bytes and allows fresh writes")
    func corruptSnippetsJSONQuarantines() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        try FileManager.default.createDirectory(at: isolated.directoryURL, withIntermediateDirectories: true)
        let corruptBytes = Data("[{\"broken\":".utf8)
        try corruptBytes.write(to: isolated.storage.snippetsFileURL)

        #expect(isolated.storage.loadSnippets().isEmpty)

        let backups = try isolated.quarantineFiles(forStem: "snippets")
        #expect(backups.count == 1)
        let backupURL = try #require(backups.first)
        #expect(try Data(contentsOf: backupURL) == corruptBytes)

        let fresh = DevToolSnippet(title: "Recovered", tool: .url, input: "https://pocketkit.app")
        _ = isolated.storage.upsertSnippet(fresh)
        #expect(isolated.storage.loadSnippets().count == 1)
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test("Corrupt pinned_tools.json quarantines exact bytes and allows fresh writes")
    func corruptPinnedToolsJSONQuarantines() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        try FileManager.default.createDirectory(at: isolated.directoryURL, withIntermediateDirectories: true)
        let corruptBytes = Data("[\"NotARealTool\", 123".utf8)
        try corruptBytes.write(to: isolated.storage.pinnedToolsFileURL)

        #expect(isolated.storage.loadPinnedTools().isEmpty)

        let backups = try isolated.quarantineFiles(forStem: "pinned_tools")
        #expect(backups.count == 1)
        let backupURL = try #require(backups.first)
        #expect(try Data(contentsOf: backupURL) == corruptBytes)

        let toggled = isolated.storage.togglePinnedTool(.regexLab)
        #expect(toggled.pinned == [.regexLab])
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test("Corrupt preferences.json quarantines exact bytes and allows fresh writes")
    func corruptPreferencesJSONQuarantines() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        try FileManager.default.createDirectory(at: isolated.directoryURL, withIntermediateDirectories: true)
        let corruptBytes = Data("corrupt preferences payload".utf8)
        try corruptBytes.write(to: isolated.storage.preferencesFileURL)

        #expect(isolated.storage.loadPreferences() == .default)

        let backups = try isolated.quarantineFiles(forStem: "preferences")
        #expect(backups.count == 1)
        let backupURL = try #require(backups.first)
        #expect(try Data(contentsOf: backupURL) == corruptBytes)

        isolated.storage.savePreferences(DevToolsPreferences(isHistoryPaused: true))
        #expect(isolated.storage.loadPreferences().isHistoryPaused == true)
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test("Zero-byte empty JSON files return safe defaults without creating quarantine files")
    func zeroByteFilesDoNotQuarantine() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        try FileManager.default.createDirectory(at: isolated.directoryURL, withIntermediateDirectories: true)
        let empty = Data()
        try empty.write(to: isolated.storage.historyFileURL)
        try empty.write(to: isolated.storage.snippetsFileURL)
        try empty.write(to: isolated.storage.pinnedToolsFileURL)
        try empty.write(to: isolated.storage.preferencesFileURL)

        #expect(isolated.storage.loadHistory().isEmpty)
        #expect(isolated.storage.loadSnippets().isEmpty)
        #expect(isolated.storage.loadPinnedTools().isEmpty)
        #expect(isolated.storage.loadPreferences() == .default)

        #expect(try isolated.quarantineFiles(forStem: "history").isEmpty)
        #expect(try isolated.quarantineFiles(forStem: "snippets").isEmpty)
        #expect(try isolated.quarantineFiles(forStem: "pinned_tools").isEmpty)
        #expect(try isolated.quarantineFiles(forStem: "preferences").isEmpty)
    }
}

// MARK: - Workspace ViewModel Persistence & Isolation Tests

@Suite("DeveloperTools Workspace Persistence")
@MainActor
struct DeveloperToolsWorkspacePersistenceTests {
    @Test("Non-persisting default ViewModel never reads or writes seeded disk data")
    func nonPersistingViewModelIsolatesFromDisk() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let seededHistory = DevToolHistoryEntry(tool: .url, input: "https://seed.test")
        let seededSnippet = DevToolSnippet(title: "Seeded", tool: .json, input: "{\"seed\":1}")
        isolated.storage.saveHistory([seededHistory])
        isolated.storage.saveSnippets([seededSnippet])
        isolated.storage.savePinnedTools([.regexLab])
        isolated.storage.savePreferences(
            DevToolsPreferences(
                lastSelectedToolRawValue: DeveloperTool.colorAndContrast.rawValue,
                isHistoryPaused: true
            )
        )

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: false)
        #expect(vm.selectedTool == .json)
        #expect(vm.history.isEmpty)
        #expect(vm.snippets.isEmpty)
        #expect(vm.pinnedTools.isEmpty)
        #expect(vm.preferences == .default)

        vm.selectTool(.base64)
        vm.updateInput("transient")
        vm.setOption("urlSafe", forKey: "variant")
        _ = vm.recordHistory()
        _ = vm.saveCurrentBufferAsSnippet(title: "Transient Snippet")
        _ = vm.togglePin(for: .base64)
        vm.setHistoryPaused(true)

        #expect(isolated.storage.loadHistory().map(\.id) == [seededHistory.id])
        #expect(isolated.storage.loadSnippets().map(\.id) == [seededSnippet.id])
        #expect(isolated.storage.loadPinnedTools() == [.regexLab])
        #expect(isolated.storage.loadPreferences().lastSelectedToolRawValue == DeveloperTool.colorAndContrast.rawValue)
    }

    @Test("Persisting ViewModel restores history, snippets, pinned tools, selected tool, and per-tool options across restart")
    func persistingViewModelRestoresAcrossRestart() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm1 = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm1.selectTool(.formatConverter)
        vm1.setOption("yaml", forKey: "sourceFormat", tool: .formatConverter)
        vm1.setOption("json", forKey: "targetFormat", tool: .formatConverter)
        vm1.setOption("4", forKey: "indent", tool: .json)
        vm1.updateInput("app: PocketKit", for: .formatConverter)
        vm1.updateOutput("{\"app\":\"PocketKit\"}", for: .formatConverter)
        let recorded = vm1.recordHistory(for: .formatConverter, summary: "YAML to JSON")
        let savedSnippet = vm1.saveCurrentBufferAsSnippet(
            title: "Sample YAML",
            tool: .formatConverter,
            tags: ["yaml", "config"]
        )
        _ = vm1.togglePin(for: .formatConverter)
        _ = vm1.togglePin(for: .regexLab)

        let vm2 = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        #expect(vm2.selectedTool == .formatConverter)
        #expect(vm2.history.count == 1)
        #expect(vm2.history.first?.id == recorded?.id)
        #expect(vm2.snippets.count == 1)
        #expect(vm2.snippets.first?.id == savedSnippet?.id)
        #expect(vm2.pinnedTools == [.formatConverter, .regexLab])

        // Per-tool options are restored without overwriting input/output.
        #expect(vm2.option(forKey: "sourceFormat", tool: .formatConverter) == "yaml")
        #expect(vm2.option(forKey: "targetFormat", tool: .formatConverter) == "json")
        #expect(vm2.option(forKey: "indent", tool: .json) == "4")
        #expect(vm2.buffer(for: .formatConverter).input.isEmpty)
        #expect(vm2.buffer(for: .formatConverter).output.isEmpty)
    }

    @Test("Persisting ViewModel ignores invalid lastSelectedToolRawValue safely")
    func persistingViewModelIgnoresInvalidLastSelectedTool() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        isolated.storage.savePreferences(
            DevToolsPreferences(lastSelectedToolRawValue: "NonExistentTool")
        )

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        #expect(vm.selectedTool == .json)
    }

    @Test("setOption persists updates and removes empty per-tool option dictionaries cleanly")
    func setOptionPersistsAndCleansEmptyEntries() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.setOption("2", forKey: "indent", tool: .json)
        #expect(isolated.storage.loadPreferences().perToolOptions[DeveloperTool.json.rawValue] == ["indent": "2"])

        vm.setOption(nil, forKey: "indent", tool: .json)
        #expect(isolated.storage.loadPreferences().perToolOptions[DeveloperTool.json.rawValue] == nil)
    }

    @Test("resetAllBuffers clears transient workspace state without touching persisted collections")
    func resetAllBuffersPreservesPersistedState() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.updateInput("{\"keep\":true}", for: .json)
        _ = vm.recordHistory(for: .json)
        _ = vm.saveCurrentBufferAsSnippet(title: "Keep Me", tool: .json)
        _ = vm.togglePin(for: .json)
        _ = vm.analyzeSmartPaste("{\"keep\":true}")
        vm.lastStatusMessage = "Ready"

        vm.resetAllBuffers()

        #expect(vm.buffers.isEmpty)
        #expect(vm.smartPasteInput.isEmpty)
        #expect(vm.smartPasteDetections.isEmpty)
        #expect(vm.lastStatusMessage == nil)
        #expect(vm.history.count == 1)
        #expect(vm.snippets.count == 1)
        #expect(vm.pinnedTools == [.json])
        #expect(isolated.storage.loadHistory().count == 1)
        #expect(isolated.storage.loadSnippets().count == 1)
        #expect(isolated.storage.loadPinnedTools() == [.json])
    }

    @Test("Privacy guard blocks JWT and UUID/Secrets by default while allowing standard tools")
    func privacyGuardBlocksSensitiveToolsByDefault() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        #expect(vm.shouldRecordHistory(for: .jwtDebugger) == false)
        #expect(vm.shouldRecordHistory(for: .uuidAndSecrets) == false)
        #expect(vm.shouldRecordHistory(for: .json) == true)
        #expect(vm.shouldRecordHistory(for: .base64) == true)

        vm.updateInput("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig", for: .jwtDebugger)
        vm.updateInput("sk_live_secret_token", for: .uuidAndSecrets)
        vm.updateInput("{\"ok\":true}", for: .json)
        vm.updateInput("hello", for: .base64)

        #expect(vm.recordHistory(for: .jwtDebugger) == nil)
        #expect(vm.recordHistory(for: .uuidAndSecrets) == nil)
        #expect(vm.recordHistory(for: .json) != nil)
        #expect(vm.recordHistory(for: .base64) != nil)
        #expect(vm.history.count == 2)
    }

    @Test("Disabling excludeSensitiveToolsFromHistory allows sensitive tools to record")
    func privacyGuardAllowsSensitiveWhenDisabled() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.setExcludeSensitiveToolsFromHistory(false)

        #expect(vm.shouldRecordHistory(for: .jwtDebugger) == true)
        #expect(vm.shouldRecordHistory(for: .uuidAndSecrets) == true)

        vm.updateInput("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig", for: .jwtDebugger)
        vm.updateInput("550e8400-e29b-41d4-a716-446655440000", for: .uuidAndSecrets)

        #expect(vm.recordHistory(for: .jwtDebugger) != nil)
        #expect(vm.recordHistory(for: .uuidAndSecrets) != nil)
        #expect(vm.history.count == 2)
    }

    @Test("History pause blocks all tools while force true overrides pause and sensitive guard")
    func privacyGuardPauseAndForceOverride() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.setHistoryPaused(true)
        vm.updateInput("{\"paused\":true}", for: .json)
        vm.updateInput("secret-jwt-payload", for: .jwtDebugger)

        #expect(vm.shouldRecordHistory(for: .json) == false)
        #expect(vm.recordHistory(for: .json) == nil)
        #expect(vm.recordHistory(for: .jwtDebugger) == nil)

        let forcedJSON = vm.recordHistory(for: .json, force: true)
        let forcedJWT = vm.recordHistory(for: .jwtDebugger, force: true)
        #expect(forcedJSON != nil)
        #expect(forcedJWT != nil)
        #expect(vm.history.count == 2)
    }

    @Test("recordHistory skips completely empty buffers and records output-only or secondary-only buffers")
    func recordHistoryEmptyBufferRules() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("   \n\t  ", for: .json)
        vm.updateSecondaryInput(" ", for: .json)
        vm.updateOutput("", for: .json)
        #expect(vm.recordHistory(for: .json) == nil)

        vm.updateOutput("generated output", for: .hashAndChecksum)
        #expect(vm.recordHistory(for: .hashAndChecksum) != nil)

        vm.updateSecondaryInput("right side diff", for: .diffInspector)
        #expect(vm.recordHistory(for: .diffInspector) != nil)
        #expect(vm.history.count == 2)
    }

    @Test("recordHistory suppresses consecutive duplicates in both non-persisting and persisting modes")
    func recordHistorySuppressesConsecutiveDuplicates() {
        let inMemoryVM = DeveloperToolsWorkspaceViewModel()
        inMemoryVM.updateInput("same", for: .base64)
        #expect(inMemoryVM.recordHistory(for: .base64) != nil)
        #expect(inMemoryVM.recordHistory(for: .base64) == nil)
        #expect(inMemoryVM.history.count == 1)

        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }
        let persistedVM = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        persistedVM.updateInput("same", for: .base64)
        #expect(persistedVM.recordHistory(for: .base64) != nil)
        #expect(persistedVM.recordHistory(for: .base64) == nil)
        #expect(persistedVM.history.count == 1)
    }

    @Test("filteredHistory filters by tool and searches tool names, summary, input, and output")
    func filteredHistorySearchAndToolFilter() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("alpha input", for: .json)
        vm.updateOutput("omega output", for: .json)
        _ = vm.recordHistory(for: .json, summary: "Config Parse")

        vm.updateInput("https://pocketkit.dev/docs", for: .url)
        vm.updateOutput("query=1", for: .url)
        _ = vm.recordHistory(for: .url, summary: "Docs Link")

        vm.historyToolFilter = .url
        #expect(vm.filteredHistory.count == 1)
        #expect(vm.filteredHistory.first?.tool == .url)

        vm.historyToolFilter = nil
        vm.historySearchText = "CONFIG"
        #expect(vm.filteredHistory.count == 1)
        #expect(vm.filteredHistory.first?.tool == .json)

        vm.historySearchText = "omega"
        #expect(vm.filteredHistory.count == 1)
        #expect(vm.filteredHistory.first?.tool == .json)

        vm.historySearchText = "pocketkit.dev"
        #expect(vm.filteredHistory.count == 1)
        #expect(vm.filteredHistory.first?.tool == .url)

        vm.historySearchText = "JSON Formatter"
        #expect(vm.filteredHistory.count == 1)
        #expect(vm.filteredHistory.first?.tool == .json)
    }

    @Test("restoreHistoryEntry loads into isolated tool buffer without clobbering other tools")
    func restoreHistoryEntryPreservesOtherBuffers() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("{\"untouched\":true}", for: .json)
        vm.updateOutput("pretty json", for: .json)

        let entry = DevToolHistoryEntry(
            tool: .diffInspector,
            input: "left text",
            secondaryInput: "right text",
            output: "diff result",
            options: ["ignoreWhitespace": "true"]
        )

        vm.restoreHistoryEntry(entry)

        #expect(vm.selectedTool == .diffInspector)
        #expect(vm.buffer(for: .diffInspector).input == "left text")
        #expect(vm.buffer(for: .diffInspector).secondaryInput == "right text")
        #expect(vm.buffer(for: .diffInspector).output == "diff result")
        #expect(vm.buffer(for: .diffInspector).options == ["ignoreWhitespace": "true"])

        #expect(vm.buffer(for: .json).input == "{\"untouched\":true}")
        #expect(vm.buffer(for: .json).output == "pretty json")
    }

    @Test("History multi-select, single delete, batch delete, and clear manage editing state cleanly")
    func historySelectionDeletionAndClear() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.updateInput("one", for: .json)
        let e1 = try #require(vm.recordHistory(for: .json))
        vm.updateInput("two", for: .url)
        let e2 = try #require(vm.recordHistory(for: .url))
        vm.updateInput("three", for: .base64)
        let e3 = try #require(vm.recordHistory(for: .base64))

        vm.isEditingHistory = true
        vm.toggleHistorySelection(e1.id)
        #expect(vm.selectedHistoryIDs == [e1.id])
        vm.toggleHistorySelection(e1.id)
        #expect(vm.selectedHistoryIDs.isEmpty)

        vm.historyToolFilter = .url
        vm.selectAllFilteredHistory()
        #expect(vm.selectedHistoryIDs == [e2.id])

        vm.deleteSelectedHistory()
        #expect(vm.history.map(\.id) == [e3.id, e1.id])
        #expect(vm.selectedHistoryIDs.isEmpty)
        #expect(vm.isEditingHistory == true)

        vm.deleteHistoryEntry(e1)
        #expect(vm.history.map(\.id) == [e3.id])

        vm.clearHistory()
        #expect(vm.history.isEmpty)
        #expect(vm.isEditingHistory == false)
        #expect(isolated.storage.loadHistory().isEmpty)
    }

    @Test("reloadHistoryFromStorage prunes stale selection IDs and exits editing mode when empty")
    func reloadHistoryPrunesStaleSelections() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.updateInput("item-1", for: .json)
        let e1 = try #require(vm.recordHistory(for: .json))
        vm.updateInput("item-2", for: .json)
        let e2 = try #require(vm.recordHistory(for: .json))

        vm.isEditingHistory = true
        vm.toggleHistorySelection(e1.id)
        vm.toggleHistorySelection(e2.id)

        _ = isolated.storage.removeHistoryEntries(ids: [e1.id])
        #expect(vm.selectedHistoryIDs == [e2.id])
        #expect(vm.isEditingHistory == true)

        isolated.storage.clearHistory()
        #expect(vm.history.isEmpty)
        #expect(vm.selectedHistoryIDs.isEmpty)
        #expect(vm.isEditingHistory == false)
    }

    @Test("Cross-surface external history writes sync live and ViewModel deletes never clobber external entries")
    func crossSurfaceHistorySyncAndMergeSafety() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        let menuBarStorage = isolated.siblingStorage()

        vm.updateInput("main window entry", for: .json)
        let mainEntry = try #require(vm.recordHistory(for: .json))

        let externalEntry = DevToolHistoryEntry(tool: .base64, input: "menu bar payload", output: "bWVudQ==")
        _ = menuBarStorage.appendHistoryEntry(externalEntry)

        #expect(vm.history.count == 2)
        #expect(vm.history.first?.id == externalEntry.id)

        // Delete main entry via ViewModel; external entry must survive.
        vm.deleteHistoryEntry(mainEntry)
        #expect(vm.history.map(\.id) == [externalEntry.id])
        #expect(menuBarStorage.loadHistory().map(\.id) == [externalEntry.id])
    }

    @Test("Cross-surface external snippet writes sync live and ViewModel deletes preserve external snippets")
    func crossSurfaceSnippetSyncAndMergeSafety() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        let menuBarStorage = isolated.siblingStorage()

        vm.updateInput("{\"local\":1}", for: .json)
        let localSnippet = try #require(vm.saveCurrentBufferAsSnippet(title: "Local", tool: .json))

        let externalSnippet = DevToolSnippet(title: "Menu Bar Quick Snippet", tool: .url, input: "https://apple.com")
        _ = menuBarStorage.upsertSnippet(externalSnippet)

        #expect(vm.snippets.count == 2)
        #expect(vm.snippets.first?.id == externalSnippet.id)

        vm.deleteSnippet(localSnippet)
        #expect(vm.snippets.map(\.id) == [externalSnippet.id])
        #expect(menuBarStorage.loadSnippets().map(\.id) == [externalSnippet.id])
    }

    @Test("Cross-surface external pinned tool toggles sync live and ViewModel toggles merge safely")
    func crossSurfacePinnedToolSyncAndMergeSafety() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        let menuBarStorage = isolated.siblingStorage()

        _ = menuBarStorage.togglePinnedTool(.regexLab)
        #expect(vm.pinnedTools == [.regexLab])

        _ = vm.togglePin(for: .json)
        #expect(vm.pinnedTools == [.regexLab, .json])
        #expect(menuBarStorage.loadPinnedTools() == [.regexLab, .json])
    }

    @Test("Notifications from a different store directory are strictly ignored")
    func notificationsFromOtherStoreAreIgnored() {
        let storeA = IsolatedDevToolsStore(prefix: "StoreA")
        let storeB = IsolatedDevToolsStore(prefix: "StoreB")
        defer {
            storeA.cleanup()
            storeB.cleanup()
        }

        let vmA = DeveloperToolsWorkspaceViewModel(storage: storeA.storage, persistsChanges: true)
        _ = storeB.storage.appendHistoryEntry(DevToolHistoryEntry(tool: .json, input: "{\"b\":1}"))
        _ = storeB.storage.upsertSnippet(DevToolSnippet(title: "B", tool: .json, input: "{}"))
        _ = storeB.storage.togglePinnedTool(.url)

        #expect(vmA.history.isEmpty)
        #expect(vmA.snippets.isEmpty)
        #expect(vmA.pinnedTools.isEmpty)
    }

    @Test("saveCurrentBufferAsSnippet trims title, normalizes and deduplicates tags, and persists")
    func saveCurrentBufferAsSnippetNormalizesTags() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.updateInput("SELECT id FROM users;", for: .sqlAndText)
        vm.setOption("postgres", forKey: "dialect", tool: .sqlAndText)

        let saved = vm.saveCurrentBufferAsSnippet(
            title: "  Active Users Query  ",
            tool: .sqlAndText,
            tags: ["  SQL ", "", "sql", "prod", "  PROD  ", "analytics"],
            notes: "  Read-only query  "
        )

        #expect(saved != nil)
        #expect(saved?.title == "Active Users Query")
        #expect(saved?.tags == ["SQL", "prod", "analytics"])
        #expect(saved?.notes == "Read-only query")
        #expect(saved?.options == ["dialect": "postgres"])
        #expect(isolated.storage.loadSnippets().count == 1)
    }

    @Test("saveCurrentBufferAsSnippet rejects empty title or completely empty buffer and accepts secondary-only buffer")
    func saveCurrentBufferAsSnippetValidation() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("non-empty", for: .json)
        #expect(vm.saveCurrentBufferAsSnippet(title: "   ", tool: .json) == nil)

        vm.updateInput("  \n ", for: .diffInspector)
        vm.updateSecondaryInput("  ", for: .diffInspector)
        #expect(vm.saveCurrentBufferAsSnippet(title: "Empty Diff", tool: .diffInspector) == nil)

        vm.updateSecondaryInput("right-hand content", for: .diffInspector)
        let secondaryOnly = vm.saveCurrentBufferAsSnippet(title: "Right Only", tool: .diffInspector)
        #expect(secondaryOnly != nil)
        #expect(secondaryOnly?.secondaryInput == "right-hand content")
    }

    @Test("updateSnippet updates timestamp, normalizes fields, rejects blank title, and persists")
    func updateSnippetPersistsChanges() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.updateInput("{\"v\":1}", for: .json)
        let original = try #require(vm.saveCurrentBufferAsSnippet(title: "Original", tool: .json, tags: ["v1"]))

        var invalid = original
        invalid.title = "   "
        #expect(vm.updateSnippet(invalid) == nil)

        var edited = original
        edited.title = "  Updated Title  "
        edited.tags = ["v2", " V2 ", "release"]
        edited.notes = "Updated notes"
        let updated = try #require(vm.updateSnippet(edited))

        #expect(updated.title == "Updated Title")
        #expect(updated.tags == ["v2", "release"])
        #expect(updated.updatedAt >= original.createdAt)
        #expect(isolated.storage.loadSnippets().first?.title == "Updated Title")
    }

    @Test("filteredSnippets filters by tool and matches title, tool name, tags, notes, and input")
    func filteredSnippetsMatching() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("SELECT * FROM invoices;", for: .sqlAndText)
        _ = vm.saveCurrentBufferAsSnippet(
            title: "Billing Report",
            tool: .sqlAndText,
            tags: ["finance", "monthly"],
            notes: "Run on replica"
        )

        vm.updateInput("^[A-Z0-9._%+-]+@[A-Z0-9.-]+$", for: .regexLab)
        _ = vm.saveCurrentBufferAsSnippet(
            title: "Email Pattern",
            tool: .regexLab,
            tags: ["validation"],
            notes: "Case insensitive"
        )

        vm.snippetToolFilter = .regexLab
        #expect(vm.filteredSnippets.count == 1)
        #expect(vm.filteredSnippets.first?.title == "Email Pattern")

        vm.snippetToolFilter = nil
        vm.snippetSearchText = "FINANCE"
        #expect(vm.filteredSnippets.count == 1)
        #expect(vm.filteredSnippets.first?.title == "Billing Report")

        vm.snippetSearchText = "replica"
        #expect(vm.filteredSnippets.count == 1)
        #expect(vm.filteredSnippets.first?.title == "Billing Report")

        vm.snippetSearchText = "invoices"
        #expect(vm.filteredSnippets.count == 1)
        #expect(vm.filteredSnippets.first?.title == "Billing Report")

        vm.snippetSearchText = "Regex"
        #expect(vm.filteredSnippets.count == 1)
        #expect(vm.filteredSnippets.first?.title == "Email Pattern")
    }

    @Test("loadSnippet restores isolated buffer, clears stale output, preserves other tools, and sets status")
    func loadSnippetRestoresIsolatedBuffer() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("keep json", for: .json)
        vm.updateOutput("keep json output", for: .json)

        vm.updateOutput("stale url output", for: .url)

        let snippet = DevToolSnippet(
            title: "Staging Endpoint",
            tool: .url,
            input: "https://staging.example.com?debug=1",
            secondaryInput: "extra",
            options: ["encodePlus": "true"]
        )

        vm.loadSnippet(snippet)

        #expect(vm.selectedTool == .url)
        #expect(vm.buffer(for: .url).input == "https://staging.example.com?debug=1")
        #expect(vm.buffer(for: .url).secondaryInput == "extra")
        #expect(vm.buffer(for: .url).output.isEmpty)
        #expect(vm.buffer(for: .url).options == ["encodePlus": "true"])
        #expect(vm.lastStatusMessage == "Loaded snippet \"Staging Endpoint\"")

        #expect(vm.buffer(for: .json).input == "keep json")
        #expect(vm.buffer(for: .json).output == "keep json output")
    }

    @Test("deleteSnippet and deleteSnippets remove targeted snippets in memory and on disk")
    func deleteSnippetsSingleAndBatch() throws {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.updateInput("1", for: .json)
        let s1 = try #require(vm.saveCurrentBufferAsSnippet(title: "One", tool: .json))
        vm.updateInput("2", for: .json)
        let s2 = try #require(vm.saveCurrentBufferAsSnippet(title: "Two", tool: .json))
        vm.updateInput("3", for: .json)
        let s3 = try #require(vm.saveCurrentBufferAsSnippet(title: "Three", tool: .json))

        vm.deleteSnippet(s1)
        #expect(vm.snippets.map(\.id) == [s3.id, s2.id])

        vm.deleteSnippets(ids: [s2.id, s3.id])
        #expect(vm.snippets.isEmpty)
        #expect(isolated.storage.loadSnippets().isEmpty)
    }

    @Test("togglePin tracks isSelectedToolPinned and persists across restart")
    func pinnedToolsToggleAndPersistence() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm.selectTool(.numberBase)
        #expect(vm.isSelectedToolPinned == false)

        let pinnedNow = vm.togglePin()
        #expect(pinnedNow == true)
        #expect(vm.isSelectedToolPinned == true)
        #expect(vm.isToolPinned(.numberBase) == true)

        let reloaded = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        #expect(reloaded.isToolPinned(.numberBase) == true)
        #expect(reloaded.togglePin(for: .numberBase) == false)
        #expect(reloaded.pinnedTools.isEmpty)
    }

    @Test("movePinnedTool reorders valid indices, ignores out-of-bounds, and persists")
    func movePinnedToolValidAndInvalidIndices() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        _ = vm.togglePin(for: .json)
        _ = vm.togglePin(for: .base64)
        _ = vm.togglePin(for: .url)
        #expect(vm.pinnedTools == [.json, .base64, .url])

        // Out-of-bounds and no-op moves must not crash or alter order.
        vm.movePinnedTool(from: -1, to: 1)
        vm.movePinnedTool(from: 0, to: 99)
        vm.movePinnedTool(from: 1, to: 1)
        #expect(vm.pinnedTools == [.json, .base64, .url])

        // Forward move
        vm.movePinnedTool(from: 0, to: 2)
        #expect(vm.pinnedTools == [.base64, .url, .json])

        // Backward move
        vm.movePinnedTool(from: 2, to: 0)
        #expect(vm.pinnedTools == [.json, .base64, .url])

        vm.movePinnedTool(from: 2, to: 1)
        #expect(vm.pinnedTools == [.json, .url, .base64])

        let reloaded = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        #expect(reloaded.pinnedTools == [.json, .url, .base64])
    }

    @Test("Preference toggles persist cleanly across ViewModel restart")
    func preferenceTogglesPersistAcrossRestart() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        let vm1 = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        vm1.setHistoryPaused(true)
        vm1.setExcludeSensitiveToolsFromHistory(false)
        vm1.setSmartPasteAutoBannerEnabled(false)

        let vm2 = DeveloperToolsWorkspaceViewModel(storage: isolated.storage, persistsChanges: true)
        #expect(vm2.preferences.isHistoryPaused == true)
        #expect(vm2.preferences.excludeSensitiveToolsFromHistory == false)
        #expect(vm2.preferences.smartPasteAutoBannerEnabled == false)
    }

    @Test("Deallocated persisting ViewModel cleans up NotificationCenter observers safely")
    func deallocatedViewModelCleansUpObservers() {
        let isolated = IsolatedDevToolsStore()
        defer { isolated.cleanup() }

        var temporaryVM: DeveloperToolsWorkspaceViewModel? = DeveloperToolsWorkspaceViewModel(
            storage: isolated.storage,
            persistsChanges: true
        )
        _ = temporaryVM?.togglePin(for: .json)
        temporaryVM = nil

        // Subsequent posts after temporaryVM deallocation must not crash.
        let result = isolated.storage.appendHistoryEntry(
            DevToolHistoryEntry(tool: .json, input: "{\"afterDeinit\":true}")
        )
        #expect(result.didInsert == true)
        #expect(isolated.storage.loadHistory().count == 1)
    }
}
