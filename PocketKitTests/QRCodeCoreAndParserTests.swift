//
//  QRCodeCoreAndParserTests.swift
//  PocketKitTests
//

import XCTest
import Foundation
import SwiftUI
import AppKit
import CoreGraphics
@testable import PocketKitCore

final class QRCodeCoreAndParserTests: XCTestCase {

    // MARK: - Helpers

    /// Creates a `QRCodeViewModel` backed by ephemeral temp directories and an isolated
    /// `UserDefaults` suite so unit tests never touch production disk stores or spawn
    /// unnecessary background render tasks while exercising `vm.payload`.
    @MainActor
    private func makeIsolatedViewModel() -> (viewModel: QRCodeViewModel, tempRoot: URL, suiteName: String) {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitTests-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "PocketKitTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard

        let viewModel = QRCodeViewModel(
            presetStore: QRStylePresetStore(
                baseDirectoryURL: tempRoot.appendingPathComponent("QRPresets", isDirectory: true)
            ),
            historyStore: QRHistoryStore(
                baseDirectoryURL: tempRoot.appendingPathComponent("QRHistory", isDirectory: true)
            ),
            userDefaults: defaults
        )
        viewModel.isSuppressingGeneration = true
        viewModel.generationCounter &+= 1
        viewModel.verificationTask?.cancel()
        viewModel.verificationTask = nil

        return (viewModel, tempRoot, suiteName)
    }

