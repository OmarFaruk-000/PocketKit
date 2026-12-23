//
//  QRDesignSnapshotTests.swift
//  PocketKitTests
//

import XCTest
import SwiftUI
import AppKit
@testable import PocketKitCore

final class QRDesignSnapshotTests: XCTestCase {

    // MARK: - Helpers

    private func makeSolidLogoImage(width: Int = 40, height: Int = 40, color: NSColor = .systemBlue) -> NSImage {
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
        accuracy: Double = 0.0005,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(lhs.red, rhs.red, accuracy: accuracy, "red mismatch", file: file, line: line)
        XCTAssertEqual(lhs.green, rhs.green, accuracy: accuracy, "green mismatch", file: file, line: line)
        XCTAssertEqual(lhs.blue, rhs.blue, accuracy: accuracy, "blue mismatch", file: file, line: line)
        XCTAssertEqual(lhs.alpha, rhs.alpha, accuracy: accuracy, "alpha mismatch", file: file, line: line)
    }

    // MARK: - 1. Full JSON Encode/Decode Round-Trip

    func testFullSnapshotJSONRoundTrip() throws {
        let assetID = "9B1DEB4D-3B7D-4BAD-9BDD-2B0D7B3DCB6D"
        let original = QRDesignSnapshot(
            schemaVersion: QRDesignSnapshot.currentSchemaVersion,
            foregroundColor: QRColorRGBA(red: 0.12, green: 0.24, blue: 0.48, alpha: 1.0),
            backgroundColor: QRColorRGBA(red: 0.96, green: 0.97, blue: 0.99, alpha: 0.95),
            isTransparentBackground: true,
            useGradient: true,
            gradientEndColor: QRColorRGBA(red: 0.82, green: 0.18, blue: 0.42, alpha: 1.0),
            gradientDirection: .horizontal,
            moduleStyle: .dots,
            finderEyeStyle: .circle,
            correctionLevel: .quartile,
            outputDimension: 2048.0,
            margin: 4.0,
            centerMark: QRCenterMarkStyleSnapshot(
                type: .image,
                symbolName: QRCenterSymbolPreset.spark.rawValue,
                symbolColor: QRColorRGBA(red: 0.25, green: 0.50, blue: 0.75, alpha: 1.0),
                backingShape: .circle,
                scale: 0.24,
                autoBoostErrorCorrection: false,
                centerImageFitMode: .fill,
                logoAssetID: assetID
            ),
            captionStyle: QRCaptionStyleSnapshot(
                position: .top,
                fontStyle: .sfMono,
                weight: .bold,
                size: 0.072,
                useCustomColor: true,
                customColor: QRColorRGBA(red: 0.30, green: 0.10, blue: 0.60, alpha: 0.85)
            )
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(original)
        let jsonString = try XCTUnwrap(String(data: data, encoding: .utf8))

        // Must persist only the external UUID reference, never embedded Base64 image data.
        XCTAssertTrue(jsonString.contains(assetID))
        XCTAssertFalse(jsonString.contains("data:image"))

        let decoded = try JSONDecoder().decode(QRDesignSnapshot.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.centerMark.logoAssetID, assetID)
        XCTAssertEqual(decoded.captionStyle.position, .top)
        XCTAssertEqual(decoded.captionStyle.fontStyle, .sfMono)
        XCTAssertEqual(decoded.captionStyle.weight, .bold)
        XCTAssertEqual(decoded.captionStyle.size, 0.072, accuracy: 0.0001)
        XCTAssertTrue(decoded.captionStyle.useCustomColor)
    }

    // MARK: - 2. Forward-Compatible Decoding (Empty & Partial JSON)

    func testForwardCompatibleDecodingFromEmptyJSON() throws {
        let emptyJSON = Data("{}".utf8)
        let decoded = try JSONDecoder().decode(QRDesignSnapshot.self, from: emptyJSON)
        XCTAssertEqual(decoded, QRDesignSnapshot.default)
    }

    func testForwardCompatibleDecodingFromMinimalSchemaVersionJSON() throws {
        let minimalJSON = Data(#"{"schemaVersion": 1}"#.utf8)
        let decoded = try JSONDecoder().decode(QRDesignSnapshot.self, from: minimalJSON)
        XCTAssertEqual(decoded, QRDesignSnapshot.default)
        XCTAssertEqual(decoded.schemaVersion, QRDesignSnapshot.currentSchemaVersion)
        XCTAssertEqual(decoded.foregroundColor, .black)
        XCTAssertEqual(decoded.backgroundColor, .white)
        XCTAssertEqual(decoded.moduleStyle, .sharp)
        XCTAssertEqual(decoded.finderEyeStyle, .square)
        XCTAssertEqual(decoded.correctionLevel, .medium)
        XCTAssertEqual(decoded.outputDimension, 1024.0)
        XCTAssertEqual(decoded.margin, QRDesignSnapshot.defaultMargin)
        XCTAssertEqual(decoded.centerMark, .default)
        XCTAssertEqual(decoded.captionStyle, .default)
    }

    func testBackwardCompatibleExplicitMarginDecodingAndMissingFallback() throws {
        let explicitMarginZeroJSON = Data(#"{"schemaVersion": 1, "margin": 0}"#.utf8)
        let decodedZero = try JSONDecoder().decode(QRDesignSnapshot.self, from: explicitMarginZeroJSON)
        XCTAssertEqual(decodedZero.margin, 0.0)

        let explicitMarginTwoJSON = Data(#"{"schemaVersion": 1, "margin": 2}"#.utf8)
        let decodedTwo = try JSONDecoder().decode(QRDesignSnapshot.self, from: explicitMarginTwoJSON)
        XCTAssertEqual(decodedTwo.margin, 2.0)

        let explicitMarginFourJSON = Data(#"{"schemaVersion": 1, "margin": 4}"#.utf8)
        let decodedFour = try JSONDecoder().decode(QRDesignSnapshot.self, from: explicitMarginFourJSON)
        XCTAssertEqual(decodedFour.margin, 4.0)

        let missingMarginJSON = Data(#"{"schemaVersion": 1}"#.utf8)
        let decodedMissing = try JSONDecoder().decode(QRDesignSnapshot.self, from: missingMarginJSON)
        XCTAssertEqual(decodedMissing.margin, 2.0)
    }

    func testForwardCompatibleDecodingHandlesUnknownEnumsAndOutOfRangeValues() throws {
        let futurePartialJSON = Data("""
        {
            "schemaVersion": 2,
            "moduleStyle": "FutureHexagon",
            "finderEyeStyle": "FutureDiamond",
            "correctionLevel": "Z",
            "outputDimension": -50,
            "margin": -3,
            "centerMark": {
                "type": "FutureAnimated",
                "scale": 0.99,
                "centerImageFitMode": "Stretch"
            },
            "captionStyle": {
                "position": "Left",
                "size": 5.0
            }
        }
        """.utf8)

        let decoded = try JSONDecoder().decode(QRDesignSnapshot.self, from: futurePartialJSON)
        XCTAssertEqual(decoded.schemaVersion, 2)
        XCTAssertEqual(decoded.moduleStyle, QRDesignSnapshot.default.moduleStyle)
        XCTAssertEqual(decoded.finderEyeStyle, QRDesignSnapshot.default.finderEyeStyle)
        XCTAssertEqual(decoded.correctionLevel, QRDesignSnapshot.default.correctionLevel)
        XCTAssertEqual(decoded.outputDimension, QRDesignSnapshot.defaultOutputDimension)
        XCTAssertEqual(decoded.margin, 0.0)
        XCTAssertEqual(decoded.centerMark.type, QRCenterMarkStyleSnapshot.default.type)
        XCTAssertEqual(decoded.centerMark.scale, QRCenterMarkStyleSnapshot.scaleRange.upperBound, accuracy: 0.0001)
        XCTAssertEqual(decoded.centerMark.centerImageFitMode, QRCenterMarkStyleSnapshot.default.centerImageFitMode)
        XCTAssertEqual(decoded.captionStyle.position, QRCaptionStyleSnapshot.default.position)
        XCTAssertEqual(decoded.captionStyle.size, QRCaptionStyleSnapshot.sizeRange.upperBound, accuracy: 0.0001)
    }

    // MARK: - 3. QRColorRGBA sRGB Conversion Accuracy

    func testQRColorRGBASRGBConversionAccuracy() {
        // Black
        let blackFromColor = QRColorRGBA(color: .black)
        assertColorEqual(blackFromColor, .black)
        assertColorEqual(QRColorRGBA(nsColor: blackFromColor.nsColor), .black)

        // White
        let whiteFromColor = QRColorRGBA(color: .white)
        assertColorEqual(whiteFromColor, .white)
        assertColorEqual(QRColorRGBA(nsColor: whiteFromColor.nsColor), .white)

        // Custom RGB + Alpha via NSColor and SwiftUI Color
        let expected = QRColorRGBA(red: 0.22, green: 0.58, blue: 0.86, alpha: 0.72)
        let roundTrippedFromNSColor = QRColorRGBA(nsColor: expected.nsColor)
        assertColorEqual(roundTrippedFromNSColor, expected)

        let roundTrippedFromSwiftUI = QRColorRGBA(color: expected.color)
        assertColorEqual(roundTrippedFromSwiftUI, expected)

        // Channel clamping & non-finite safety
        let clamped = QRColorRGBA(red: -0.5, green: 1.75, blue: .nan, alpha: .infinity)
        XCTAssertEqual(clamped.red, 0.0)
        XCTAssertEqual(clamped.green, 1.0)
        XCTAssertEqual(clamped.blue, 0.0)
        XCTAssertEqual(clamped.alpha, 1.0)

        // System / catalog colors convert cleanly without crashing and stay in [0, 1]
        let catalogRGBA = QRColorRGBA(nsColor: .controlAccentColor)
        XCTAssertTrue((0.0...1.0).contains(catalogRGBA.red))
        XCTAssertTrue((0.0...1.0).contains(catalogRGBA.green))
        XCTAssertTrue((0.0...1.0).contains(catalogRGBA.blue))
        XCTAssertTrue((0.0...1.0).contains(catalogRGBA.alpha))
    }

    // MARK: - 4. ViewModel Snapshot Capture & Apply Round-Trip

    @MainActor
    func testViewModelCaptureAndApplySnapshotRoundTrip() {
        let source = QRCodeViewModel()
        source.inputText = "https://source.example.com"
        source.foregroundColor = Color(.sRGB, red: 0.15, green: 0.25, blue: 0.65, opacity: 1.0)
        source.backgroundColor = Color(.sRGB, red: 0.94, green: 0.96, blue: 1.0, opacity: 1.0)
        source.isTransparentBackground = true
        source.useGradient = true
        source.gradientEndColor = Color(.sRGB, red: 0.75, green: 0.20, blue: 0.55, opacity: 1.0)
        source.gradientDirection = .vertical
        source.moduleStyle = .rounded
        source.finderEyeStyle = .soft
        source.correctionLevel = .quartile
        source.outputDimension = 1536
        source.margin = 5

        source.centerMarkType = .symbol
        source.centerSymbolPreset = .secure
        source.centerBackingShape = .circle
        source.centerScale = 0.23
        source.centerImageFitMode = .fill
        source.autoBoostErrorCorrectionForCenterMark = false

        source.captionText = "Source Caption"
        source.captionPosition = .top
        source.captionFontStyle = .newYork
        source.captionWeight = .bold
        source.captionSize = 0.068
        source.useCustomCaptionColor = true
        source.captionColor = Color(.sRGB, red: 0.40, green: 0.12, blue: 0.28, opacity: 1.0)

        let captured = source.captureDesignSnapshot(includeCenterMark: true)

        let target = QRCodeViewModel()
        target.inputText = "https://target.example.com"
        target.captionText = "Target Caption"

        target.applyDesignSnapshot(captured, includeCenterMark: true)

        // Payload & user caption text on target must remain untouched
        XCTAssertEqual(target.inputText, "https://target.example.com")
        XCTAssertEqual(target.captionText, "Target Caption")

        // Visual & center mark & caption styling must match source
        assertColorEqual(QRColorRGBA(color: target.foregroundColor), captured.foregroundColor)
        assertColorEqual(QRColorRGBA(color: target.backgroundColor), captured.backgroundColor)
        XCTAssertEqual(target.isTransparentBackground, true)
        XCTAssertEqual(target.useGradient, true)
        assertColorEqual(QRColorRGBA(color: target.gradientEndColor), captured.gradientEndColor)
        XCTAssertEqual(target.gradientDirection, .vertical)
        XCTAssertEqual(target.moduleStyle, .rounded)
        XCTAssertEqual(target.finderEyeStyle, .soft)
        XCTAssertEqual(target.correctionLevel, .quartile)
        XCTAssertEqual(target.outputDimension, 1536)
        XCTAssertEqual(target.margin, 5)

        XCTAssertEqual(target.centerMarkType, .symbol)
        XCTAssertEqual(target.centerSymbolPreset, .secure)
        XCTAssertEqual(target.centerBackingShape, .circle)
        XCTAssertEqual(target.centerScale, 0.23, accuracy: 0.0001)
        XCTAssertEqual(target.centerImageFitMode, .fill)
        XCTAssertEqual(target.autoBoostErrorCorrectionForCenterMark, false)

        XCTAssertEqual(target.captionPosition, .top)
        XCTAssertEqual(target.captionFontStyle, .newYork)
        XCTAssertEqual(target.captionWeight, .bold)
        XCTAssertEqual(target.captionSize, 0.068, accuracy: 0.0001)
        XCTAssertEqual(target.useCustomCaptionColor, true)
        assertColorEqual(QRColorRGBA(color: target.captionColor), captured.captionStyle.customColor)
    }

    @MainActor
    func testApplySnapshotExcludingCenterMarkPreservesCenterMarkAndCaptionText() {
        let vm = QRCodeViewModel()
        let userLogo = makeSolidLogoImage(width: 48, height: 48, color: .systemRed)
        vm.inputText = "https://pocketkit.app/preserve"
        vm.logo = userLogo
        vm.centerBackingShape = .circle
        vm.centerScale = 0.24
        vm.centerImageFitMode = .fill
        vm.autoBoostErrorCorrectionForCenterMark = true
        vm.captionText = "Scan for Guest Wi-Fi"

        let presetSnapshot = QRDesignSnapshot(
            foregroundColor: QRColorRGBA(red: 0.08, green: 0.32, blue: 0.20, alpha: 1.0),
            backgroundColor: QRColorRGBA(red: 0.92, green: 0.98, blue: 0.94, alpha: 1.0),
            isTransparentBackground: false,
            useGradient: true,
            gradientEndColor: QRColorRGBA(red: 0.04, green: 0.18, blue: 0.44, alpha: 1.0),
            gradientDirection: .horizontal,
            moduleStyle: .dots,
            finderEyeStyle: .circle,
            correctionLevel: .low,
            outputDimension: 2048,
            margin: 3,
            centerMark: QRCenterMarkStyleSnapshot(
                type: .none,
                symbolName: QRCenterSymbolPreset.qr.rawValue,
                backingShape: .none,
                scale: 0.14,
                autoBoostErrorCorrection: false,
                centerImageFitMode: .fit,
                logoAssetID: nil
            ),
            captionStyle: QRCaptionStyleSnapshot(
                position: .top,
                fontStyle: .sfRounded,
                weight: .bold,
                size: 0.070,
                useCustomColor: true,
                customColor: QRColorRGBA(red: 0.10, green: 0.20, blue: 0.30, alpha: 1.0)
            )
        )

        vm.applyDesignSnapshot(presetSnapshot, includeCenterMark: false)

        // Visual styling and caption styling updated
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), presetSnapshot.foregroundColor)
        assertColorEqual(QRColorRGBA(color: vm.backgroundColor), presetSnapshot.backgroundColor)
        XCTAssertTrue(vm.useGradient)
        XCTAssertEqual(vm.gradientDirection, .horizontal)
        XCTAssertEqual(vm.moduleStyle, .dots)
        XCTAssertEqual(vm.finderEyeStyle, .circle)
        XCTAssertEqual(vm.outputDimension, 2048)
        XCTAssertEqual(vm.margin, 3)
        XCTAssertEqual(vm.captionPosition, .top)
        XCTAssertEqual(vm.captionFontStyle, .sfRounded)
        XCTAssertEqual(vm.captionWeight, .bold)
        XCTAssertEqual(vm.captionSize, 0.070, accuracy: 0.0001)
        XCTAssertTrue(vm.useCustomCaptionColor)

        // User's payload, caption text, and existing center mark preserved untouched
        XCTAssertEqual(vm.inputText, "https://pocketkit.app/preserve")
        XCTAssertEqual(vm.captionText, "Scan for Guest Wi-Fi")
        XCTAssertEqual(vm.centerMarkType, .image)
        XCTAssertTrue(vm.activeCenterImage === userLogo)
        XCTAssertEqual(vm.centerBackingShape, .circle)
        XCTAssertEqual(vm.centerScale, 0.24, accuracy: 0.0001)
        XCTAssertEqual(vm.centerImageFitMode, .fill)
        XCTAssertTrue(vm.autoBoostErrorCorrectionForCenterMark)
        XCTAssertEqual(vm.correctionLevel, .high, "Auto-boost remains active while preserved logo is present")
    }

    @MainActor
    func testApplySnapshotWithResolvedLogoImageAppliesImageCenterMark() {
        let vm = QRCodeViewModel()
        let resolvedLogo = makeSolidLogoImage(width: 32, height: 32, color: .systemGreen)
        let snapshot = QRDesignSnapshot(
            centerMark: QRCenterMarkStyleSnapshot(
                type: .image,
                backingShape: .roundedSquare,
                scale: 0.21,
                autoBoostErrorCorrection: true,
                centerImageFitMode: .fill,
                logoAssetID: "LOGO-UUID-1234"
            )
        )

        vm.applyDesignSnapshot(snapshot, includeCenterMark: true, resolvedLogoImage: resolvedLogo)

        XCTAssertEqual(vm.centerMarkType, .image)
        XCTAssertTrue(vm.activeCenterImage === resolvedLogo)
        XCTAssertEqual(vm.centerImageFitMode, .fill)
        XCTAssertEqual(vm.centerScale, 0.21, accuracy: 0.0001)
    }

    @MainActor
    func testResetVisualStyleToDefaultsPreservesPayloadCaptionTextAndCustomLogo() {
        let vm = QRCodeViewModel()
        let userLogo = makeSolidLogoImage(width: 40, height: 40, color: .systemPurple)
        vm.inputText = "https://pocketkit.app/keep-me"
        vm.logo = userLogo
        vm.foregroundColor = Color(.sRGB, red: 0.8, green: 0.1, blue: 0.2, opacity: 1.0)
        vm.backgroundColor = Color(.sRGB, red: 0.1, green: 0.1, blue: 0.1, opacity: 1.0)
        vm.isTransparentBackground = true
        vm.useGradient = true
        vm.moduleStyle = .dots
        vm.finderEyeStyle = .circle
        vm.margin = 6
        vm.captionText = "Keep This Caption"
        vm.captionPosition = .top
        vm.captionFontStyle = .sfMono
        vm.captionWeight = .bold
        vm.captionSize = 0.080
        vm.useCustomCaptionColor = true

        vm.resetVisualStyleToDefaults()

        // Visual & caption styles reset to factory defaults
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), .black)
        assertColorEqual(QRColorRGBA(color: vm.backgroundColor), .white)
        XCTAssertFalse(vm.isTransparentBackground)
        XCTAssertFalse(vm.useGradient)
        XCTAssertEqual(vm.moduleStyle, .sharp)
        XCTAssertEqual(vm.finderEyeStyle, .square)
        XCTAssertEqual(vm.margin, 2)
        XCTAssertFalse(vm.canResetVisualStyle)
        XCTAssertEqual(vm.captionPosition, .bottom)
        XCTAssertEqual(vm.captionFontStyle, .sfPro)
        XCTAssertEqual(vm.captionWeight, .semibold)
        XCTAssertEqual(vm.captionSize, QRStyleOptions.defaultCaptionSize, accuracy: 0.0001)
        XCTAssertFalse(vm.useCustomCaptionColor)

        // User payload, caption text, and uploaded center logo remain intact
        XCTAssertEqual(vm.inputText, "https://pocketkit.app/keep-me")
        XCTAssertEqual(vm.captionText, "Keep This Caption")
        XCTAssertEqual(vm.centerMarkType, .image)
        XCTAssertTrue(vm.activeCenterImage === userLogo)
    }

    @MainActor
    func testFreshViewModelAndResetVisualStyleUseZeroQuietZoneDefault() {
        let vm = QRCodeViewModel()
        XCTAssertEqual(vm.margin, 2)
        XCTAssertEqual(vm.captureDesignSnapshot().margin, 2.0)
        XCTAssertTrue(vm.hasDefaultVisualStyle)
        XCTAssertFalse(vm.canResetVisualStyle)

        // Restoring a saved entry with an explicit legacy margin (0) preserves it.
        let legacyHistoryEntry = QRHistoryEntry(
            payload: .urlOrText(content: "https://pocketkit.app/legacy-margin"),
            captionText: "",
            designSnapshot: QRDesignSnapshot(margin: 0.0)
        )
        vm.restoreHistoryEntry(legacyHistoryEntry)
        XCTAssertEqual(vm.margin, 0)
        XCTAssertTrue(vm.canResetVisualStyle)

        // Reset QR Style returns margin to 2 and marks defaults clean.
        vm.resetVisualStyle()
        XCTAssertEqual(vm.margin, 2)
        XCTAssertTrue(vm.hasDefaultVisualStyle)
        XCTAssertFalse(vm.canResetVisualStyle)

        // Location Sample increments the map focus nonce so the map re-frames locally.
        vm.inputMode = .location
        let initialNonce = vm.locationMapFocusNonce
        vm.applySample()
        XCTAssertEqual(vm.locationMapFocusNonce, initialNonce + 1)
    }
}
