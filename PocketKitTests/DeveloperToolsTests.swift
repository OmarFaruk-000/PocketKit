import XCTest
@testable import PocketKitCore

final class DeveloperToolsTests: XCTestCase {

    private let service = DeveloperToolService.shared

    // MARK: - JSON format / minify / validate

    func testFormatJSONPrettyPrints() throws {
        let formatted = try service.formatJSON(#"{"a":1,"b":[1,2]}"#)
        XCTAssertEqual(formatted, "{\n  \"a\": 1,\n  \"b\": [\n    1,\n    2\n  ]\n}\n")
    }

    func testMinifyJSONStripsWhitespace() throws {
        XCTAssertEqual(try service.minifyJSON("{ \"a\" : 1 , \"b\" : [ 1 , 2 ] }"),
                       #"{"a":1,"b":[1,2]}"#)
    }

    func testFormatThenMinifyRoundTrips() throws {
        let original = #"{"name":"PocketKit","tools":["qr","convert","json"],"nested":{"ok":true}}"#
        let formatted = try service.formatJSON(original)
        XCTAssertEqual(try service.minifyJSON(formatted), original)
    }

    func testValidateAcceptsValidJSON() {
        for valid in [#"{"a":1}"#, "[1,2,3]", #""str""#, "123", "true", "null", #"{"a":{"b":[true,false,null]}}"#] {
            let result = service.validateJSONDetailed(valid)
            XCTAssertTrue(result.isValid, "expected valid: \(valid) -> \(result.message)")
        }
    }

    func testValidateEmptyIsReady() {
        let result = service.validateJSONDetailed("   \n ")
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.message, "Ready")
        XCTAssertNil(result.line)
        XCTAssertNil(result.column)
    }

    func testFormatAndMinifyThrowOnInvalidJSON() {
        XCTAssertThrowsError(try service.formatJSON("{invalid}"))
        XCTAssertThrowsError(try service.minifyJSON("[1,]"))
    }

    // MARK: - RFC 8259 strict rejection

    func testLeadingZeroRejectedWithPosition() {
        // {"a": 01} — the '1' after '0' is at line 1, column 8.
        let result = service.validateJSONDetailed(#"{"a": 01}"#)
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.line, 1)
        XCTAssertEqual(result.column, 8)
        XCTAssertTrue(result.message.contains("Leading zero"), result.message)
    }

    func testMidDocumentInvalidLiteralRejected() {
        // {"a": 1, "b": tru} — '}' where 'e' is expected: line 1, column 18.
        let result = service.validateJSONDetailed(#"{"a": 1, "b": tru}"#)
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.line, 1)
        XCTAssertEqual(result.column, 18)
    }

    func testTrailingCommaRejected() {
        let arrayResult = service.validateJSONDetailed("[1, 2,]")
        XCTAssertFalse(arrayResult.isValid)
        XCTAssertEqual(arrayResult.line, 1)
        XCTAssertEqual(arrayResult.column, 7)

        let objectResult = service.validateJSONDetailed(#"{"a": 1,}"#)
        XCTAssertFalse(objectResult.isValid)
        XCTAssertEqual(objectResult.line, 1)
        XCTAssertEqual(objectResult.column, 9)
    }

    func testTrailingCharactersAfterTopLevelValueRejected() {
        let result = service.validateJSONDetailed("{} {}")
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.line, 1)
    }

    func testOtherStrictRejections() {
        for invalid in ["{'a':1}", "{a:1}", "[1 2]", #"{"a" 1}"#, #"{"a":}"#,
                        "\"unterminated", "[}", "nul", "01", "-01", "1.", "1e", "+1"] {
            XCTAssertFalse(service.validateJSONDetailed(invalid).isValid,
                           "expected invalid: \(invalid)")
        }
    }

    // MARK: - Bengali / multi-byte UTF-8 line & column reporting
    //   Columns count Unicode scalars (lead bytes only), never raw bytes.

    private let bengali = "\u{09AC}\u{09BE}\u{0982}\u{09B2}\u{09BE}" // বাংলা (5 scalars, 15 UTF-8 bytes)

    func testBengaliKeyLeadingZeroColumnCountsScalarsNotBytes() {
        // {"বাংলা": 01} — error at the '1': columns 1..11 precede it scalar-wise
        // ({ " ব া ং ল া " : space 0), so the offending scalar is column 12.
        // Byte counting would report a far larger column (15 bytes for the word).
        let input = "{\"\(bengali)\": 01}"
        let result = service.validateJSONDetailed(input)
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.line, 1)
        XCTAssertEqual(result.column, 12)
    }

