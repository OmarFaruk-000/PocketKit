import XCTest
import SwiftUI
@testable import PocketKitCore

final class QRCodeStudioTests: XCTestCase {

    private func generate(payload: String,
                          margin: CGFloat = 2,
                          logo: NSImage? = nil,
                          dimension: CGFloat = 512)
        -> (image: NSImage?, data: Data?, svgString: String?) {
        QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: dimension,
            margin: margin,
            logo: logo
        )
    }

    // MARK: - URL / Text payloads

    func testURLTextPayloadPassesThrough() {
        let vm = QRCodeViewModel()
        vm.selectedType = .urlText
        vm.inputText = "https://example.com/বাংলা?q=1"
        XCTAssertEqual(vm.payload, "https://example.com/বাংলা?q=1")
    }

    func testEmptyAndWhitespacePayloadsGenerateNothing() {
        for payload in ["", "   ", "\n\t"] {
            let result = generate(payload: payload)
            XCTAssertNil(result.image, "payload \(payload.debugDescription) should produce no image")
            XCTAssertNil(result.data)
            XCTAssertNil(result.svgString)
        }
    }

    func testBengaliUnicodePayloadGeneratesQR() {
        let result = generate(payload: "নমস্কার, বিশ্ব! https://example.com/বাংলা")
        XCTAssertNotNil(result.image)
        XCTAssertNotNil(result.data)
        XCTAssertNotNil(result.svgString)
    }

    // MARK: - Wi-Fi payloads (WPA / WEP / nopass + ZXing escaping)

    private func wifiVM(ssid: String, password: String, encryption: String, hidden: Bool = false) -> QRCodeViewModel {
        let vm = QRCodeViewModel()
        vm.selectedType = .wifi
        vm.wifiSSID = ssid
        vm.wifiPassword = password
        vm.wifiEncryption = encryption
        vm.wifiIsHidden = hidden
        return vm
    }

    func testWiFiWPAPayload() {
        let vm = wifiVM(ssid: "MyWiFi", password: "password123", encryption: "WPA")
        XCTAssertEqual(vm.payload, "WIFI:T:WPA;S:MyWiFi;P:password123;H:false;;")
    }

    func testWiFiWPA2MapsToWPA() {
        let vm = wifiVM(ssid: "MyWiFi", password: "password123", encryption: "WPA/WPA2")
        XCTAssertEqual(vm.payload, "WIFI:T:WPA;S:MyWiFi;P:password123;H:false;;")
    }

    func testWiFiWEPPayload() {
        let vm = wifiVM(ssid: "LegacyNet", password: "abcde", encryption: "WEP")
        XCTAssertEqual(vm.payload, "WIFI:T:WEP;S:LegacyNet;P:abcde;H:false;;")
    }

    func testWiFiNoPassPayloadOmitsPassword() {
        let vm = wifiVM(ssid: "CoffeeShop", password: "shouldNotAppear", encryption: "None")
        XCTAssertEqual(vm.payload, "WIFI:T:nopass;S:CoffeeShop;H:false;;")
        XCTAssertFalse(vm.payload.contains("shouldNotAppear"))
    }

    func testWiFiHiddenNetworkFlag() {
        let vm = wifiVM(ssid: "MyWiFi", password: "password123", encryption: "WPA", hidden: true)
        XCTAssertTrue(vm.payload.contains("H:true"))
    }

    func testWiFiEscapingOrderBackslashFirst() {
        // Every ZXing special char, backslash included, must be escaped exactly once.
        XCTAssertEqual(QRCodeService.escapeWifiString(#"a\b;c,d:e"f"#),
                       #"a\\b\;c\,d\:e\"f"#)
        // Backslash before a special char must not be re-escaped on the second pass.
        XCTAssertEqual(QRCodeService.escapeWifiString(#"\;"#), #"\\\;"#)
    }

    func testWiFiPayloadEscapesSSIDAndPassword() {
        let vm = wifiVM(ssid: "Net;Work:5G", password: #"p@ss\word,"#, encryption: "WPA")
        XCTAssertEqual(vm.payload, #"WIFI:T:WPA;S:Net\;Work\:5G;P:p@ss\\word\,;H:false;;"#)
    }

    // MARK: - vCard payloads

    func testVCardPayloadStructure() {
        let vm = QRCodeViewModel()
        vm.selectedType = .vcard
        vm.contactName = "John Doe"
        vm.contactPhone = "+1-555-0100"
        vm.contactEmail = "john@example.com"
        vm.contactWebsite = "https://example.com"

        let lines = vm.payload.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.first, "BEGIN:VCARD")
        XCTAssertEqual(lines.last, "END:VCARD")
        XCTAssertTrue(lines.contains("VERSION:3.0"))
        XCTAssertTrue(lines.contains("N:Doe;John;;;"))
        XCTAssertTrue(lines.contains("FN:John Doe"))
        XCTAssertTrue(lines.contains("TEL;TYPE=CELL:+1-555-0100"))
        XCTAssertTrue(lines.contains("EMAIL;TYPE=INTERNET:john@example.com"))
        XCTAssertTrue(lines.contains("URL:https://example.com"))
    }

    func testVCardStructuredNameSingleAndMultiWord() {
        XCTAssertEqual(QRCodeService.structuredNameLine(forFullName: "Doe"), "N:;Doe;;;")
        XCTAssertEqual(QRCodeService.structuredNameLine(forFullName: "John Doe"), "N:Doe;John;;;")
        XCTAssertEqual(QRCodeService.structuredNameLine(forFullName: "Mary Jane Watson"), "N:Watson;Mary Jane;;;")

        let vm = QRCodeViewModel()
        vm.selectedType = .vcard
        vm.contactName = "Mary Jane Watson"
        XCTAssertTrue(vm.payload.contains("N:Watson;Mary Jane;;;"))
        XCTAssertTrue(vm.payload.contains("FN:Mary Jane Watson"))
    }

    func testWiFiEncryptionDefaultIsMenuVisibleOption() {
        let vm = QRCodeViewModel()
        XCTAssertEqual(vm.wifiEncryption, "WPA/WPA2")
        XCTAssertTrue(QRType.wifi.encryptionOptions.contains(vm.wifiEncryption))
    }

    func testVCardEscaping() {
        XCTAssertEqual(QRCodeService.escapeVCardString("a;b,c\nd\\e"),
                       #"a\;b\,c\nd\\e"#)
        let vm = QRCodeViewModel()
        vm.selectedType = .vcard
        vm.contactName = "Doe, John; Jr."
        XCTAssertTrue(vm.payload.contains(#"FN:Doe\, John\; Jr."#))
    }

    func testVCardOmitsEmptyFields() {
        let vm = QRCodeViewModel()
        vm.selectedType = .vcard
        vm.contactEmail = "only@example.com"
        XCTAssertFalse(vm.payload.contains("FN:"))
        XCTAssertFalse(vm.payload.contains("TEL"))
        XCTAssertTrue(vm.payload.contains("EMAIL;TYPE=INTERNET:only@example.com"))
    }

    // MARK: - Contrast validation (WCAG luminance)

    func testBlackOnWhiteContrastIs21To1() {
        let ratio = QRCodeService.shared.calculateContrastRatio(foreground: .black, background: .white)
        XCTAssertEqual(ratio, 21.0, accuracy: 0.05)
    }

    func testContrastRatioIsSymmetricAndIdenticalColorsAre1To1() {
        let service = QRCodeService.shared
        let inverted = service.calculateContrastRatio(foreground: .white, background: .black)
        XCTAssertEqual(inverted, 21.0, accuracy: 0.05)
        let same = service.calculateContrastRatio(foreground: .white, background: .white)
        XCTAssertEqual(same, 1.0, accuracy: 0.01)
    }

    func testRelativeLuminanceOrdering() {
        let service = QRCodeService.shared
        XCTAssertEqual(service.calculateRelativeLuminance(of: .black), 0.0, accuracy: 0.001)
        XCTAssertEqual(service.calculateRelativeLuminance(of: .white), 1.0, accuracy: 0.001)
        XCTAssertLessThan(service.calculateRelativeLuminance(of: .black),
                          service.calculateRelativeLuminance(of: .white))
    }

    func testViewModelContrastStateForBlackOnWhite() {
        let vm = QRCodeViewModel()
        vm.foregroundColor = .black
        vm.backgroundColor = .white
        XCTAssertGreaterThanOrEqual(vm.contrastRatio, 4.5)
        XCTAssertTrue(vm.isForegroundDarkerThanBackground)
        XCTAssertTrue(vm.contrastMessage.contains("Scan Ready"))
    }

    // MARK: - Quiet zone bounds

    private func minimumPathCoordinate(in svg: String) -> Double {
        let regex = try! NSRegularExpression(pattern: #"M([0-9]*\.?[0-9]+),([0-9]*\.?[0-9]+)"#)
        let ns = svg as NSString
        var minValue = Double.greatestFiniteMagnitude
        regex.enumerateMatches(in: svg, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            for group in 1...2 {
                let text = ns.substring(with: match.range(at: group))
                if let value = Double(text) { minValue = min(minValue, value) }
            }
        }
        return minValue
    }

    func testQuietZoneKeepsModulesInsideMargin() {
        // Note: CIFilter.qrCodeGenerator() already embeds a built-in quiet
        // zone in its output, so even margin: 0 has a positive inset. What
        // the `margin` parameter controls is the *additional* inset, so we
        // assert the widening difference rather than an absolute zero.
        let payload = "https://example.com"
        let noMargin = generate(payload: payload, margin: 0).svgString!
        let margin2 = generate(payload: payload, margin: 2).svgString!
        let wideMargin = generate(payload: payload, margin: 4).svgString!

        let min0 = minimumPathCoordinate(in: noMargin)
        let min2 = minimumPathCoordinate(in: margin2)
        let min4 = minimumPathCoordinate(in: wideMargin)

        XCTAssertGreaterThan(min0, 0.0, "generator quiet zone must inset modules from the edge")
        XCTAssertGreaterThan(min2, min0, "margin 2 must inset further than margin 0")
        XCTAssertGreaterThan(min4, min2, "margin 4 must inset further than margin 2")

        // Each extra margin module shifts the first dark module by ≈ moduleSize.
        let step1 = min2 - min0
        let step2 = min4 - min2
        XCTAssertEqual(step1, step2, accuracy: abs(step1) * 0.25)
    }

    // MARK: - Logo size validation

    func testLogoOverlayFractionStaysWithin22Percent() {
        XCTAssertEqual(QRCodeService.maxLogoOverlayFraction, 0.22, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(QRCodeService.maxLogoOverlayFraction, 0.22)
    }

    func testByteCapacityBudgets() {
        XCTAssertEqual(QRCodeService.byteCapacity(for: .low, hasLogo: false), 2200)
        XCTAssertEqual(QRCodeService.byteCapacity(for: .medium, hasLogo: false), 2200)
        XCTAssertEqual(QRCodeService.byteCapacity(for: .quartile, hasLogo: false), 2200)
        XCTAssertEqual(QRCodeService.byteCapacity(for: .high, hasLogo: false), 1250)
        XCTAssertEqual(QRCodeService.byteCapacity(for: .low, hasLogo: true), 1250)
    }

    func testGenerateWithLogoStillProducesExports() {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)!
        for y in 0..<40 {
            for x in 0..<40 {
                rep.setColor(NSColor.systemRed, atX: x, y: y)
            }
        }
        let logo = NSImage(size: NSSize(width: 40, height: 40))
        logo.addRepresentation(rep)

        let result = generate(payload: "https://example.com/logo", logo: logo)
        XCTAssertNotNil(result.data)
        XCTAssertNotNil(result.svgString)
        XCTAssertTrue(result.svgString!.contains("<image"))
        XCTAssertTrue(result.svgString!.contains("data:image/png;base64,"))
    }

    // MARK: - PNG / SVG export validity (real modules, not a solid square)

    func testPNGExportHasSignatureAndMixedLuminance() throws {
        let result = generate(payload: "https://example.com/png-check")
        let png = try XCTUnwrap(result.data)

        // PNG magic bytes.
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])

        let rep = try XCTUnwrap(NSBitmapImageRep(data: png))
        let cgImage = try XCTUnwrap(rep.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = cgImage.bytesPerRow
        let bytesPerPixel = cgImage.bitsPerPixel / 8
        XCTAssertGreaterThan(bytesPerPixel, 0)

        let data = try XCTUnwrap(cgImage.dataProvider?.data)
        let bytes = CFDataGetBytePtr(data)!
        var dark = 0
        var light = 0
        var sampled = 0
        for y in stride(from: 0, to: height, by: 3) {
            for x in stride(from: 0, to: width, by: 3) {
                let offset = y * bytesPerRow + x * bytesPerPixel
                let luminance = (Double(bytes[offset]) + Double(bytes[offset + 1]) + Double(bytes[offset + 2])) / 3.0
                if luminance < 128 { dark += 1 } else { light += 1 }
                sampled += 1
            }
        }
        XCTAssertGreaterThan(sampled, 0)
        let darkFraction = Double(dark) / Double(sampled)
        XCTAssertGreaterThan(darkFraction, 0.05, "QR must have a real dark module population, not a solid light square")
        XCTAssertLessThan(darkFraction, 0.95, "QR must not be a solid dark square")
    }

    func testSVGExportHasRealModulePath() {
        let svg = generate(payload: "https://example.com/svg-check").svgString!
        XCTAssertTrue(svg.contains("viewBox=\"0 0"))
        XCTAssertTrue(svg.contains("fill=\"#000000\""), "foreground modules use the fg color")
        XCTAssertTrue(svg.contains("fill=\"#FFFFFF\""), "background rect uses the bg color")

        // One `M…` subpath per dark module: a real QR has hundreds.
        let moduleCount = svg.components(separatedBy: "M").count - 1
        XCTAssertGreaterThan(moduleCount, 100)
    }

    func testDifferentPayloadsProduceDifferentQRs() {
        let a = generate(payload: "payload-a").svgString!
        let b = generate(payload: "payload-b").svgString!
        XCTAssertNotEqual(a, b)
    }
}
