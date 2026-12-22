import Foundation
import Testing
@testable import PocketKitCore

// MARK: - Catalog & Group Integrity Tests

@Suite("Developer Tools Catalog & Group Integrity")
struct DeveloperToolsCatalogTests {

    @Test func catalogHasExpectedToolAndGroupCounts() {
        #expect(DeveloperTool.allCases.count == 14)
        #expect(DeveloperToolGroup.allCases.count == 4)
    }

    @Test func groupDistributionCoversAllToolsWithoutOverlap() {
        let dataAndFormats = DeveloperTool.tools(in: .dataAndFormats)
        let webAndEncoders = DeveloperTool.tools(in: .webAndEncoders)
        let securityAndCrypto = DeveloperTool.tools(in: .securityAndCrypto)
        let engineeringUtils = DeveloperTool.tools(in: .engineeringUtils)

        #expect(dataAndFormats.count == 4)
        #expect(webAndEncoders.count == 3)
        #expect(securityAndCrypto.count == 3)
        #expect(engineeringUtils.count == 4)

        let combined = dataAndFormats + webAndEncoders + securityAndCrypto + engineeringUtils
        let uniqueCombined = Set(combined)
        #expect(combined.count == DeveloperTool.allCases.count)
        #expect(uniqueCombined.count == DeveloperTool.allCases.count)
        #expect(uniqueCombined == Set(DeveloperTool.allCases))
    }

    @Test func everyToolHasCompleteNonEmptyMetadata() {
        for tool in DeveloperTool.allCases {
            #expect(!tool.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(tool.id == tool.rawValue)
            #expect(!tool.shortName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!tool.icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!tool.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!tool.defaultSampleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!tool.searchKeywords.isEmpty)
            #expect(tool.searchKeywords.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }
    }

    @Test func everyGroupHasNonEmptyMetadata() {
        for group in DeveloperToolGroup.allCases {
            #expect(!group.rawValue.isEmpty)
            #expect(group.id == group.rawValue)
            #expect(!group.icon.isEmpty)
        }
    }

    @Test func legacyToolIdentifiersRemainBackwardCompatible() {
        #expect(DeveloperTool.json.rawValue == "JSON Formatter")
        #expect(DeveloperTool.json.shortName == "JSON")
        #expect(DeveloperTool.base64.rawValue == "Base64 Encode/Decode")
        #expect(DeveloperTool.base64.shortName == "Base64")
        #expect(DeveloperTool.url.rawValue == "URL Encode/Decode")
        #expect(DeveloperTool.url.shortName == "URL")
    }

    @Test func sensitiveByDefaultFlagsMatchSecurityPolicy() {
        #expect(DeveloperTool.jwtDebugger.isSensitiveByDefault)
        #expect(DeveloperTool.uuidAndSecrets.isSensitiveByDefault)

        #expect(!DeveloperTool.json.isSensitiveByDefault)
        #expect(!DeveloperTool.colorAndContrast.isSensitiveByDefault)

        let sensitiveTools = DeveloperTool.allCases.filter(\.isSensitiveByDefault)
        #expect(Set(sensitiveTools) == [.jwtDebugger, .uuidAndSecrets])
    }

    @Test func searchEmptyAndWhitespaceReturnsAllToolsInCatalogOrder() {
        #expect(DeveloperTool.search("") == DeveloperTool.allCases)
        #expect(DeveloperTool.search("   \n\t  ") == DeveloperTool.allCases)
    }

    @Test func searchRanksExactAndKeywordQueries() {
        #expect(DeveloperTool.search("yaml").first == .formatConverter)
        #expect(DeveloperTool.search("jsonpath").first == .json)

        let hmacMatches = DeveloperTool.search("hmac")
        #expect(hmacMatches.contains(.jwtDebugger))
        #expect(hmacMatches.contains(.hashAndChecksum))

        #expect(DeveloperTool.search("ulid").first == .uuidAndSecrets)
        #expect(DeveloperTool.search("cron").first == .timestampAndCron)
        #expect(DeveloperTool.search("wcag").first == .colorAndContrast)
        #expect(DeveloperTool.search("binary").contains(.numberBase))
        #expect(DeveloperTool.search("bitwise").first == .numberBase)
        #expect(DeveloperTool.search("regex").first == .regexLab)
        #expect(DeveloperTool.search("escape").first == .escapeAndUnicode)
    }

    @Test func searchRespectsLimitParameter() {
        let limited = DeveloperTool.search("", limit: 5)
        #expect(limited.count == 5)
        #expect(limited == Array(DeveloperTool.allCases.prefix(5)))

        #expect(DeveloperTool.search("json", limit: 1).count == 1)
        #expect(DeveloperTool.search("json", limit: 0).isEmpty)
        #expect(DeveloperTool.search("json", limit: -3).isEmpty)
    }

    @Test func searchReturnsEmptyForNonsenseQueries() {
        #expect(DeveloperTool.search("qzvxjklmnotatool999").isEmpty)
        #expect(DeveloperTool.search("json zzznonexistenttoken").isEmpty)
    }
}

// MARK: - Smart Paste Auto-Detector Tests

@Suite("DevSmartDetectorService Classification & Negative Guards")
struct DevSmartDetectorServiceTests {
    private let detector = DevSmartDetectorService.shared