    func testBengaliMultilineErrorPosition() {
        // Line 2: "বাংলা": tru} — offending '}' at scalar column 13 of line 2.
        let input = "{\n\"\(bengali)\": tru}"
        let result = service.validateJSONDetailed(input)
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.line, 2)
        XCTAssertEqual(result.column, 13)
    }

    func testBengaliValidJSONAndFormatPreservesText() throws {
        let input = "{\"\(bengali)\":\"ঢাকা\"}"
        XCTAssertTrue(service.validateJSONDetailed(input).isValid)
        let formatted = try service.formatJSON(input)
        XCTAssertTrue(formatted.contains(bengali))
        XCTAssertEqual(try service.minifyJSON(formatted), input)
    }

    func testLineTrackingAcrossMultipleLines() {
        // Error on line 3: {"a":\n1,\n"b": tru}
        let result = service.validateJSONDetailed("{\"a\":\n1,\n\"b\": tru}")
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.line, 3)
    }

    // MARK: - LargeFileManager: mapped load, line index, windowed slicing

    func testLineOffsetsIndexing() async throws {
        let bytes = Data("a\nb\nc".utf8)
        let offsets = try await LargeFileManager.shared.generateLineOffsets(bytes: bytes)
        XCTAssertEqual(offsets, [0, 2, 4])

        let mgr = LargeFileManager.shared
        XCTAssertEqual(mgr.line(forByteOffset: 0, in: offsets), 1)
        XCTAssertEqual(mgr.line(forByteOffset: 1, in: offsets), 1)
        XCTAssertEqual(mgr.line(forByteOffset: 2, in: offsets), 2)
        XCTAssertEqual(mgr.line(forByteOffset: 4, in: offsets), 3)
        XCTAssertEqual(mgr.column(forByteOffset: 2, line: 2, in: offsets), 1)
        XCTAssertEqual(mgr.column(forByteOffset: 3, line: 2, in: offsets), 2)
    }

    func testLoadFileMemoryMappedAndLineIndex() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitTests-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let content = "{\n  \"a\": 1,\n  \"b\": 2\n}"
        try Data(content.utf8).write(to: url)

        let buffer = try LargeFileManager.shared.loadFile(at: url)
        XCTAssertEqual(buffer.byteCount, content.utf8.count)
        XCTAssertEqual(String(decoding: buffer.bytes, as: UTF8.self), content)

        let offsets = try await LargeFileManager.shared.generateLineOffsets(bytes: buffer.bytes)
        XCTAssertEqual(offsets.count, 4)
    }

    func testWindowSliceCapsAtLineLimit() async throws {
        let mgr = LargeFileManager.shared
        let content = String(repeating: "x\n", count: 20_000)
        let bytes = Data(content.utf8)
        let offsets = try await mgr.generateLineOffsets(bytes: bytes)

        let window = mgr.windowSlice(bytes: bytes, lineOffsets: offsets, startingAtLine: 0)
        XCTAssertEqual(window.startLine, 1)
        XCTAssertEqual(window.endLine, LargeFileManager.maxWindowLines)
        XCTAssertEqual(window.text.components(separatedBy: "\n").count - 1,
                       LargeFileManager.maxWindowLines)
        XCTAssertLessThanOrEqual(window.range.count, LargeFileManager.maxWindowBytes)
    }

    func testWindowSliceCapsAtByteLimitForOverlongLine() {
        let mgr = LargeFileManager.shared
        let bytes = Data(repeating: 0x61, count: LargeFileManager.maxWindowBytes + 10_000)
        let window = mgr.windowSlice(bytes: bytes, lineOffsets: [0], startingAtLine: 0)
        XCTAssertEqual(window.range.count, LargeFileManager.maxWindowBytes)
        XCTAssertEqual(window.text.utf8.count, LargeFileManager.maxWindowBytes)
        XCTAssertEqual(window.startLine, 1)
        XCTAssertEqual(window.endLine, 1)
    }

    func testWindowSliceEmptyAndOffsetStart() async throws {
        let mgr = LargeFileManager.shared
        let empty = mgr.windowSlice(bytes: Data(), lineOffsets: [0], startingAtLine: 0)
        XCTAssertEqual(empty.text, "")
        XCTAssertEqual(empty.range, 0..<0)

        let bytes = Data("l1\nl2\nl3\nl4".utf8)
        let offsets = try await mgr.generateLineOffsets(bytes: bytes)
        let window = mgr.windowSlice(bytes: bytes, lineOffsets: offsets, startingAtLine: 2)
        XCTAssertEqual(window.startLine, 3)
        XCTAssertEqual(window.text, "l3\nl4")
    }

    func testNewlineOffsetsServiceParity() {
        let offsets = service.getNewlineOffsets(bytes: Data("a\nb\nc\n".utf8))
        XCTAssertEqual(offsets, [0, 2, 4, 6])
    }

    // MARK: - Base64 (UTF-8 / Unicode / URL-safe / invalid rejection)

    func testBase64EncodeKnownValues() {
        XCTAssertEqual(service.encodeBase64("Hello"), "SGVsbG8=")
        XCTAssertEqual(service.encodeBase64(""), "")
    }

    func testBase64DecodeRoundTripASCII() {
        XCTAssertEqual(service.decodeBase64("SGVsbG8="), "Hello")
        XCTAssertEqual(service.decodeBase64(service.encodeBase64("PocketKit")!), "PocketKit")
    }

    func testBase64UTF8AndUnicodeRoundTrip() {
        for text in ["বাংলা", "ঢাকা, বাংলাদেশ", "Emoji 😀 test", "Ünïcödé ✓"] {
            let encoded = service.encodeBase64(text)!
            XCTAssertEqual(service.decodeBase64(encoded), text)
        }
    }

    func testBase64URLSafeDecoding() {
        // Standard Base64 for "???" is "Pz8/"; URL-safe form substitutes '_' for '/'.
        XCTAssertEqual(service.encodeBase64("???"), "Pz8/")
        XCTAssertEqual(service.decodeBase64("Pz8_"), "???")
        // Missing padding is restored.
        XCTAssertEqual(service.decodeBase64("SGVsbG8"), "Hello")
    }

    func testBase64RejectsInvalidCharacters() {
        XCTAssertNil(service.decodeBase64("SGVs!bG8="))
        XCTAssertNil(service.decodeBase64("SGVsbG8*"))
        XCTAssertNil(service.decodeBase64("not base64!!"))
        XCTAssertNil(service.decodeBase64(#"{"a":1}"#))
    }

    // MARK: - URL Full vs Component encoding ('#' fragment handling)

    func testURLFullModePreservesFragmentAndDelimiters() {
        let url = "https://example.com/path?a=1&b=2#fragment"
        let encoded = service.urlEncode(url, mode: .full)!
        XCTAssertTrue(encoded.contains("#"), encoded)
        XCTAssertTrue(encoded.contains("#fragment"), encoded)
        XCTAssertTrue(encoded.contains("&"), encoded)
        XCTAssertTrue(encoded.contains("="), encoded)
        XCTAssertEqual(service.urlDecode(encoded), url)
    }

    func testURLComponentModeEncodesFragmentAndDelimiters() {
        let url = "https://example.com/#fragment"
        let encoded = service.urlEncode(url, mode: .component)!
        XCTAssertFalse(encoded.contains("#"), "component mode must encode #: \(encoded)")
        XCTAssertTrue(encoded.contains("%23"), encoded)

        let query = "a=1&b=2"
        let encodedQuery = service.urlEncode(query, mode: .component)!
        XCTAssertFalse(encodedQuery.contains("&"), encodedQuery)
        XCTAssertFalse(encodedQuery.contains("="), encodedQuery)
        XCTAssertEqual(service.urlDecode(encodedQuery), query)
    }

    func testURLRoundTripUnicode() {
        let input = "https://example.com/বাংলা?q=ঢাকা"
        let encoded = service.urlEncode(input, mode: .full)!
        XCTAssertEqual(service.urlDecode(encoded), input)
    }

    // MARK: - Regression: single-line preview & clear()/stale state

    @MainActor
    func testLargeSingleLineInputPreservesFullByteCount() {
        let viewModel = TextToolViewModel()
        let largeInput = "{" + String(repeating: "\"a\":1,", count: 20_000) + "\"z\":0}"
        XCTAssertGreaterThan(largeInput.utf8.count, 50_000)
        viewModel.inputText = largeInput

        XCTAssertTrue(viewModel.isInputPreview)
        XCTAssertEqual(viewModel.inputText.utf8.count, largeInput.utf8.count)
        XCTAssertEqual(viewModel.inputPreviewText.utf8.count, 50_000)
        XCTAssertEqual(viewModel.effectiveInputByteCount, largeInput.utf8.count)
        XCTAssertEqual(viewModel.inputPreviewBanner,
                       "Showing 50 KB read-only preview of \(largeInput.utf8.count) bytes • Full input preserved for Format/Minify")
    }

    @MainActor
    func testClearResetsStaleOutputCompletely() {
        let viewModel = TextToolViewModel()
        viewModel.inputText = #"{"a":1}"#
        viewModel.outputText = #"{"a": 1}"#
        viewModel.hasPerformedTransform = true
        // Simulate stale state
        viewModel.lastProcessedInput = viewModel.inputText
        viewModel.inputText = #"{"a":2}"#
        viewModel.isOutputStale = true

        XCTAssertTrue(viewModel.isOutputStale)

        viewModel.clear()

        XCTAssertFalse(viewModel.isOutputStale)
        XCTAssertTrue(viewModel.inputText.isEmpty)
        XCTAssertTrue(viewModel.outputText.isEmpty)
        XCTAssertFalse(viewModel.hasPerformedTransform)
        XCTAssertNil(viewModel.lastElapsedMs)
        XCTAssertNil(viewModel.lastOutputByteCount)
        XCTAssertTrue(viewModel.validationStatus.isValid)
        XCTAssertEqual(viewModel.validationStatus.message, "Ready")
    }

    @MainActor
    func testOutputStaleIsFalseWhenOutputOrInputIsEmpty() {
        let viewModel = TextToolViewModel()
        viewModel.isOutputStale = true
        XCTAssertFalse(viewModel.isOutputStale, "stale requires both input and output to be non-empty")

        viewModel.inputText = #"{"a":1}"#
        viewModel.outputText = ""
        viewModel.isOutputStale = true
        XCTAssertFalse(viewModel.isOutputStale)
    }
}
