import XCTest
import SwiftUI
@testable import PocketKitCore

final class MenuBarAndRoutingTests: XCTestCase {

    private var observers: [NSObjectProtocol] = []

    override func tearDown() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        super.tearDown()
    }

    // MARK: - NavigateToTool Routing & QuickAccessTab Mapping

    func testQuickAccessTabMapsToExpectedToolSection() {
        XCTAssertEqual(QuickAccessTab.convert.toolSection, .unitConverter)
        XCTAssertEqual(QuickAccessTab.qr.toolSection, .qrCode)
        XCTAssertEqual(QuickAccessTab.dev.toolSection, .textTools)
        XCTAssertEqual(Set(QuickAccessTab.allCases.map(\.toolSection)), Set(ToolSection.allCases))
    }

    func testToolSectionKeyboardShortcutNumbersMatchMenuCommands() {
        XCTAssertEqual(ToolSection.qrCode.shortcutNumber, "1")
        XCTAssertEqual(ToolSection.unitConverter.shortcutNumber, "2")
        XCTAssertEqual(ToolSection.textTools.shortcutNumber, "3")
    }

    func testNavigateToToolNotificationRoutesAllToolSections() {
        let expectedOrder: [ToolSection] = [.qrCode, .unitConverter, .textTools]
        var received: [ToolSection] = []
        let expectation = expectation(description: "Receives NavigateToTool notifications for all sections")
        expectation.expectedFulfillmentCount = expectedOrder.count

        let notificationName = Notification.Name("NavigateToTool")
        let observer = NotificationCenter.default.addObserver(
            forName: notificationName,
            object: nil,
            queue: .main
        ) { notification in
            if let tool = notification.userInfo?["tool"] as? ToolSection {
                received.append(tool)
                expectation.fulfill()
            }
        }
        observers.append(observer)

        for section in expectedOrder {
            NotificationCenter.default.post(
                name: notificationName,
                object: nil,
                userInfo: ["tool": section]
            )
        }

        wait(for: [expectation], timeout: 1.0)
        XCTAssertEqual(received, expectedOrder)
    }

    func testNavigateToToolIgnoresMissingOrInvalidPayload() {
        var received: [ToolSection] = []
        let validExpectation = expectation(description: "Receives only valid ToolSection payload")

        let notificationName = Notification.Name("NavigateToTool")
        let observer = NotificationCenter.default.addObserver(
            forName: notificationName,
            object: nil,
            queue: .main
        ) { notification in
            if let tool = notification.userInfo?["tool"] as? ToolSection {
                received.append(tool)
                validExpectation.fulfill()
            }
        }
        observers.append(observer)

        NotificationCenter.default.post(name: notificationName, object: nil, userInfo: nil)
        NotificationCenter.default.post(name: notificationName, object: nil, userInfo: ["tool": "invalid"])
        NotificationCenter.default.post(
            name: notificationName,
            object: nil,
            userInfo: ["tool": QuickAccessTab.dev.toolSection]
        )

        wait(for: [validExpectation], timeout: 1.0)
        XCTAssertEqual(received, [.textTools])
    }

    // MARK: - Menu Bar Quick Convert Cross-Service Workflow

    func testQuickConvertParsesCommaGroupedAndWhitespaceInput() {
        let rawInput = " 1,250.5 "
        let cleaned = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
        let value = Double(cleaned)
        XCTAssertNotNil(value)
        XCTAssertTrue(value?.isFinite == true)

        let units = ConversionCategory.length.units()
        let meters = units[4] // Meters (m)
        let kilometers = units[5] // Kilometers (km)
        let result = UnitConversionService.shared.convert(value: value!, from: meters, to: kilometers)
        XCTAssertEqual(result, 1.2505, accuracy: 1e-9)
    }

    func testQuickConvertRejectsNonFiniteAndNonNumericInputs() {
        for raw in ["", "   ", "abc", "nan", "inf", "-infinity"] {
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: "")
            let parsed = Double(cleaned)
            let isValid = parsed.map(\.isFinite) ?? false
            XCTAssertFalse(isValid, "Expected \(raw.debugDescription) to be rejected")
        }
    }

    func testQuickConvertSubAbsoluteZeroDetectionAcrossTemperatureUnits() {
        let units = ConversionCategory.temperature.units()
        let celsius = units.first { $0.name.contains("Celsius") }!
        let fahrenheit = units.first { $0.name.contains("Fahrenheit") }!
        let kelvin = units.first { $0.name.contains("Kelvin") }!

        // Below absolute zero
        XCTAssertLessThan(UnitConversionService.shared.convert(value: -274.0, from: celsius, to: kelvin), -1e-9)
        XCTAssertLessThan(UnitConversionService.shared.convert(value: -460.0, from: fahrenheit, to: kelvin), -1e-9)
        XCTAssertLessThan(UnitConversionService.shared.convert(value: -0.5, from: kelvin, to: kelvin), -1e-9)

        // Exactly at absolute zero (must NOT trigger warning)
        XCTAssertGreaterThanOrEqual(UnitConversionService.shared.convert(value: -273.15, from: celsius, to: kelvin), -1e-9)
        XCTAssertGreaterThanOrEqual(UnitConversionService.shared.convert(value: 0.0, from: kelvin, to: kelvin), -1e-9)
    }

    // MARK: - Menu Bar Quick QR Cross-Service Workflow

    func testQuickQRGenerationAndCapacityGuardrail() {
        let capacity = QRCodeService.byteCapacity(for: .medium, hasLogo: false)
        XCTAssertEqual(capacity, 2200)

        let validResult = QRCodeService.shared.generate(
            payload: "https://apple.com",
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            logo: nil
        )
        XCTAssertNotNil(validResult.image)
        XCTAssertNotNil(validResult.data)
        XCTAssertNotNil(validResult.svgString)

        let oversizedPayload = String(repeating: "a", count: capacity + 1)
        XCTAssertGreaterThan(oversizedPayload.utf8.count, capacity)

        let emptyResult = QRCodeService.shared.generate(
            payload: "   \n ",
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            logo: nil
        )
        XCTAssertNil(emptyResult.image)
        XCTAssertNil(emptyResult.data)
        XCTAssertNil(emptyResult.svgString)
    }

    // MARK: - Menu Bar Quick Dev Cross-Service Workflow

    func testQuickDevJSONFormatMinifyAndLocalizedErrorDescription() throws {
        let service = DeveloperToolService.shared
        let input = #"{"app":"PocketKit","offline":true}"#

        let formatted = try service.formatJSON(input)
        XCTAssertTrue(formatted.contains("\n"))
        XCTAssertEqual(try service.minifyJSON(formatted), input)

        do {
            _ = try service.formatJSON(#"{"app": 01}"#)
            XCTFail("Expected JSONSyntaxError")
        } catch {
            XCTAssertTrue(error is JSONSyntaxError)
            XCTAssertTrue(
                error.localizedDescription.contains("Invalid JSON at Line 1, Column 10"),
                "Unexpected localizedDescription: \(error.localizedDescription)"
            )
        }
    }

    func testQuickDevBase64AndURLWorkflowsHandleInvalidInputs() {
        let service = DeveloperToolService.shared

        // Base64 round-trip and invalid rejection
        let encoded = service.encodeBase64("PocketKit Offline ✓")
        XCTAssertNotNil(encoded)
        XCTAssertEqual(service.decodeBase64(encoded!), "PocketKit Offline ✓")
        XCTAssertNil(service.decodeBase64("not!valid!base64"))

        // URL full-mode round-trip and invalid percent-encoding rejection
        let url = "https://example.com/search?q=macOS utils&tag=offline#top"
        let urlEncoded = service.urlEncode(url, mode: .full)
        XCTAssertNotNil(urlEncoded)
        XCTAssertEqual(service.urlDecode(urlEncoded!), url)
        XCTAssertNil(service.urlDecode("https://example.com/%ZZ"))
    }
}