    private func cleanupIsolatedViewModel(tempRoot: URL, suiteName: String) {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: tempRoot)
    }

    /// Creates a real solid-color opaque `CGImage` and matching `NSImage` containing no QR code.
    @MainActor
    private func makeSolidOpaqueImage(
        width: Int = 256,
        height: Int = 256,
        red: CGFloat = 0.85,
        green: CGFloat = 0.88,
        blue: CGFloat = 0.92
    ) throws -> (cgImage: CGImage, nsImage: NSImage) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        )
        ctx.setFillColor(red: red, green: green, blue: blue, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let cgImage = try XCTUnwrap(ctx.makeImage())
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        return (cgImage, nsImage)
    }

    /// Creates a real RGBA geometric `CGImage` and matching `NSImage` (non-QR) to also exercise
    /// alpha-channel backdrop compositing paths cleanly.
    @MainActor
    private func makeGeometricNonQRImage(
        width: Int = 256,
        height: Int = 256
    ) throws -> (cgImage: CGImage, nsImage: NSImage) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.setFillColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        ctx.setFillColor(red: 0.16, green: 0.35, blue: 0.78, alpha: 1.0)
        ctx.fillEllipse(in: CGRect(x: 48, y: 48, width: 160, height: 160))

        ctx.setFillColor(red: 0.95, green: 0.55, blue: 0.15, alpha: 1.0)
        ctx.fill(CGRect(x: 96, y: 96, width: 64, height: 64))

        let cgImage = try XCTUnwrap(ctx.makeImage())
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        return (cgImage, nsImage)
    }

    /// Draws a clean programmatic emblem `NSImage` suitable for QR center-logo embedding.
    @MainActor
    private func makeProgrammaticLogoImage(size: Int = 128) throws -> NSImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let dimension = CGFloat(size)
        let inset = dimension * 0.08
        let outerRect = CGRect(
            x: inset,
            y: inset,
            width: dimension - inset * 2,
            height: dimension - inset * 2
        )

        ctx.setFillColor(red: 0.12, green: 0.30, blue: 0.68, alpha: 1.0)
        ctx.addPath(CGPath(roundedRect: outerRect, cornerWidth: dimension * 0.22, cornerHeight: dimension * 0.22, transform: nil))
        ctx.fillPath()

        let innerInset = dimension * 0.28
        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        ctx.fillEllipse(in: CGRect(
            x: innerInset,
            y: innerInset,
            width: dimension - innerInset * 2,
            height: dimension - innerInset * 2
        ))

        let cgImage = try XCTUnwrap(ctx.makeImage())
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }

    // MARK: - 1. Wi-Fi Production Encoder → Reverse-Parser Round-Trip (`vm.payload` → `parseRawPayload`)

    @MainActor
    func testWiFiRoundTripWithSpecialCharactersEncryptionsAndHiddenFlag() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectedType = .wifi

        let specialSSID = #"Office;বাংলা,5G:রাজশাহী\"Lab\\Core""#
        let specialPassword = #"P@ss;পাসওয়ার্ড,1:2\"3\\4""#
        let encryptionTypes = QRType.wifi.encryptionOptions

        XCTAssertEqual(encryptionTypes, ["WPA/WPA2", "WPA3", "WEP", "None"])

        for encryption in encryptionTypes {
            for isHidden in [false, true] {
                vm.wifiSSID = specialSSID
                vm.wifiPassword = specialPassword
                vm.wifiEncryption = encryption
                vm.wifiIsHidden = isHidden

                XCTAssertTrue(vm.isPayloadValid)
                let productionPayload = vm.payload
                XCTAssertEqual(vm.rawEncodedPayload, productionPayload)

                if encryption == "None" {
                    XCTAssertTrue(productionPayload.hasPrefix("WIFI:T:nopass;"))
                    XCTAssertFalse(productionPayload.contains(";P:"))
                }

                let parsed = QRCodeService.parseRawPayload(productionPayload)
                let expectedPassword = encryption == "None" ? "" : specialPassword

                XCTAssertEqual(parsed.qrType, .wifi)
                XCTAssertEqual(
                    parsed,
                    .wifi(
                        ssid: specialSSID,
                        password: expectedPassword,
                        encryption: encryption,
                        isHidden: isHidden
                    ),
                    "Production Wi-Fi vm.payload round-trip failed for encryption=\(encryption), isHidden=\(isHidden)"
                )
            }
        }
    }

    // MARK: - 2. vCard Production Encoder → Reverse-Parser Round-Trip (`vm.payload` → `parseRawPayload`)

    @MainActor
    func testVCardRoundTripWithSpecialCharactersAndBengaliUnicode() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectedType = .vcard

        let fullName = "বাংলা নাম; Jr., Sr."
        let organization = "PocketKit; Labs, ঢাকা"
        let title = "Staff Engineer; macOS, Swift — প্রধান"
        let phone = "+880-1711-000123;ext=42,0"
        let email = "contact@pocketkit.example"
        let website = "https://pocketkit.example/বাংলা?tag=a;b,c"
        let singleLineAddress = "রোড ৭; সেক্টর ৩, পদ্মা আবাসিক, রাজশাহী 6000"

        vm.contactName = fullName
        vm.contactOrganization = organization
        vm.contactTitle = title
        vm.contactPhone = phone
        vm.contactEmail = email
        vm.contactWebsite = website
        vm.contactAddress = singleLineAddress

        XCTAssertTrue(vm.isPayloadValid)
        let singleLineProductionPayload = vm.payload
        XCTAssertEqual(vm.rawEncodedPayload, singleLineProductionPayload)

        let parsedSingleLine = QRCodeService.parseRawPayload(singleLineProductionPayload)
        XCTAssertEqual(parsedSingleLine.qrType, .vcard)
        XCTAssertEqual(
            parsedSingleLine,
            .contact(
                name: fullName,
                organization: organization,
                title: title,
                phone: phone,
                email: email,
                website: website,
                address: singleLineAddress
            )
        )

        // Verify multiline address entered on QRCodeViewModel normalizes line breaks cleanly through vm.payload
        vm.contactAddress = "House 12; Road 4, পদ্মা আবাসিক\nরাজশাহী 6000"
        let multilineProductionPayload = vm.payload
        let parsedMultiline = QRCodeService.parseRawPayload(multilineProductionPayload)
        XCTAssertEqual(parsedMultiline.qrType, .vcard)
        XCTAssertEqual(
            parsedMultiline,
            .contact(
                name: fullName,
                organization: organization,
                title: title,
                phone: phone,
                email: email,
                website: website,
                // PocketKit's single-line ADR unescaper normalizes `\n` to `, `
                address: "House 12; Road 4, পদ্মা আবাসিক, রাজশাহী 6000"
            )
        )
    }

    // MARK: - 3. URL / Text Round-Trip & Malformed `WIFI:` Prefix Guard (`parseRawPayload`)

    func testURLTextRoundTripAndMalformedWifiPrefixGuard() {
        let normalURL = "https://pocketkit.app/studio?lang=bn&mode=qr#export"
        let parsedURL = QRCodeService.parseRawPayload(normalURL)
        XCTAssertEqual(parsedURL.qrType, .urlText)
        XCTAssertEqual(parsedURL, .urlOrText(normalURL))

        let multilineText = "Line 1: PocketKit Notes\nLine 2: রাজশাহী, বাংলাদেশ\nLine 3: Done"
        let parsedText = QRCodeService.parseRawPayload(multilineText)
        XCTAssertEqual(parsedText.qrType, .urlText)
        XCTAssertEqual(parsedText, .urlOrText(multilineText))

        let malformedWifiInputs = [
            "WIFI: hello world",
            "wifi: ask the front desk for guest access",
            "WIFI: Note: no structured fields here",
            "WIFI:T:WPA;P:secret123;;",
            "WIFI:S:   ;T:nopass;H:false;;"
        ]

        for fakeWifi in malformedWifiInputs {
            let parsed = QRCodeService.parseRawPayload(fakeWifi)
            XCTAssertEqual(parsed.qrType, .urlText, "Malformed Wi-Fi string must stay URL/Text: \(fakeWifi)")
            XCTAssertEqual(parsed, .urlOrText(fakeWifi), "Malformed Wi-Fi string must not lose text: \(fakeWifi)")
        }
    }

    // MARK: - 4. `decodeQRPayload` Round-Trip

    @MainActor
    func testDecodeQRPayloadRoundTripASCIIAndUnicode() throws {
        let originalPayload = "https://pocketkit.app/decode?title=নমস্কার-বাংলা&city=রাজশাহী&ok=1"

        let generated = QRCodeService.shared.generate(
            payload: originalPayload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2
        )

        let nsImage = try XCTUnwrap(generated.image, "Expected generated QR NSImage")
        let cgImage = try XCTUnwrap(
            QRCodeService.extractCGImageForDecoding(from: nsImage),
            "Expected extractable CGImage from generated NSImage"
        )
        let pngData = try XCTUnwrap(generated.data, "Expected generated QR PNG data")

        XCTAssertEqual(QRCodeService.decodeQRPayload(from: nsImage), originalPayload)
        XCTAssertEqual(QRCodeService.decodeQRPayload(from: cgImage), originalPayload)
        XCTAssertEqual(QRCodeService.decodeQRPayload(from: pngData), originalPayload)
    }

    // MARK: - 5. Valid Non-QR Image to `decodeQRPayload`

    @MainActor
    func testDecodeQRPayloadReturnsNilForValidNonQRImages() throws {
        let solid = try makeSolidOpaqueImage()
        XCTAssertNil(QRCodeService.decodeQRPayload(from: solid.nsImage))
        XCTAssertNil(QRCodeService.decodeQRPayload(from: solid.cgImage))

        let geometric = try makeGeometricNonQRImage()
        XCTAssertNil(QRCodeService.decodeQRPayload(from: geometric.nsImage))
        XCTAssertNil(QRCodeService.decodeQRPayload(from: geometric.cgImage))
    }

    // MARK: - 6. `verifyQRCode` (Standard QR)

    @MainActor
    func testVerifyQRCodeStandardStyledQR() throws {
        let payload = "https://pocketkit.app/verify/standard-styled"
        let style = QRStyleOptions(
            moduleStyle: .rounded,
            finderEyeStyle: .soft
        )

        let generated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            style: style
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payload)
        XCTAssertTrue(verification.matchesExpectedPayload)
        XCTAssertTrue(verification.isVerified)
    }

    // MARK: - 7. `verifyQRCode` (Transparent Background + Dark Foreground)

    @MainActor
    func testVerifyQRCodeTransparentBackgroundDarkForeground() throws {
        let payload = "https://pocketkit.app/verify/transparent-dark-fg"
        let style = QRStyleOptions(isTransparentBackground: true)

        // Pure black foreground on transparent background
        let blackGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            style: style
        )

        let blackImage = try XCTUnwrap(blackGenerated.image)
        let blackCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: blackImage))

        let blackVerification = QRCodeService.verifyQRCode(
            cgImage: blackCGImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: true
        )

        XCTAssertTrue(blackVerification.isDecodable)
        XCTAssertEqual(blackVerification.decodedPayload, payload)
        XCTAssertTrue(blackVerification.matchesExpectedPayload)
        XCTAssertTrue(blackVerification.isVerified)

        // Compositing pure black modules onto a dark test backdrop produces an unreadable solid black image,
        // proving the white-backing transparent compositing branch is actively exercised above.
        let wrongBackdropVerification = QRCodeService.verifyQRCode(
            cgImage: blackCGImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: false
        )
        XCTAssertFalse(wrongBackdropVerification.isVerified)

        // Deep navy dark foreground on transparent background
        let deepNavy = Color(red: 0.1, green: 0.2, blue: 0.4)
        let navyGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepNavy,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            style: style
        )

        let navyImage = try XCTUnwrap(navyGenerated.image)
        let navyCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: navyImage))

        let navyVerification = QRCodeService.verifyQRCode(
            cgImage: navyCGImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: true
        )

        XCTAssertTrue(navyVerification.isDecodable)
        XCTAssertEqual(navyVerification.decodedPayload, payload)
        XCTAssertTrue(navyVerification.matchesExpectedPayload)
        XCTAssertTrue(navyVerification.isVerified)
    }

    // MARK: - 8. `verifyQRCode` (Transparent Background + Light Foreground)

    @MainActor
    func testVerifyQRCodeTransparentBackgroundLightForeground() throws {
        let payload = "https://pocketkit.app/verify/transparent-light-fg"
        let style = QRStyleOptions(isTransparentBackground: true)

        let generated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .white,
            backgroundColor: .black,
            dimension: 512,
            margin: 2,
            style: style
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        // Exercises the light-foreground transparent compositing branch (dark backing compositing)
        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: false
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payload)
        XCTAssertTrue(verification.matchesExpectedPayload)
        XCTAssertTrue(verification.isVerified)

        // Compositing pure white modules onto a white test backdrop produces an unreadable solid white image,
        // proving the dark-backing transparent compositing branch is actively exercised above.
        let wrongBackdropVerification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: true
        )
        XCTAssertFalse(wrongBackdropVerification.isVerified)
    }

    // MARK: - 9. `verifyQRCode` (Deep Ocean Preset & Colored Gradient + Dot Modules)

    @MainActor
    func testVerifyQRCodeDeepOceanPresetWithSolidAndGradientForeground() throws {
        let payload = "https://pocketkit.app/verify/deep-ocean-preset"
        let deepOcean = try XCTUnwrap(
            QRPreset.presets.first { $0.name == "Deep Ocean" },
            "Expected built-in Deep Ocean preset in QRPreset.presets"
        )

        // Exact built-in Deep Ocean preset colors with default sharp/square module & eye geometry
        let solidStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            isTransparentBackground: false,
            useGradient: false
        )

        let solidGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepOcean.foreground,
            backgroundColor: deepOcean.background,
            dimension: 512,
            margin: 2,
            style: solidStyle
        )

        let solidImage = try XCTUnwrap(solidGenerated.image)
        let solidCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: solidImage))
        let solidVerification = QRCodeService.verifyQRCode(
            cgImage: solidCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(solidVerification.isDecodable)
        XCTAssertEqual(solidVerification.decodedPayload, payload)
        XCTAssertTrue(solidVerification.matchesExpectedPayload)
        XCTAssertTrue(solidVerification.isVerified)

        // Deep Ocean preset combined with PocketKit's colored foreground gradient
        let gradientStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            isTransparentBackground: false,
            useGradient: true,
            gradientEndColor: QRStyleOptions.defaultGradientEndColor,
            gradientDirection: .diagonal
        )

        let gradientGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepOcean.foreground,
            backgroundColor: deepOcean.background,
            dimension: 512,
            margin: 2,
            style: gradientStyle
        )

        let gradientImage = try XCTUnwrap(gradientGenerated.image)
        let gradientCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: gradientImage))
        let gradientVerification = QRCodeService.verifyQRCode(
            cgImage: gradientCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(gradientVerification.isDecodable)
        XCTAssertEqual(gradientVerification.decodedPayload, payload)
        XCTAssertTrue(gradientVerification.matchesExpectedPayload)
        XCTAssertTrue(gradientVerification.isVerified)
    }

    @MainActor
    func testVerifyQRCodeColoredGradientWithDotModules() throws {
        let payload = "https://pocketkit.app/verify/colored-gradient-dots"
        let deepOcean = try XCTUnwrap(
            QRPreset.presets.first { $0.name == "Deep Ocean" },
            "Expected built-in Deep Ocean preset in QRPreset.presets"
        )

        let dotGradientStyle = QRStyleOptions(
            moduleStyle: .dots,
            finderEyeStyle: .square,
            isTransparentBackground: false,
            useGradient: true,
            gradientEndColor: QRStyleOptions.defaultGradientEndColor,
            gradientDirection: .diagonal
        )

        let generated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepOcean.foreground,
            backgroundColor: deepOcean.background,
            dimension: 640,
            margin: 2,
            style: dotGradientStyle
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payload)
        XCTAssertTrue(verification.matchesExpectedPayload)
        XCTAssertTrue(verification.isVerified)
    }

    // MARK: - 10. `verifyQRCode` (QR with Center Logo)

    @MainActor
    func testVerifyQRCodeWithCenterLogoRemainsScannable() throws {
        let payload = "https://pocketkit.app/verify/center-logo"
        let logo = try makeProgrammaticLogoImage(size: 128)

        let highECStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            centerBackingShape: .roundedSquare,
            centerScale: 0.20,
            centerImageFitMode: .fit
        )

        let highECGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 640,
            margin: 2,
            logo: logo,
            style: highECStyle,
            autoBoostErrorCorrection: true
        )

        let highECImage = try XCTUnwrap(highECGenerated.image)
        let highECCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: highECImage))
        let highECVerification = QRCodeService.verifyQRCode(
            cgImage: highECCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(highECVerification.isDecodable)
        XCTAssertEqual(highECVerification.decodedPayload, payload)
        XCTAssertTrue(highECVerification.matchesExpectedPayload)
        XCTAssertTrue(highECVerification.isVerified)

        // Also verify Quartile EC with a safe scale and circular backing remains scannable
        let quartileStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            centerBackingShape: .circle,
            centerScale: 0.16,
            centerImageFitMode: .fit
        )

        let quartileGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .quartile,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 640,
            margin: 2,
            logo: logo,
            style: quartileStyle,
            autoBoostErrorCorrection: false
        )

        let quartileImage = try XCTUnwrap(quartileGenerated.image)
        let quartileCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: quartileImage))
        let quartileVerification = QRCodeService.verifyQRCode(
            cgImage: quartileCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(quartileVerification.isDecodable)
        XCTAssertEqual(quartileVerification.decodedPayload, payload)
        XCTAssertTrue(quartileVerification.matchesExpectedPayload)
        XCTAssertTrue(quartileVerification.isVerified)
    }

    // MARK: - 11. `verifyQRCode` (Mismatched `expectedPayload`)

    @MainActor
    func testVerifyQRCodeMismatchedExpectedPayload() throws {
        let payloadA = "https://pocketkit.app/verify/payload-A"
        let payloadB = "https://pocketkit.app/verify/payload-B"

        let generated = QRCodeService.shared.generate(
            payload: payloadA,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payloadB
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payloadA)
        XCTAssertFalse(verification.matchesExpectedPayload)
        XCTAssertFalse(verification.isVerified)
    }

    // MARK: - 12. `escapeXMLString` Special Characters

    func testEscapeXMLStringSpecialCharactersAndUnicode() throws {
        let allFive = #"<>&"'"#
        XCTAssertEqual(
            QRCodeService.escapeXMLString(allFive),
            "&lt;&gt;&amp;&quot;&apos;"
        )

        let mixedInput = #"AT&T <script> "বাংলা" & 'রাজশাহী' > 0"#
        let escaped = QRCodeService.escapeXMLString(mixedInput)

        XCTAssertEqual(
            escaped,
            "AT&amp;T &lt;script&gt; &quot;বাংলা&quot; &amp; &apos;রাজশাহী&apos; &gt; 0"
        )
        XCTAssertTrue(escaped.contains("&lt;"))
        XCTAssertTrue(escaped.contains("&gt;"))
        XCTAssertTrue(escaped.contains("&amp;"))
        XCTAssertTrue(escaped.contains("&quot;"))
        XCTAssertTrue(escaped.contains("&apos;"))

        // Zero unescaped raw XML delimiters
        XCTAssertFalse(escaped.contains("<"))
        XCTAssertFalse(escaped.contains(">"))
        XCTAssertFalse(escaped.contains("\""))
        XCTAssertFalse(escaped.contains("'"))

        // Zero standalone unescaped ampersands
        let bareAmpersandRegex = try NSRegularExpression(pattern: "&(?!amp;|lt;|gt;|quot;|apos;)")
        let range = NSRange(escaped.startIndex..<escaped.endIndex, in: escaped)
        XCTAssertEqual(bareAmpersandRegex.numberOfMatches(in: escaped, range: range), 0)

        // Ampersand-first ordering guarantees pre-existing entity text is escaped once
        XCTAssertEqual(QRCodeService.escapeXMLString("&lt;"), "&amp;lt;")
    }

    // MARK: - 13. SVG Caption XML Validity (`XMLParser`)

    @MainActor
    func testSVGCaptionProducesValidXMLWithSpecialCharactersAndBengali() throws {
        let maliciousCaption = #"<script>alert("x") & 'y'</script> বাংলা"#

        for fontStyle in QRCaptionFontStyle.allCases {
            let style = QRStyleOptions(
                captionText: maliciousCaption,
                captionPosition: fontStyle == .sfMono ? .top : .bottom,
                captionFontStyle: fontStyle,
                captionWeight: .semibold
            )

            let generated = QRCodeService.shared.generate(
                payload: "https://pocketkit.app/svg-xml-check",
                correctionLevel: .medium,
                foregroundColor: .black,
                backgroundColor: .white,
                dimension: 512,
                margin: 2,
                style: style
            )

            let svgString = try XCTUnwrap(generated.svgString, "Expected generated SVG string")
            XCTAssertFalse(
                svgString.contains("<script>"),
                "Generated SVG must never contain an unescaped <script> tag"
            )

            let svgData = try XCTUnwrap(svgString.data(using: .utf8))
            let collector = SVGXMLCollector()
            let parser = XMLParser(data: svgData)
            parser.delegate = collector

            XCTAssertTrue(
                parser.parse(),
                "XMLParser failed for fontStyle=\(fontStyle.rawValue): \(String(describing: parser.parserError))"
            )
            XCTAssertNil(parser.parserError)
            XCTAssertTrue(collector.elementNames.contains("svg"))
            XCTAssertTrue(collector.elementNames.contains("text"))
            XCTAssertFalse(collector.elementNames.contains("script"))
            XCTAssertEqual(collector.textContents, [maliciousCaption])
        }
    }
}

// MARK: - XMLParserDelegate Helper

private final class SVGXMLCollector: NSObject, XMLParserDelegate {
    private(set) var elementNames: [String] = []
    private(set) var textContents: [String] = []

    private var isInsideTextElement = false
    private var currentTextBuffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        elementNames.append(elementName)
        if elementName == "text" {
            isInsideTextElement = true
            currentTextBuffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isInsideTextElement {
            currentTextBuffer.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "text" {
            textContents.append(currentTextBuffer)
            isInsideTextElement = false
            currentTextBuffer = ""
        }
    }
}