    @Test func emptyAndWhitespaceReturnNoDetections() {
        #expect(detector.detect("").isEmpty)
        #expect(detector.topMatch("") == nil)
        #expect(detector.detect("   \n\t\r  ").isEmpty)
        #expect(detector.topMatch("   \n\t  ") == nil)
    }

    @Test func detectsValidHS256JWT() throws {
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        let top = try #require(detector.topMatch(jwt))
        #expect(top.tool == .jwtDebugger)
        #expect(top.confidence >= 95)
        #expect(top.badge == "JWT")
        #expect(top.reason.contains("HS256"))
    }

    @Test func rejectsFakeThreeDotNonJSONStringAsJWT() {
        let fakeToken = "YWJjZGVm.Z2hpamts.bW5vcHFy"
        let results = detector.detect(fakeToken)
        #expect(!results.contains(where: { $0.tool == .jwtDebugger }))

        let plainDotted = "alpha.beta.gamma"
        #expect(!detector.detect(plainDotted).contains(where: { $0.tool == .jwtDebugger }))
    }

    @Test func detectsValidJSONObject() throws {
        let jsonObject = #"{"app":"PocketKit","version":"0.4","offline":true}"#
        let top = try #require(detector.topMatch(jsonObject))
        #expect(top.tool == .json)
        #expect(top.confidence >= 90)
        #expect(top.badge == "JSON")
    }

    @Test func detectsValidJSONArray() throws {
        let jsonArray = #"[1, "two", {"three": 3}, true]"#
        let top = try #require(detector.topMatch(jsonArray))
        #expect(top.tool == .json)
        #expect(top.confidence >= 90)
        #expect(top.badge == "JSON")
    }

    @Test func rejectsMalformedJSON() {
        let malformed = "{bad: true,"
        #expect(!detector.detect(malformed).contains(where: { $0.tool == .json }))

        let unquotedKey = "{bad: true}"
        #expect(!detector.detect(unquotedKey).contains(where: { $0.tool == .json }))
    }

    @Test func detectsBase64DataURI() throws {
        let dataURI = "data:image/png;base64,iVBORw0KGgo="
        let top = try #require(detector.topMatch(dataURI))
        #expect(top.tool == .base64)
        #expect(top.badge == "Data URI")
        #expect(top.confidence >= 95)
    }

    @Test func detectsHexColorsAcrossSupportedLengths() throws {
        for sample in ["#ff5733", "#0af", "#11223344"] {
            let top = try #require(detector.topMatch(sample))
            #expect(top.tool == .colorAndContrast)
            #expect(top.badge == "Color")
        }
    }

