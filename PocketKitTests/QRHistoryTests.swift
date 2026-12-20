//
//  QRHistoryTests.swift
//  PocketKitTests
//

import XCTest
import SwiftUI
import AppKit
@testable import PocketKitCore

final class QRHistoryTests: XCTestCase {

    // MARK: - Helpers

    private func makeIsolatedTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKit-QRHistoryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeIsolatedUserDefaults() throws -> (suiteName: String, defaults: UserDefaults) {
        let suiteName = "PocketKit.QRHistoryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (suiteName, defaults)
    }

    private func makeSolidLogoImage(
        width: Int = 36,
        height: Int = 36,
        color: NSColor = .systemIndigo
    ) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 32
        )!
        for y in 0..<height {
            for x in 0..<width {
                rep.setColor(color, atX: x, y: y)
            }
        }
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    private func listPNGFiles(in directory: URL) -> [URL] {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return contents.filter { $0.pathExtension.caseInsensitiveCompare("png") == .orderedSame }
    }

    // MARK: - 1. URL/Text Persistence Round-Trip, Deduplication & Forward Compatibility

    @MainActor
    func testRecordAndReloadURLTextHistoryPersistsIdentically() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (suiteName, defaults) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let presetStore = QRStylePresetStore(baseDirectoryURL: tempDir.appendingPathComponent("Presets", isDirectory: true))
        let historyStore = QRHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true))

        let vm = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )
        XCTAssertTrue(vm.historyEntries.isEmpty)

        vm.selectedType = .urlText
        vm.inputText = "https://pocketkit.app/docs"
        vm.captionText = "PocketKit Docs"
        vm.foregroundColor = Color(.sRGB, red: 0.12, green: 0.25, blue: 0.48, opacity: 1.0)
        vm.moduleStyle = .rounded
        vm.finderEyeStyle = .soft
        vm.margin = 3

        vm.recordCurrentQRInHistory()
        XCTAssertEqual(vm.historyEntries.count, 1)

        let saved = try XCTUnwrap(vm.historyEntries.first)
        XCTAssertEqual(saved.schemaVersion, QRHistoryEntry.currentSchemaVersion)
        XCTAssertEqual(saved.payload, .urlOrText(content: "https://pocketkit.app/docs"))
        XCTAssertEqual(saved.captionText, "PocketKit Docs")
        XCTAssertEqual(saved.designSnapshot.moduleStyle, .rounded)
        XCTAssertEqual(saved.designSnapshot.finderEyeStyle, .soft)
        XCTAssertEqual(saved.displayTitle, "https://pocketkit.app/docs")
        XCTAssertEqual(saved.displaySubtitle, "URL • PocketKit Docs")
        XCTAssertEqual(saved.modeSymbolName, "link")
        XCTAssertFalse(saved.isWiFiPasswordRedacted)

        // Smart deduplication: recording the exact same QR again keeps count at 1
        vm.recordCurrentQRInHistory()
        XCTAssertEqual(vm.historyEntries.count, 1)

        // Reload via a completely fresh store & view model
        let freshStore = QRHistoryStore(baseDirectoryURL: historyStore.baseDirectoryURL)
        let reloadedEntries = freshStore.loadEntries()
        XCTAssertEqual(reloadedEntries.count, 1)
        let reloaded = try XCTUnwrap(reloadedEntries.first)
        XCTAssertEqual(reloaded, vm.historyEntries.first)

        let freshVM = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: freshStore,
            userDefaults: defaults
        )
        XCTAssertEqual(freshVM.historyEntries, reloadedEntries)

        // Forward-compatible decoding with sparse JSON & corrupt file fallback
        let sparseJSON = Data(#"[{"payload":{"kind":"urlOrText","content":"hello"}}]"#.utf8)
        let decodedSparse = try JSONDecoder().decode([QRHistoryEntry].self, from: sparseJSON)
        XCTAssertEqual(decodedSparse.count, 1)
        XCTAssertEqual(decodedSparse.first?.schemaVersion, QRHistoryEntry.currentSchemaVersion)
        XCTAssertEqual(decodedSparse.first?.payload, .urlOrText(content: "hello"))
        XCTAssertEqual(decodedSparse.first?.captionText, "")
        XCTAssertEqual(decodedSparse.first?.designSnapshot, .default)

        try Data("not valid json {{{".utf8).write(to: historyStore.historyFileURL, options: .atomic)
        XCTAssertTrue(freshStore.loadEntries().isEmpty)
    }

    // MARK: - 2. Strict Option-A Wi-Fi Password Privacy Guarantee

    @MainActor
    func testWiFiPasswordIsNeverPersistedAndAlwaysClearedOnRestore() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (suiteName, defaults) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let presetStore = QRStylePresetStore(baseDirectoryURL: tempDir.appendingPathComponent("Presets", isDirectory: true))
        let historyStore = QRHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true))

        let vm = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )

        vm.selectedType = .wifi
        vm.wifiSSID = "HomeNet"
        vm.wifiPassword = "TopSecretPass99!"
        vm.wifiEncryption = "WPA/WPA2"
        vm.wifiIsHidden = true

        vm.recordCurrentQRInHistory()
        XCTAssertEqual(vm.historyEntries.count, 1)

        let saved = try XCTUnwrap(vm.historyEntries.first)
        XCTAssertEqual(saved.payload, .wifi(ssid: "HomeNet", encryption: "WPA/WPA2", isHidden: true))
        XCTAssertTrue(saved.isWiFiPasswordRedacted)
        XCTAssertEqual(saved.displayTitle, "HomeNet")
        XCTAssertTrue(saved.displaySubtitle.contains("Password not stored"))
        XCTAssertEqual(saved.modeSymbolName, "wifi")

        // Inspect raw history.json on disk: SSID must be present, password MUST NOT exist anywhere
        let rawJSON = try String(contentsOf: historyStore.historyFileURL, encoding: .utf8)
        XCTAssertTrue(rawJSON.contains("HomeNet"))
        XCTAssertFalse(
            rawJSON.contains("TopSecretPass99!"),
            "Wi-Fi password must NEVER be serialized to history.json"
        )
        XCTAssertFalse(
            rawJSON.localizedCaseInsensitiveContains("\"password\""),
            "history.json must not contain any password key"
        )

        // Mutate active Wi-Fi state to a different network with a sensitive password
        vm.wifiSSID = "OfficeGuest"
        vm.wifiPassword = "AnotherNetworkPassword!"
        vm.wifiEncryption = "WPA3"
        vm.wifiIsHidden = false

        // Restoring HomeNet must restore SSID/encryption/hidden and explicitly clear password to ""
        vm.restoreHistoryEntry(saved)
        XCTAssertEqual(vm.selectedType, .wifi)
        XCTAssertEqual(vm.wifiSSID, "HomeNet")
        XCTAssertEqual(
            vm.wifiPassword,
            "",
            "Restoring a Wi-Fi history entry must clear wifiPassword so another network's password never leaks"
        )
        XCTAssertEqual(vm.wifiEncryption, "WPA/WPA2")
        XCTAssertTrue(vm.wifiIsHidden)
        XCTAssertEqual(
            vm.latestFeedback?.message,
            "Restored Wi-Fi QR — re-enter password for privacy"
        )
    }

    // MARK: - 3. 30-Item Cap & External Logo PNG Eviction Cleanup

    @MainActor
    func testHistoryCapsAt30EntriesAndPrunesEvictedLogoPNGs() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (suiteName, defaults) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let presetStore = QRStylePresetStore(baseDirectoryURL: tempDir.appendingPathComponent("Presets", isDirectory: true))
        let historyStore = QRHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true))

        let vm = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )

        var recordedAssetIDsByIndex: [Int: String] = [:]

        for index in 1...35 {
            vm.selectedType = .urlText
            vm.inputText = "https://pocketkit.app/item-\(index)"
            let color = NSColor(
                srgbRed: CGFloat(index) / 40.0,
                green: 0.3,
                blue: 1.0 - (CGFloat(index) / 40.0),
                alpha: 1.0
            )
            vm.logo = makeSolidLogoImage(width: 24, height: 24, color: color)
            vm.recordCurrentQRInHistory()

            let newest = try XCTUnwrap(vm.historyEntries.first)
            let assetID = try XCTUnwrap(newest.designSnapshot.centerMark.logoAssetID)
            recordedAssetIDsByIndex[index] = assetID
        }

        // Strict 30-entry cap (newest item-35 at index 0, oldest retained item-6 at index 29)
        XCTAssertEqual(vm.historyEntries.count, QRHistoryStore.maxEntries)
        XCTAssertEqual(vm.historyEntries.first?.payload, .urlOrText(content: "https://pocketkit.app/item-35"))
        XCTAssertEqual(vm.historyEntries.last?.payload, .urlOrText(content: "https://pocketkit.app/item-6"))

        // Oldest 5 entries (1...5) must be dropped AND their logo PNGs removed from HistoryLogos/
        for evictedIndex in 1...5 {
            let evictedAssetID = try XCTUnwrap(recordedAssetIDsByIndex[evictedIndex])
            let evictedURL = try XCTUnwrap(historyStore.logoFileURL(for: evictedAssetID))
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: evictedURL.path),
                "Evicted entry #\(evictedIndex) logo PNG should be pruned from HistoryLogos/"
            )
        }

        // Active 30 entries must retain their PNGs on disk, with zero extra orphans
        let remainingPNGs = listPNGFiles(in: historyStore.logosDirectoryURL)
        XCTAssertEqual(remainingPNGs.count, QRHistoryStore.maxEntries)

        for retainedIndex in 6...35 {
            let retainedAssetID = try XCTUnwrap(recordedAssetIDsByIndex[retainedIndex])
            let retainedURL = try XCTUnwrap(historyStore.logoFileURL(for: retainedAssetID))
            XCTAssertTrue(FileManager.default.fileExists(atPath: retainedURL.path))
        }

        // Verify history.json never embeds Base64 image data
        let rawJSON = try String(contentsOf: historyStore.historyFileURL, encoding: .utf8)
        XCTAssertFalse(rawJSON.contains("data:image"))

        // Verify path-traversal identifiers are rejected cleanly
        XCTAssertNil(historyStore.logoFileURL(for: "../escape"))
        XCTAssertNil(historyStore.logoFileURL(for: "nested/path"))
        XCTAssertNil(historyStore.logoFileURL(for: "..\\evil"))
        XCTAssertNil(historyStore.loadLogoImage(assetID: "../escape"))

        // Single delete removes both the entry and its logo PNG
        let entryToDelete = try XCTUnwrap(vm.historyEntries.first)
        let deletedAssetID = try XCTUnwrap(entryToDelete.designSnapshot.centerMark.logoAssetID)
        let deletedLogoURL = try XCTUnwrap(historyStore.logoFileURL(for: deletedAssetID))

        vm.deleteHistoryEntry(id: entryToDelete.id)
        XCTAssertEqual(vm.historyEntries.count, 29)
        XCTAssertFalse(FileManager.default.fileExists(atPath: deletedLogoURL.path))
        XCTAssertEqual(listPNGFiles(in: historyStore.logosDirectoryURL).count, 29)
    }

    // MARK: - 4. Disable History Switch

    @MainActor
    func testDisableHistorySwitchPreventsAutoRecordingAndPersistsPreference() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (suiteName, defaults) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let presetStore = QRStylePresetStore(baseDirectoryURL: tempDir.appendingPathComponent("Presets", isDirectory: true))
        let historyStore = QRHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true))

        let vm = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )
        XCTAssertTrue(vm.isHistoryEnabled)

        vm.isHistoryEnabled = false
        vm.selectedType = .urlText
        vm.inputText = "https://pocketkit.app/private-session"
        vm.recordCurrentQRInHistory()

        XCTAssertTrue(
            vm.historyEntries.isEmpty,
            "Auto-recording must do nothing when isHistoryEnabled is false"
        )

        // Preference must persist across a fresh ViewModel using the same UserDefaults
        let reloadedVM = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )
        XCTAssertFalse(reloadedVM.isHistoryEnabled)

        // Manual "Save Current" (force: true) still allows explicit opt-in saving
        reloadedVM.selectedType = .urlText
        reloadedVM.inputText = "https://pocketkit.app/explicit-save"
        reloadedVM.recordCurrentQRInHistory(force: true)
        XCTAssertEqual(reloadedVM.historyEntries.count, 1)
        XCTAssertEqual(reloadedVM.latestFeedback?.message, "Saved QR to History")
    }

    // MARK: - 5. Step 2 Undo Integration & Clear All History Cleanup

    @MainActor
    func testRestoreHistoryIntegratesWithStep2UndoAndClearAllRemovesAllLogos() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (suiteName, defaults) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let presetStore = QRStylePresetStore(baseDirectoryURL: tempDir.appendingPathComponent("Presets", isDirectory: true))
        let historyStore = QRHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true))

        let vm = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )

        // Author a distinctively styled Contact QR with custom logo and caption
        vm.selectedType = .vcard
        vm.contactName = "Ada Lovelace"
        vm.contactOrganization = "Analytical Engine Labs"
        vm.contactTitle = "Lead Mathematician"
        vm.contactPhone = "+1-555-0199"
        vm.contactEmail = "ada@example.com"
        vm.contactWebsite = "https://example.com/ada"
        vm.contactAddress = "London"
        vm.captionText = "Connect with Ada"
        vm.moduleStyle = .dots
        vm.finderEyeStyle = .circle
        vm.margin = 4
        vm.foregroundColor = Color(.sRGB, red: 0.10, green: 0.35, blue: 0.20, opacity: 1.0)
        vm.logo = makeSolidLogoImage(width: 40, height: 40, color: .systemTeal)

        vm.recordCurrentQRInHistory()
        let savedContactEntry = try XCTUnwrap(vm.historyEntries.first)
        XCTAssertEqual(savedContactEntry.displayTitle, "Ada Lovelace")
        XCTAssertEqual(savedContactEntry.modeSymbolName, "person.crop.rectangle")
        XCTAssertEqual(listPNGFiles(in: historyStore.logosDirectoryURL).count, 1)

        // Reset VM to clean URL/default visual styling and clear undo stack
        let cleanVM = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            userDefaults: defaults
        )
        cleanVM.selectedType = .urlText
        cleanVM.inputText = "https://apple.com"
        cleanVM.moduleStyle = .sharp
        cleanVM.finderEyeStyle = .square
        cleanVM.margin = 2
        cleanVM.isHistoryPopoverPresented = true
        XCTAssertFalse(cleanVM.canUndoStyle)

        // Restore saved Contact history entry
        let entryToRestore = try XCTUnwrap(cleanVM.historyEntries.first)
        cleanVM.restoreHistoryEntry(entryToRestore)

        XCTAssertFalse(cleanVM.isHistoryPopoverPresented)
        XCTAssertEqual(cleanVM.selectedType, .vcard)
        XCTAssertEqual(cleanVM.contactName, "Ada Lovelace")
        XCTAssertEqual(cleanVM.contactOrganization, "Analytical Engine Labs")
        XCTAssertEqual(cleanVM.contactEmail, "ada@example.com")
        XCTAssertEqual(cleanVM.captionText, "Connect with Ada")
        XCTAssertEqual(cleanVM.moduleStyle, .dots)
        XCTAssertEqual(cleanVM.finderEyeStyle, .circle)
        XCTAssertEqual(cleanVM.margin, 4)
        XCTAssertEqual(cleanVM.centerMarkType, .image)
        XCTAssertNotNil(cleanVM.activeCenterImage)
        XCTAssertEqual(cleanVM.latestFeedback?.message, "Restored QR from History")

        // Step 2 Undo integration: ⌘Z reverts the visual design snapshot cleanly
        XCTAssertTrue(cleanVM.canUndoStyle)
        XCTAssertEqual(cleanVM.undoActionName, "Restore History")

        cleanVM.undoStyle()
        XCTAssertEqual(cleanVM.moduleStyle, .sharp)
        XCTAssertEqual(cleanVM.finderEyeStyle, .square)
        XCTAssertEqual(cleanVM.margin, 2)
        XCTAssertTrue(cleanVM.canRedoStyle)

        cleanVM.redoStyle()
        XCTAssertEqual(cleanVM.moduleStyle, .dots)
        XCTAssertEqual(cleanVM.finderEyeStyle, .circle)
        XCTAssertEqual(cleanVM.margin, 4)

        // Clear all history empties entries on disk AND removes all logo PNGs
        cleanVM.clearAllHistory()
        XCTAssertTrue(cleanVM.historyEntries.isEmpty)
        XCTAssertTrue(historyStore.loadEntries().isEmpty)
        XCTAssertTrue(listPNGFiles(in: historyStore.logosDirectoryURL).isEmpty)
        XCTAssertEqual(cleanVM.latestFeedback?.message, "Cleared QR History")
    }
}
