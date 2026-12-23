//
//  QRStylePresetTests.swift
//  PocketKitTests
//

import XCTest
import SwiftUI
import AppKit
@testable import PocketKitCore

final class QRStylePresetTests: XCTestCase {

    // MARK: - Helpers

    private func makeIsolatedTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKit-QRStylePresetTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSolidLogoImage(width: Int = 48, height: Int = 48, color: NSColor = .systemIndigo) -> NSImage {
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

    private func assertColorEqual(
        _ lhs: QRColorRGBA,
        _ rhs: QRColorRGBA,
        accuracy: Double = 0.001,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(lhs.red, rhs.red, accuracy: accuracy, "red mismatch", file: file, line: line)
        XCTAssertEqual(lhs.green, rhs.green, accuracy: accuracy, "green mismatch", file: file, line: line)
        XCTAssertEqual(lhs.blue, rhs.blue, accuracy: accuracy, "blue mismatch", file: file, line: line)
        XCTAssertEqual(lhs.alpha, rhs.alpha, accuracy: accuracy, "alpha mismatch", file: file, line: line)
    }

    // MARK: - 1. Save, Reload & Rename Persistence Round-Trip

    @MainActor
    func testSaveAndReloadCustomPresetRestoresMetadataAndSnapshot() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)
        let vm = QRCodeViewModel(presetStore: store)
        XCTAssertTrue(vm.customPresets.isEmpty)

        // Configure distinctive visual, center symbol, and caption styling
        vm.foregroundColor = Color(.sRGB, red: 0.12, green: 0.28, blue: 0.52, opacity: 1.0)
        vm.backgroundColor = Color(.sRGB, red: 0.96, green: 0.97, blue: 0.99, opacity: 1.0)
        vm.isTransparentBackground = true
        vm.useGradient = true
        vm.gradientEndColor = Color(.sRGB, red: 0.78, green: 0.22, blue: 0.45, opacity: 1.0)
        vm.gradientDirection = .horizontal
        vm.moduleStyle = .rounded
        vm.finderEyeStyle = .soft
        vm.margin = 4
        vm.centerMarkType = .symbol
        vm.centerSymbolPreset = .spark
        vm.centerBackingShape = .circle
        vm.centerScale = 0.23
        vm.captionPosition = .top
        vm.captionFontStyle = .sfRounded
        vm.captionWeight = .bold
        vm.captionSize = 0.068
        vm.useCustomCaptionColor = true
        vm.captionColor = Color(.sRGB, red: 0.20, green: 0.10, blue: 0.40, opacity: 1.0)

        // Blank/whitespace preset names must be ignored
        vm.saveCurrentStyleAsPreset(name: "   \n\t ", includeCenterMark: true)
        XCTAssertTrue(vm.customPresets.isEmpty)

        vm.saveCurrentStyleAsPreset(name: "  Brand Dark  ", includeCenterMark: true)
        XCTAssertEqual(vm.customPresets.count, 1)
        let saved = try XCTUnwrap(vm.customPresets.first)
        XCTAssertEqual(saved.name, "Brand Dark")
        XCTAssertTrue(saved.includesCenterMark)
        XCTAssertEqual(saved.schemaVersion, QRStylePreset.currentSchemaVersion)
        XCTAssertEqual(vm.latestFeedback?.message, "Saved Preset \"Brand Dark\"")

        // Reload using a completely fresh store & view model pointing to the same temp folder
        let freshStore = QRStylePresetStore(baseDirectoryURL: tempDir)
        let reloadedPresets = freshStore.loadPresets()
        XCTAssertEqual(reloadedPresets.count, 1)
        let reloaded = try XCTUnwrap(reloadedPresets.first)

        XCTAssertEqual(reloaded.id, saved.id)
        XCTAssertEqual(reloaded.name, "Brand Dark")
        XCTAssertEqual(reloaded.includesCenterMark, true)
        XCTAssertEqual(reloaded.snapshot, saved.snapshot)

        let freshVM = QRCodeViewModel(presetStore: freshStore)
        XCTAssertEqual(freshVM.customPresets, reloadedPresets)

        // Rename persists cleanly and ignores whitespace-only names
        freshVM.renameCustomPreset(id: saved.id, newName: "   ")
        XCTAssertEqual(freshVM.customPresets.first?.name, "Brand Dark")