    @Test func detectsCSSRGBAndHSLColors() throws {
        let rgb = try #require(detector.topMatch("rgb(255, 128, 0)"))
        #expect(rgb.tool == .colorAndContrast)
        #expect(rgb.badge == "Color")

        let hsl = try #require(detector.topMatch("hsl(210, 50%, 40%)"))
        #expect(hsl.tool == .colorAndContrast)
        #expect(hsl.badge == "Color")
    }

    @Test func rejectsInvalidHexAndOutOfRangeCSSColors() {
        #expect(!detector.detect("#GGGGGG").contains(where: { $0.tool == .colorAndContrast }))
        #expect(!detector.detect("rgb(999, 0, 0)").contains(where: { $0.tool == .colorAndContrast }))
        #expect(!detector.detect("hsl(450, 50%, 50%)").contains(where: { $0.tool == .colorAndContrast }))
    }

    @Test func detectsUUIDv4() throws {
        let uuidV4 = "550e8400-e29b-41d4-a716-446655440000"
        let top = try #require(detector.topMatch(uuidV4))
        #expect(top.tool == .uuidAndSecrets)
        #expect(top.badge == "UUID v4")
    }

    @Test func detectsUUIDv7() throws {
        let uuidV7 = "01941234-5678-7abc-8def-0123456789ab"
        let top = try #require(detector.topMatch(uuidV7))
        #expect(top.tool == .uuidAndSecrets)
        #expect(top.badge == "UUID v7")
    }

    @Test func detectsCrockfordULIDAndRejectsInvalidULID() throws {
        let ulid = "01ARZ3NDEKTSV4RRFFQ69G5FAV"
        let top = try #require(detector.topMatch(ulid))
        #expect(top.tool == .uuidAndSecrets)
        #expect(top.badge == "ULID")

        // '8' as leading char and 'I'/'L'/'O'/'U' violate Crockford ULID rules.
        let invalidULID = "81ILOUDEKTSV4RRFFQ69G5FAV0"
        #expect(!detector.detect(invalidULID).contains(where: { $0.tool == .uuidAndSecrets }))
    }

    @Test func detectsAbsoluteURLPercentEncodedStringAndStandaloneQuery() throws {
        let absoluteURL = try #require(detector.topMatch("https://example.com/api?a=1"))
        #expect(absoluteURL.tool == .url)

        let percentEncoded = try #require(detector.topMatch("hello%20world%21"))
        #expect(percentEncoded.tool == .url)

        let standaloneQuery = try #require(detector.topMatch("page=2&sort=desc"))
        #expect(standaloneQuery.tool == .url)
    }

    @Test func detectsISO8601Timestamp() throws {
        let iso = try #require(detector.topMatch("2026-12-22T07:00:00Z"))
        #expect(iso.tool == .timestampAndCron)
        #expect(iso.badge == "ISO-8601")
    }

    @Test func detectsUnixTimestampsAcrossAllFourPrecisions() throws {
        let seconds = try #require(detector.topMatch("1735000000"))
        #expect(seconds.tool == .timestampAndCron)
        #expect(seconds.reason.contains("seconds"))

        let milliseconds = try #require(detector.topMatch("1735000000123"))
        #expect(milliseconds.tool == .timestampAndCron)
        #expect(milliseconds.reason.contains("milliseconds"))

        let microseconds = try #require(detector.topMatch("1735000000123456"))
        #expect(microseconds.tool == .timestampAndCron)
        #expect(microseconds.reason.contains("microseconds"))

        let nanoseconds = try #require(detector.topMatch("1735000000123456789"))
        #expect(nanoseconds.tool == .timestampAndCron)
        #expect(nanoseconds.reason.contains("nanoseconds"))
    }

    @Test func doesNotFalselyDetectShortPlainIntegersAsUnixTimestamp() {
        #expect(!detector.detect("2026").contains(where: { $0.tool == .timestampAndCron }))
        #expect(!detector.detect("12345").contains(where: { $0.tool == .timestampAndCron }))
    }

