import XCTest
@testable import PocketKit

final class PocketKitCoreTests: XCTestCase {

    // 1. QR SVG matrix generation
    func testQRMatrixGeneration() {
        // Just verify basic structure doesn't crash and generates a matrix
        // We can't easily access private getQRMatrix but we can test the generate function
        let payload = "Test Payload"
        let service = QRCodeService.shared
        let result = service.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 200
        )

        XCTAssertNotNil(result.svgString, "SVG string should be generated")
        XCTAssertTrue(result.svgString?.contains("viewBox") ?? false)
    }

    // 2. Unit Converter conversion & comma parsing
    func testUnitConverterParsing() {
        let vm = UnitConverterViewModel()
        vm.fromValueString = "1,000"

        // This should parse as 1000
        // We need to trigger convertFromSource
        vm.convertFromSource()

        // If it parsed as 1.000 it would be very small, if 1000 it would be large.
        // Assuming conversion from Meters to Kilometers (length category default),
        // 1000m = 1km.
        XCTAssertEqual(vm.toValueString, "1", "1000 meters should convert to 1 kilometer")
    }

    // 3. URL Full vs Component # handling
    func testURLFragmentHandling() {
        let service = DeveloperToolService.shared
        let url = "https://example.com/#fragment"

        // Full mode: # should be preserved
        let fullEncoded = service.urlEncode(url, mode: .full)
        XCTAssertTrue(fullEncoded?.contains("#") ?? false, "Full mode should preserve #")

        // Component mode: # should be encoded
        let compEncoded = service.urlEncode(url, mode: .component)
        XCTAssertFalse(compEncoded?.contains("#") ?? false, "Component mode should encode #")
        XCTAssertTrue(compEncoded?.contains("%23") ?? false, "Component mode should encode # as %23")
    }

    // 4. Base64 strict error + URL-safe decoding
    func testBase64Decoding() {
        let service = DeveloperToolService.shared

        // URL-safe
        let urlSafe = "SGVsbG8-" // Hello with - instead of +
        let decoded = service.decodeBase64(urlSafe)
        XCTAssertEqual(decoded, "Hello")

        // Invalid
        let invalid = "SGVs!bG8=" // ! is invalid
        let invalidDecoded = service.decodeBase64(invalid)
        XCTAssertNil(invalidDecoded, "Invalid characters should return nil")
    }
}