        freshVM.renameCustomPreset(id: saved.id, newName: "  Brand Midnight  ")
        XCTAssertEqual(freshVM.customPresets.first?.name, "Brand Midnight")
        XCTAssertEqual(freshStore.loadPresets().first?.name, "Brand Midnight")
    }

    // MARK: - 2. External Logo PNG Storage, Reload & Deletion Cleanup

    @MainActor
    func testSavePresetWithCustomLogoStoresExternalPNGAndDeletesOnRemoval() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)
        let vm = QRCodeViewModel(presetStore: store)

        let logoImage = makeSolidLogoImage(width: 48, height: 48, color: .systemTeal)
        vm.logo = logoImage
        vm.centerBackingShape = .circle
        vm.centerScale = 0.24
        vm.centerImageFitMode = .fill

        vm.saveCurrentStyleAsPreset(name: "Logo Brand", includeCenterMark: true)
        let savedPreset = try XCTUnwrap(vm.customPresets.first)
        XCTAssertTrue(savedPreset.includesCenterMark)
        XCTAssertEqual(savedPreset.snapshot.centerMark.type, .image)
        XCTAssertTrue(savedPreset.hasIncludedCenterMarkIndicator)

        let assetID = try XCTUnwrap(savedPreset.snapshot.centerMark.logoAssetID)
        let logoFileURL = try XCTUnwrap(store.logoFileURL(for: assetID))
        XCTAssertTrue(FileManager.default.fileExists(atPath: logoFileURL.path))

        // Verify disk file is a real PNG (PNG magic signature: 89 50 4E 47)
        let pngBytes = try Data(contentsOf: logoFileURL)
        XCTAssertGreaterThan(pngBytes.count, 16)
        XCTAssertEqual(Array(pngBytes.prefix(4)), [0x89, 0x50, 0x4E, 0x47])

        // Verify presets.json stores only the external assetID and never Base64 image data
        let jsonString = try String(contentsOf: store.presetsFileURL, encoding: .utf8)
        XCTAssertTrue(jsonString.contains(assetID))
        XCTAssertFalse(jsonString.contains("data:image"))

        // Apply on a clean view model with no logo loaded
        let cleanVM = QRCodeViewModel(presetStore: QRStylePresetStore(baseDirectoryURL: tempDir))
        XCTAssertNil(cleanVM.activeCenterImage)
        XCTAssertEqual(cleanVM.centerMarkType, .none)

        let loadedPreset = try XCTUnwrap(cleanVM.customPresets.first)
        cleanVM.applyCustomPreset(loadedPreset)

        XCTAssertEqual(cleanVM.centerMarkType, .image)
        XCTAssertEqual(cleanVM.centerBackingShape, .circle)
        XCTAssertEqual(cleanVM.centerScale, 0.24, accuracy: 0.0001)
        XCTAssertEqual(cleanVM.centerImageFitMode, .fill)

        let restoredImage = try XCTUnwrap(cleanVM.activeCenterImage)
        let restoredCGImage = try XCTUnwrap(
            restoredImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        )
        XCTAssertEqual(restoredCGImage.width, 48)
        XCTAssertEqual(restoredCGImage.height, 48)

        // Path traversal identifiers must be rejected safely
        XCTAssertNil(store.loadLogoImage(assetID: "../\(assetID)"))
        XCTAssertNil(store.logoFileURL(for: "nested/path"))
        XCTAssertNil(store.logoFileURL(for: "..\\evil"))

        // Deleting preset removes the PNG asset from PresetLogos/
        cleanVM.deleteCustomPreset(id: loadedPreset.id)
        XCTAssertTrue(cleanVM.customPresets.isEmpty)
        XCTAssertEqual(cleanVM.latestFeedback?.message, "Deleted Preset")
        XCTAssertFalse(FileManager.default.fileExists(atPath: logoFileURL.path))
        XCTAssertTrue(store.loadPresets().isEmpty)
    }

    @MainActor
    func testDeletingPresetPreservesLogoPNGWhileSharedByAnotherPreset() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)
        let sharedAssetID = try XCTUnwrap(store.saveLogoImage(makeSolidLogoImage()))
        let logoURL = try XCTUnwrap(store.logoFileURL(for: sharedAssetID))

        let snapshot = QRDesignSnapshot(
            centerMark: QRCenterMarkStyleSnapshot(type: .image, logoAssetID: sharedAssetID)
        )
        let presetA = QRStylePreset(name: "Preset A", includesCenterMark: true, snapshot: snapshot)
        let presetB = QRStylePreset(name: "Preset B", includesCenterMark: true, snapshot: snapshot)
        try store.savePresets([presetA, presetB])

        let vm = QRCodeViewModel(presetStore: store)
        XCTAssertEqual(vm.customPresets.count, 2)

        vm.deleteCustomPreset(id: presetA.id)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: logoURL.path),
            "Shared logo PNG must stay on disk while another preset still references it"
        )

        vm.deleteCustomPreset(id: presetB.id)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: logoURL.path),
            "Logo PNG must be deleted once the last referencing preset is removed"
        )
    }

    // MARK: - 3. Apply Preset With includeCenterMark == false Preserves Center Mark, Caption & Payload

    @MainActor
    func testApplyPresetWithoutCenterMarkPreservesCenterMarkCaptionTextAndPayload() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)
        let authorVM = QRCodeViewModel(presetStore: store)
        authorVM.foregroundColor = Color(.sRGB, red: 0.08, green: 0.42, blue: 0.24, opacity: 1.0)
        authorVM.backgroundColor = Color(.sRGB, red: 0.95, green: 0.99, blue: 0.96, opacity: 1.0)
        authorVM.useGradient = true
        authorVM.gradientEndColor = Color(.sRGB, red: 0.10, green: 0.25, blue: 0.55, opacity: 1.0)
        authorVM.gradientDirection = .vertical
        authorVM.moduleStyle = .dots
        authorVM.finderEyeStyle = .circle
        authorVM.margin = 5
        authorVM.captionPosition = .top
        authorVM.captionFontStyle = .sfMono
        authorVM.captionWeight = .bold
        authorVM.captionSize = 0.072
        authorVM.useCustomCaptionColor = true
        authorVM.captionColor = Color(.sRGB, red: 0.40, green: 0.10, blue: 0.20, opacity: 1.0)
        authorVM.centerMarkType = .symbol
        authorVM.centerSymbolPreset = .star

        authorVM.saveCurrentStyleAsPreset(name: "Colors & Shapes Only", includeCenterMark: false)
        let preset = try XCTUnwrap(authorVM.customPresets.first)
        XCTAssertFalse(preset.includesCenterMark)
        XCTAssertFalse(preset.hasIncludedCenterMarkIndicator)

        // Prepare a target VM with custom payload, caption text, and custom center logo
        let targetVM = QRCodeViewModel(presetStore: store)
        let existingLogo = makeSolidLogoImage(width: 36, height: 36, color: .systemOrange)
        targetVM.selectedType = .urlText
        targetVM.inputText = "https://pocketkit.app/preserve-me"
        targetVM.captionText = "Scan for Wi-Fi"
        targetVM.logo = existingLogo
        targetVM.centerBackingShape = .roundedSquare
        targetVM.centerScale = 0.21
        targetVM.centerImageFitMode = .fit

        targetVM.applyCustomPreset(preset)

        // Visual styling and caption visual style must update
        assertColorEqual(
            QRColorRGBA(color: targetVM.foregroundColor),
            QRColorRGBA(red: 0.08, green: 0.42, blue: 0.24, alpha: 1.0)
        )
        XCTAssertTrue(targetVM.useGradient)
        XCTAssertEqual(targetVM.gradientDirection, .vertical)
        XCTAssertEqual(targetVM.moduleStyle, .dots)
        XCTAssertEqual(targetVM.finderEyeStyle, .circle)
        XCTAssertEqual(targetVM.margin, 5)
        XCTAssertEqual(targetVM.captionPosition, .top)
        XCTAssertEqual(targetVM.captionFontStyle, .sfMono)
        XCTAssertEqual(targetVM.captionWeight, .bold)
        XCTAssertEqual(targetVM.captionSize, 0.072, accuracy: 0.0001)
        XCTAssertTrue(targetVM.useCustomCaptionColor)

        // User payload, caption text, and active center mark must stay untouched
        XCTAssertEqual(targetVM.inputText, "https://pocketkit.app/preserve-me")
        XCTAssertEqual(targetVM.captionText, "Scan for Wi-Fi")
        XCTAssertEqual(targetVM.centerMarkType, .image)
        XCTAssertTrue(targetVM.activeCenterImage === existingLogo)
        XCTAssertEqual(targetVM.centerBackingShape, .roundedSquare)
        XCTAssertEqual(targetVM.centerScale, 0.21, accuracy: 0.0001)
        XCTAssertEqual(targetVM.centerImageFitMode, .fit)
    }

    // MARK: - 4. Step 2 Undo / Redo Integration

    @MainActor
    func testApplyCustomPresetIntegratesWithUndoAndRedo() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)

        // Author a bold preset
        let presetSnapshot = QRDesignSnapshot(
            foregroundColor: QRColorRGBA(red: 0.05, green: 0.35, blue: 0.45, alpha: 1.0),
            backgroundColor: QRColorRGBA(red: 0.94, green: 0.98, blue: 0.99, alpha: 1.0),
            useGradient: true,
            gradientEndColor: QRColorRGBA(red: 0.15, green: 0.18, blue: 0.62, alpha: 1.0),
            gradientDirection: .diagonal,
            moduleStyle: .rounded,
            finderEyeStyle: .soft,
            margin: 5.0
        )
        let customPreset = QRStylePreset(
            name: "Ocean Breeze",
            includesCenterMark: false,
            snapshot: presetSnapshot
        )
        try store.savePresets([customPreset])

        let vm = QRCodeViewModel(presetStore: store)
        let originalForeground = QRColorRGBA(color: vm.foregroundColor)
        XCTAssertEqual(vm.moduleStyle, .sharp)
        XCTAssertEqual(vm.finderEyeStyle, .square)
        XCTAssertFalse(vm.useGradient)
        XCTAssertEqual(vm.margin, 2.0)
        XCTAssertFalse(vm.canUndoStyle)

        vm.applyCustomPreset(customPreset)

        XCTAssertEqual(vm.moduleStyle, .rounded)
        XCTAssertEqual(vm.finderEyeStyle, .soft)
        XCTAssertTrue(vm.useGradient)
        XCTAssertEqual(vm.margin, 5)
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), presetSnapshot.foregroundColor)
        XCTAssertTrue(vm.canUndoStyle)
        XCTAssertFalse(vm.canRedoStyle)
        XCTAssertEqual(vm.undoActionName, "Apply Preset Ocean Breeze")
        XCTAssertEqual(vm.latestFeedback?.message, "Applied \"Ocean Breeze\"")

        // Undo must immediately revert to pre-preset colors & shapes
        vm.undoStyle()
        XCTAssertEqual(vm.moduleStyle, .sharp)
        XCTAssertEqual(vm.finderEyeStyle, .square)
        XCTAssertFalse(vm.useGradient)
        XCTAssertEqual(vm.margin, 2.0)
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), originalForeground)
        XCTAssertFalse(vm.canUndoStyle)
        XCTAssertTrue(vm.canRedoStyle)
        XCTAssertEqual(vm.redoActionName, "Apply Preset Ocean Breeze")

        // Redo must re-apply the preset cleanly
        vm.redoStyle()
        XCTAssertEqual(vm.moduleStyle, .rounded)
        XCTAssertEqual(vm.finderEyeStyle, .soft)
        XCTAssertTrue(vm.useGradient)
        XCTAssertEqual(vm.margin, 5)
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), presetSnapshot.foregroundColor)
        XCTAssertTrue(vm.canUndoStyle)
        XCTAssertFalse(vm.canRedoStyle)
    }

    // MARK: - 5. Corrupt & Partial Legacy JSON Resilience

    @MainActor
    func testCorruptPresetsJSONAndPartialLegacyJSONFailGracefully() throws {
        let tempDir = try makeIsolatedTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)

        // Missing file returns empty list cleanly
        XCTAssertEqual(store.loadPresets(), [])

        // Corrupt JSON fails gracefully without throwing or crashing
        try Data("{corrupt json ::: [".utf8).write(to: store.presetsFileURL, options: .atomic)
        XCTAssertEqual(store.loadPresets(), [])

        let vmFromCorrupt = QRCodeViewModel(presetStore: store)
        XCTAssertTrue(vmFromCorrupt.customPresets.isEmpty)

        // Partial legacy JSON entries decode with safe forward-compatible defaults
        let partialLegacyJSON = """
        [
          { "name": "Legacy Minimal" },
          { "schemaVersion": 0, "name": "   ", "snapshot": { "moduleStyle": "UnknownFutureShape" } }
        ]
        """
        try Data(partialLegacyJSON.utf8).write(to: store.presetsFileURL, options: .atomic)

        let decodedPresets = store.loadPresets()
        XCTAssertEqual(decodedPresets.count, 2)

        XCTAssertEqual(decodedPresets[0].schemaVersion, QRStylePreset.currentSchemaVersion)
        XCTAssertEqual(decodedPresets[0].name, "Legacy Minimal")
        XCTAssertFalse(decodedPresets[0].includesCenterMark)
        XCTAssertEqual(decodedPresets[0].snapshot, QRDesignSnapshot.default)

        XCTAssertEqual(decodedPresets[1].schemaVersion, QRStylePreset.currentSchemaVersion)
        XCTAssertEqual(decodedPresets[1].name, QRStylePreset.fallbackPresetName)
        XCTAssertFalse(decodedPresets[1].includesCenterMark)
        XCTAssertEqual(decodedPresets[1].snapshot.moduleStyle, .sharp)
    }
}