    @Test func detectsValidFiveFieldCronExpressions() throws {
        let everyFiveMin = try #require(detector.topMatch("*/5 * * * *"))
        #expect(everyFiveMin.tool == .timestampAndCron)
        #expect(everyFiveMin.badge == "Cron")

        let weekdayMorning = try #require(detector.topMatch("0 9 * * 1-5"))
        #expect(weekdayMorning.tool == .timestampAndCron)
        #expect(weekdayMorning.badge == "Cron")
    }

    @Test func doesNotFalselyDetectFivePlainEnglishWordsAsCron() {
        let plainWords = "hello world this is text"
        #expect(!detector.detect(plainWords).contains(where: { $0.tool == .timestampAndCron }))
    }

    @Test func detectsPrefixedBinaryOctalAndHexNumberBases() throws {
        let binary = try #require(detector.topMatch("0b1010_1100"))
        #expect(binary.tool == .numberBase)

        let octal = try #require(detector.topMatch("0o755"))
        #expect(octal.tool == .numberBase)

        let hex = try #require(detector.topMatch("0xDEADBEEF"))
        #expect(hex.tool == .numberBase)
    }

    @Test func detectsAllFiveCryptographicHashAlgorithms() throws {
        let hashes: [(digest: String, expectedBadge: String)] = [
            ("d41d8cd98f00b204e9800998ecf8427e", "MD5 Hash"),
            ("da39a3ee5e6b4b0d3255bfef95601890afd80709", "SHA-1 Hash"),
            ("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "SHA-256 Hash"),
            ("38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b", "SHA-384 Hash"),
            ("cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e", "SHA-512 Hash")
        ]

        for entry in hashes {
            let top = try #require(detector.topMatch(entry.digest))
            #expect(top.tool == .hashAndChecksum)
            #expect(top.badge == entry.expectedBadge)
        }
    }

    @Test func detectsSQLStatement() throws {
        let sql = "SELECT id, email FROM users WHERE active = 1;"
        let top = try #require(detector.topMatch(sql))
        #expect(top.tool == .sqlAndText)
        #expect(top.badge == "SQL")
    }

    @Test func detectsXMLYAMLAndCSVForFormatConverter() throws {
        let xml = try #require(detector.topMatch(#"<?xml version="1.0"?><root><item>1</item></root>"#))
        #expect(xml.tool == .formatConverter)
        #expect(xml.badge == "XML")

        let yaml = try #require(detector.topMatch("name: PocketKit\nversion: 0.4"))
        #expect(yaml.tool == .formatConverter)
        #expect(yaml.badge == "YAML")

        let csv = try #require(detector.topMatch("id,name,role\n1,Omar,Dev\n2,Alex,QA"))
        #expect(csv.tool == .formatConverter)
        #expect(csv.badge == "CSV")
    }

    @Test func detectsHTMLEntitiesAndEscapedStrings() throws {
        let htmlEntities = try #require(detector.topMatch("&lt;div&gt;Hello &amp; welcome&lt;/div&gt;"))
        #expect(htmlEntities.tool == .escapeAndUnicode)
        #expect(htmlEntities.badge == "Escaped Text")

        let escaped = try #require(detector.topMatch(#"Line 1\nLine 2\t\u0021"#))
        #expect(escaped.tool == .escapeAndUnicode)
        #expect(escaped.badge == "Escaped Text")
    }

    @Test func detectsValidBase64TextAndRejectsPlainEnglishWord() throws {
        let encoded = "UG9ja2V0S2l0IGlzIDEwMCUgb2ZmbGluZSE="
        let top = try #require(detector.topMatch(encoded))
        #expect(top.tool == .base64)
        #expect(top.badge == "Base64")

        #expect(!detector.detect("internationalization").contains(where: { $0.tool == .base64 }))
    }

    @Test func detectsRegexLiteralAndRejectsMacOSFilePath() throws {
        let regex = try #require(detector.topMatch(#"/^\d{3}-\d{4}$/gi"#))
        #expect(regex.tool == .regexLab)
        #expect(regex.badge == "Regex")
        #expect(regex.reason.contains("gi"))

        let macPath = "/Users/maruf/Downloads/PocketKit"
        #expect(!detector.detect(macPath).contains(where: { $0.tool == .regexLab }))
    }

    @Test func deduplicatesToolsSortsByDescendingConfidenceAndRespectsLimit() {
        // Matches percent-encoded URL (87), SQL SELECT (85), and HTML entity (82).
        let multiMatchInput = "SELECT name, '&amp;' AS sym FROM items WHERE tag = 'a%20b';"
        let allDetections = detector.detect(multiMatchInput, limit: 4)

        #expect(allDetections.count == 3)

        // At most one entry per DeveloperTool.
        let uniqueTools = Set(allDetections.map(\.tool))
        #expect(uniqueTools.count == allDetections.count)

        // Strictly non-increasing confidence order.
        for idx in 1..<allDetections.count {
            #expect(allDetections[idx - 1].confidence >= allDetections[idx].confidence)
        }

        // Respects limit cap.
        let cappedTwo = detector.detect(multiMatchInput, limit: 2)
        #expect(cappedTwo.count == 2)
        #expect(cappedTwo == Array(allDetections.prefix(2)))

        #expect(detector.detect(multiMatchInput, limit: 1).count == 1)
        #expect(detector.detect(multiMatchInput, limit: 0).isEmpty)
    }
}

// MARK: - Workspace ViewModel Tests

@Suite("DeveloperToolsWorkspaceViewModel Isolation & Smart Paste")
@MainActor
struct DeveloperToolsWorkspaceViewModelTests {

