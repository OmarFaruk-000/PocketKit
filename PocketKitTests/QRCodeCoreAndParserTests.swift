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

    /// Builds a standard ZXing-formatted Wi-Fi QR payload matching PocketKit's encoder.
    private func makeWifiPayload(
        ssid: String,
        password: String,
        encryption: String,
        isHidden: Bool
    ) -> String {
        let escapedSSID = QRCodeService.escapeWifiString(ssid)
        if encryption == "None" {
            return "WIFI:T:nopass;S:\(escapedSSID);H:\(isHidden ? "true" : "false");;"
        }
        let wireEncryption = encryption == "WPA/WPA2" ? "WPA" : encryption
        let escapedPassword = QRCodeService.escapeWifiString(password)
        return "WIFI:T:\(wireEncryption);S:\(escapedSSID);P:\(escapedPassword);H:\(isHidden ? "true" : "false");;"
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

    // MARK: - 1. Wi-Fi Round-Trip (`parseRawPayload`)

    func testWiFiRoundTripWithSpecialCharactersEncryptionsAndHiddenFlag() {
        let specialSSID = #"Office;Net,5G:Lab\"Core\"#
        let specialPassword = #"P@ss;word,1:2\"3\\4""#
        let encryptionTypes = ["WPA/WPA2", "WPA3", "WEP", "None"]

        for encryption in encryptionTypes {
            for isHidden in [false, true] {
                let rawPayload = makeWifiPayload(
                    ssid: specialSSID,
                    password: specialPassword,
                    encryption: encryption,
                    isHidden: isHidden
                )

                let parsed = QRCodeService.parseRawPayload(rawPayload)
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
                    "Wi-Fi round-trip failed for encryption=\(encryption), isHidden=\(isHidden)"
                )
            }
        }
    }

    // MARK: - 2. vCard Round-Trip (`parseRawPayload`)

    func testVCardRoundTripWithSpecialCharactersAndBengaliUnicode() {
        let fullName = "বাংলা নাম; Jr., Sr."
        let organization = "PocketKit; Labs, ঢাকা"
        let title = "Staff Engineer; macOS, Swift"
        let phone = "+880-1711-000123"
        let email = "contact@pocketkit.example"
        let website = "https://pocketkit.example/বাংলা"
        let multilineAddress = "House 12; Road 4, পদ্মা আবাসিক\nরাজশাহী 6000"

        let vcardLines = [
            "BEGIN:VCARD",
            "VERSION:3.0",
            QRCodeService.structuredNameLine(forFullName: fullName),
            "FN:\(QRCodeService.escapeVCardString(fullName))",
            "ORG:\(QRCodeService.escapeVCardString(organization))",
            "TITLE:\(QRCodeService.escapeVCardString(title))",
            "TEL:\(QRCodeService.escapeVCardString(phone))",
            "EMAIL:\(QRCodeService.escapeVCardString(email))",
            "URL:\(QRCodeService.escapeVCardString(website))",
            "ADR:;;\(QRCodeService.escapeVCardString(multilineAddress));;;;",
            "END:VCARD"
        ]
        let rawVCard = vcardLines.joined(separator: "\r\n")

        let parsed = QRCodeService.parseRawPayload(rawVCard)
        XCTAssertEqual(parsed.qrType, .vcard)
        XCTAssertEqual(
            parsed,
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

        // Single-line Bengali + punctuation address round-trips 1:1 verbatim
        let singleLineAddress = "রোড ৭; সেক্টর ৩, রাজশাহী"
        let singleLineVCard = [
            "BEGIN:VCARD",
            "VERSION:3.0",
            QRCodeService.structuredNameLine(forFullName: "বাংলা নাম"),
            "FN:\(QRCodeService.escapeVCardString("বাংলা নাম"))",
            "ADR:;;\(QRCodeService.escapeVCardString(singleLineAddress));;;;",
            "END:VCARD"
        ].joined(separator: "\r\n")

        XCTAssertEqual(
            QRCodeService.parseRawPayload(singleLineVCard),
            .contact(
                name: "বাংলা নাম",
                organization: "",
                title: "",
                phone: "",
                email: "",
                website: "",
                address: singleLineAddress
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

    // MARK: - 7. `verifyQRCode` (QR with Center Logo)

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

    // MARK: - 8. `verifyQRCode` (Mismatched `expectedPayload`)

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

    // MARK: - 9. `escapeXMLString` Special Characters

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

    // MARK: - 10. SVG Caption XML Validity (`XMLParser`)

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