    @Test func initialStateDefaultsToJSONWithEmptyBuffer() {
        let vm = DeveloperToolsWorkspaceViewModel()
        #expect(vm.selectedTool == .json)
        #expect(vm.activeGroup == .dataAndFormats)
        #expect(vm.activeBuffer == .empty)
        #expect(vm.activeInput.isEmpty)
        #expect(vm.activeSecondaryInput.isEmpty)
        #expect(vm.activeOutput.isEmpty)
        #expect(vm.toolSearchQuery.isEmpty)
        #expect(vm.filteredTools == DeveloperTool.allCases)
        #expect(vm.topSmartPasteDetection == nil)
        #expect(vm.lastStatusMessage == nil)
    }

    @Test func perToolBuffersRemainIsolatedAcrossToolSwitches() {
        let vm = DeveloperToolsWorkspaceViewModel()

        vm.selectTool(.json)
        vm.updateInput(#"{"a":1}"#)
        vm.updateOutput("{\n  \"a\": 1\n}")
        vm.setOption("2", forKey: "indent")

        vm.selectTool(.jwtDebugger)
        vm.updateInput("eyJ.payload.sig")
        vm.updateSecondaryInput("super-secret-key")
        vm.updateOutput("decoded-claims")
        vm.setOption("HS256", forKey: "algorithm")

        vm.selectTool(.base64)
        vm.updateInput("PocketKit")
        vm.updateOutput("UG9ja2V0S2l0")
        vm.setOption("urlsafe", forKey: "variant")

        vm.selectTool(.diffInspector)
        vm.updateInput("left-version")
        vm.updateSecondaryInput("right-version")
        vm.updateOutput("diff-output")
        vm.setOption("inline", forKey: "mode")

        // Switch back and verify every single tool preserved its own isolated state.
        vm.selectTool(.json)
        #expect(vm.activeGroup == .dataAndFormats)
        #expect(vm.activeInput == #"{"a":1}"#)
        #expect(vm.activeSecondaryInput.isEmpty)
        #expect(vm.activeOutput == "{\n  \"a\": 1\n}")
        #expect(vm.option(forKey: "indent") == "2")
        #expect(vm.option(forKey: "algorithm") == nil)

        vm.selectTool(.jwtDebugger)
        #expect(vm.activeGroup == .securityAndCrypto)
        #expect(vm.activeInput == "eyJ.payload.sig")
        #expect(vm.activeSecondaryInput == "super-secret-key")
        #expect(vm.activeOutput == "decoded-claims")
        #expect(vm.option(forKey: "algorithm") == "HS256")

        vm.selectTool(.base64)
        #expect(vm.activeGroup == .webAndEncoders)
        #expect(vm.activeInput == "PocketKit")
        #expect(vm.activeOutput == "UG9ja2V0S2l0")
        #expect(vm.option(forKey: "variant") == "urlsafe")

        vm.selectTool(.diffInspector)
        #expect(vm.activeInput == "left-version")
        #expect(vm.activeSecondaryInput == "right-version")
        #expect(vm.activeOutput == "diff-output")
        #expect(vm.option(forKey: "mode") == "inline")
    }

    @Test func activeConveniencePropertiesMutateOnlySelectedTool() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.selectTool(.regexLab)
        vm.activeInput = #"\d+"#
        vm.activeSecondaryInput = "Order 42 and 99"
        vm.activeOutput = "42, 99"

        #expect(vm.buffer(for: .regexLab).input == #"\d+"#)
        #expect(vm.buffer(for: .regexLab).secondaryInput == "Order 42 and 99")
        #expect(vm.buffer(for: .regexLab).output == "42, 99")
        #expect(vm.buffer(for: .json) == .empty)
    }

    @Test func loadSamplePopulatesTargetToolAndClearsOnlyItsOutput() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("custom-json", for: .json)
        vm.updateOutput("formatted-json", for: .json)
        vm.updateInput("custom-sql", for: .sqlAndText)
        vm.updateOutput("formatted-sql", for: .sqlAndText)

        vm.loadSample(for: .sqlAndText)

        #expect(vm.buffer(for: .sqlAndText).input == DeveloperTool.sqlAndText.defaultSampleInput)
        #expect(vm.buffer(for: .sqlAndText).output.isEmpty)
        #expect(vm.buffer(for: .json).input == "custom-json")
        #expect(vm.buffer(for: .json).output == "formatted-json")
    }

    @Test func clearBufferResetsOnlyTargetedTool() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.updateInput("json-in", for: .json)
        vm.updateOutput("json-out", for: .json)
        vm.setOption("4", forKey: "indent", tool: .json)

        vm.updateInput("b64-in", for: .base64)
        vm.updateOutput("b64-out", for: .base64)

        vm.clearBuffer(for: .json)

        #expect(vm.buffer(for: .json) == .empty)
        #expect(vm.option(forKey: "indent", tool: .json) == nil)
        #expect(vm.buffer(for: .base64).input == "b64-in")
        #expect(vm.buffer(for: .base64).output == "b64-out")
    }

    @Test func swapInputAndOutputSwapsWhenOutputIsNonEmpty() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.selectTool(.base64)
        vm.updateInput("hello")
        vm.updateOutput("aGVsbG8=")

        let swapped = vm.swapInputAndOutput()
        #expect(swapped)
        #expect(vm.activeInput == "aGVsbG8=")
        #expect(vm.activeOutput == "hello")
    }

    @Test func swapInputAndOutputReturnsFalseWhenOutputIsEmpty() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.selectTool(.url)
        vm.updateInput("https://example.com")

        let swapped = vm.swapInputAndOutput()
        #expect(!swapped)
        #expect(vm.activeInput == "https://example.com")
        #expect(vm.activeOutput.isEmpty)
    }

    @Test func perToolOptionsSetUpdateAndRemoveWithNil() {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.setOption("strict", forKey: "mode", tool: .json)
        #expect(vm.option(forKey: "mode", tool: .json) == "strict")
        #expect(vm.option(forKey: "mode", tool: .url) == nil)

        vm.setOption("lenient", forKey: "mode", tool: .json)
        #expect(vm.option(forKey: "mode", tool: .json) == "lenient")

        vm.setOption(nil, forKey: "mode", tool: .json)
        #expect(vm.option(forKey: "mode", tool: .json) == nil)
    }

    @Test func analyzeAndApplySmartPasteRoutesToDetectedToolAndPreservesOtherBuffers() throws {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.selectTool(.json)
        vm.updateInput(#"{"keep":true}"#)
        vm.updateOutput("kept-output")

        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        let analyzed = vm.analyzeSmartPaste(jwt)
        #expect(vm.smartPasteInput == jwt)
        #expect(vm.topSmartPasteDetection?.tool == .jwtDebugger)
        #expect(analyzed.first?.tool == .jwtDebugger)

        let applied = try #require(vm.applySmartPaste(jwt))
        #expect(applied.tool == .jwtDebugger)
        #expect(vm.selectedTool == .jwtDebugger)
        #expect(vm.activeInput == jwt)
        #expect(vm.smartPasteDetections.isEmpty)
        #expect(vm.lastStatusMessage == "Opened in \(DeveloperTool.jwtDebugger.shortName) (\(applied.badge))")

        // Previous JSON buffer remained completely untouched.
        #expect(vm.buffer(for: .json).input == #"{"keep":true}"#)
        #expect(vm.buffer(for: .json).output == "kept-output")
    }

    @Test func applySmartPasteSupportsExplicitTargetAndHandlesUnrecognizedInput() throws {
        let vm = DeveloperToolsWorkspaceViewModel()
        vm.selectTool(.json)

        // Unrecognized plain text returns nil and does not switch tools.
        let unmatched = vm.applySmartPaste("just plain notes without format")
        #expect(unmatched == nil)
        #expect(vm.selectedTool == .json)
        #expect(vm.lastStatusMessage == nil)

        // Explicit target detection routes to the chosen secondary match.
        let multi = "SELECT name, '&amp;' AS sym FROM items WHERE tag = 'a%20b';"
        let detections = vm.analyzeSmartPaste(multi)
        let sqlDetection = try #require(detections.first(where: { $0.tool == .sqlAndText }))
        let applied = try #require(vm.applySmartPaste(multi, targetDetection: sqlDetection))
        #expect(applied == sqlDetection)
        #expect(vm.selectedTool == .sqlAndText)
        #expect(vm.activeInput == multi)
        #expect(vm.smartPasteDetections.isEmpty)
        #expect(vm.lastStatusMessage == "Opened in SQL & Text (SQL)")
    }

    @Test func searchQueryFilteringClearSmartPasteAndResetAllBuffers() {
        let vm = DeveloperToolsWorkspaceViewModel()

        vm.toolSearchQuery = "wcag"
        #expect(vm.filteredTools.first == .colorAndContrast)

        vm.toolSearchQuery = ""
        #expect(vm.filteredTools.count == 14)

        vm.updateInput("sample-json", for: .json)
        vm.updateInput("#2563EB", for: .colorAndContrast)
        vm.analyzeSmartPaste("#2563EB")
        #expect(!vm.smartPasteInput.isEmpty)
        #expect(!vm.smartPasteDetections.isEmpty)

        vm.clearSmartPaste()
        #expect(vm.smartPasteInput.isEmpty)
        #expect(vm.smartPasteDetections.isEmpty)

        vm.applySmartPaste("#2563EB")
        #expect(vm.lastStatusMessage != nil)
        #expect(!vm.buffers.isEmpty)

        vm.resetAllBuffers()
        #expect(vm.buffers.isEmpty)
        #expect(vm.activeBuffer == .empty)
        #expect(vm.smartPasteInput.isEmpty)
        #expect(vm.smartPasteDetections.isEmpty)
        #expect(vm.lastStatusMessage == nil)
    }
}
