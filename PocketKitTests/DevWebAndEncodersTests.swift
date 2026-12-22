//
//  DevWebAndEncodersTests.swift
//  PocketKitTests
//

import Foundation
import Testing
@testable import PocketKitCore

// MARK: - Base64, Data URI & Hex Engine Tests

@Suite("DevEncodingService Tests")
struct DevEncodingServiceTests {
    private let service = DevEncodingService.shared

    // MARK: Base64

    @Test("Base64 round-trips ASCII and empty strings")
    func base64RoundTripASCIIAndEmpty() throws {
        let emptyEncoded = service.encodeBase64(text: "")
        #expect(emptyEncoded == "")

        let emptyDecodedData = try service.decodeBase64ToData("")
        #expect(emptyDecodedData.isEmpty)

        let emptyDecodedText = try service.decodeBase64ToText("")
        #expect(emptyDecodedText == "")

        let sample = "Hello, PocketKit!"
        let encoded = service.encodeBase64(text: sample)
        let expectedEncoded = "SGVsbG8sIFBvY2tldEtpdCE="
        #expect(encoded == expectedEncoded)

        let decodedText = try service.decodeBase64ToText(encoded)
        #expect(decodedText == sample)

        let decodedData = try service.decodeBase64ToData(encoded)
        let expectedData = Data(sample.utf8)
        #expect(decodedData == expectedData)
    }

    @Test("Base64 round-trips multi-byte Bengali, emoji, and raw binary data")
    func base64RoundTripMultibyteAndBinary() throws {
        let bengali = "বাংলা পকেটকিট"
        let encodedBengali = service.encodeBase64(text: bengali)
        let decodedBengali = try service.decodeBase64ToText(encodedBengali)
        #expect(decodedBengali == bengali)

        let emoji = "🚀🔧"
        let encodedEmoji = service.encodeBase64(text: emoji)
        let decodedEmoji = try service.decodeBase64ToText(encodedEmoji)
        #expect(decodedEmoji == emoji)

        let rawBytes = Data([0x00, 0x01, 0x7F, 0x80, 0xFE, 0xFF])
        let encodedBinary = service.encodeBase64(data: rawBytes)
        let decodedBinary = try service.decodeBase64ToData(encodedBinary)
        #expect(decodedBinary == rawBytes)
    }

    @Test("Base64 standard variant emits '+', '/', and '=' padding")
    func base64StandardVariantCharacters() {
        let twoBytes = Data([0xFB, 0xFF])
        let standardOptions = Base64EncodeOptions(variant: .standard, omitPadding: false)
        let encodedTwo = service.encodeBase64(data: twoBytes, options: standardOptions)
        #expect(encodedTwo == "+/8=")

        let threeBytes = Data([0xFB, 0xEF, 0xFF])
        let encodedThree = service.encodeBase64(data: threeBytes, options: standardOptions)
        #expect(encodedThree == "++//")
    }

    @Test("Base64 URL-safe variant and omitPadding option")
    func base64URLSafeAndOmitPadding() {
        let twoBytes = Data([0xFB, 0xFF])
        let urlSafePadded = service.encodeBase64(
            data: twoBytes,
            options: Base64EncodeOptions(variant: .urlSafe, omitPadding: false)
        )
        #expect(urlSafePadded == "-_8=")

        let urlSafeUnpadded = service.encodeBase64(
            data: twoBytes,
            options: Base64EncodeOptions(variant: .urlSafe, omitPadding: true)
        )
        #expect(urlSafeUnpadded == "-_8")

        let singleByte = Data([0xFB])
        let standardUnpadded = service.encodeBase64(
            data: singleByte,
            options: Base64EncodeOptions(variant: .standard, omitPadding: true)
        )
        #expect(standardUnpadded == "+w")
    }

    @Test("Base64 MIME wrapped variant wraps lines at 76 characters")
    func base64MIMEWrappedAt76Chars() throws {
        let rawData = Data(repeating: 0x41, count: 90)
        let mimeOptions = Base64EncodeOptions(variant: .mimeWrapped, omitPadding: false)
        let wrapped = service.encodeBase64(data: rawData, options: mimeOptions)
        let lines = wrapped.components(separatedBy: "\n")

        #expect(lines.count == 2)
        #expect(lines[0].count == 76)
        #expect(lines[1].count == 44)

        let decoded = try service.decodeBase64ToData(wrapped)
        #expect(decoded == rawData)
    }

    @Test("Base64 tolerant decode accepts whitespace and unpadded URL-safe lengths mod 4 == 2 and 3")
    func base64TolerantDecodeWhitespaceAndUnpadded() throws {
        let withWhitespace = "  SGVs\r\n bG8s \tIFBvY2tldEtpdCE=  "
        let decodedText = try service.decodeBase64ToText(withWhitespace)
        #expect(decodedText == "Hello, PocketKit!")

        let mod2Decoded = try service.decodeBase64ToData("-w")
        let expectedMod2 = Data([0xFB])
        #expect(mod2Decoded == expectedMod2)

        let mod3Decoded = try service.decodeBase64ToData("-_8")
        let expectedMod3 = Data([0xFB, 0xFF])
        #expect(mod3Decoded == expectedMod3)
    }

    @Test("Base64 tolerant decode strips optional data:...;base64, prefix")
    func base64TolerantDecodeStripsDataURIPrefix() throws {
        let decodedText = try service.decodeBase64ToText("data:text/plain;base64,SGVsbG8=")
        #expect(decodedText == "Hello")

        let decodedPNG = try service.decodeBase64ToData("DATA:image/png;charset=utf-8;base64,iVBORw==")
        let expectedPNG = Data([0x89, 0x50, 0x4E, 0x47])
        #expect(decodedPNG == expectedPNG)
    }

    @Test("Base64 decode rejects len % 4 == 1, illegal characters, and invalid padding")
    func base64DecodeRejectsInvalidInputs() {
        let invalidInputs: [String] = [
            "A",
            "ABCDE",
            "SGVs$G8=",
            "SGVsbG8!",
            "SG===",
            "SG=A"
        ]

        for input in invalidInputs {
            do {
                _ = try service.decodeBase64ToData(input)
                Issue.record("Expected invalidBase64 error for input: \(input)")
            } catch let error as DevEncodingError {
                if case .invalidBase64 = error {
                    // Expected error case
                } else {
                    Issue.record("Expected .invalidBase64 for \(input), got \(error)")
                }
            } catch {
                Issue.record("Unexpected error type for \(input): \(error)")
            }
        }
    }

    @Test("Base64 text decode rejects non-UTF-8 raw bytes with .invalidUTF8")
    func base64DecodeToTextRejectsInvalidUTF8() throws {
        let nonUTF8 = Data([0xFF, 0xFE, 0xFD])
        let encoded = service.encodeBase64(data: nonUTF8)

        let decodedBytes = try service.decodeBase64ToData(encoded)
        #expect(decodedBytes == nonUTF8)

        #expect(throws: DevEncodingError.invalidUTF8) {
            _ = try service.decodeBase64ToText(encoded)
        }
    }

    // MARK: Magic-Byte MIME Detection & Data URI

    @Test("MIME detection recognizes PNG, JPEG, GIF, and WebP magic bytes")
    func detectMIMETypeImageMagicBytes() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        let gif = Data("GIF89a\u{01}\u{00}".utf8)
        let webp = Data("RIFF\u{24}\u{00}\u{00}\u{00}WEBP".utf8)

        #expect(service.detectMIMEType(for: png) == "image/png")
        #expect(service.detectMIMEType(for: jpeg) == "image/jpeg")
        #expect(service.detectMIMEType(for: gif) == "image/gif")
        #expect(service.detectMIMEType(for: webp) == "image/webp")
    }

    @Test("MIME detection recognizes PDF, ZIP, GZIP, and inline SVG signatures")
    func detectMIMETypeDocumentArchiveAndSVG() {
        let pdf = Data("%PDF-1.7\n".utf8)
        let zip = Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00])
        let gzip = Data([0x1F, 0x8B, 0x08, 0x00])
        let inlineSVG = Data("  <svg xmlns=\"http://www.w3.org/2000/svg\"></svg>".utf8)
        let xmlSVG = Data("<?xml version=\"1.0\"?><svg viewBox=\"0 0 10 10\"></svg>".utf8)

        #expect(service.detectMIMEType(for: pdf) == "application/pdf")
        #expect(service.detectMIMEType(for: zip) == "application/zip")
        #expect(service.detectMIMEType(for: gzip) == "application/gzip")
        #expect(service.detectMIMEType(for: inlineSVG) == "image/svg+xml")
        #expect(service.detectMIMEType(for: xmlSVG) == "image/svg+xml")
    }

    @Test("MIME detection falls back to file extensions and application/octet-stream")
    func detectMIMETypeExtensionAndBinaryFallback() {
        let plainBytes = Data("{\"ok\":true}".utf8)

        #expect(service.detectMIMEType(for: plainBytes, fileExtension: "json") == "application/json")
        #expect(service.detectMIMEType(for: plainBytes, fileExtension: ".CSV") == "text/csv")
        #expect(service.detectMIMEType(for: plainBytes, fileExtension: "css") == "text/css")

        let unknownBinary = Data([0x01, 0x02, 0x03, 0x04, 0x05])
        #expect(service.detectMIMEType(for: unknownBinary) == "application/octet-stream")
        #expect(service.detectMIMEType(for: unknownBinary, fileExtension: "unknownext") == "application/octet-stream")
    }

    @Test("Data URI round-trips Base64 image with metadata and byteCount")
    func dataURIRoundTripBase64Image() throws {
        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let uri = service.encodeDataURI(data: pngBytes)
        #expect(uri.hasPrefix("data:image/png;base64,"))

        let decoded = try service.decodeDataURI(uri)
        #expect(decoded.mimeType == "image/png")
        #expect(decoded.isBase64 == true)
        #expect(decoded.isImage == true)
        #expect(decoded.byteCount == pngBytes.count)
        #expect(decoded.data == pngBytes)
    }

    @Test("Data URI decodes non-Base64 percent-encoded text payload")
    func dataURIDecodePercentEncodedText() throws {
        let decoded = try service.decodeDataURI("data:text/plain,Hello%20World%21")
        let decodedText = String(data: decoded.data, encoding: .utf8)

        #expect(decoded.mimeType == "text/plain")
        #expect(decoded.isBase64 == false)
        #expect(decoded.isImage == false)
        #expect(decoded.byteCount == 12)
        #expect(decodedText == "Hello World!")
    }

    @Test("Data URI defaults omitted MIME type per RFC 2397")
    func dataURIDecodeOmittedMIMETypeDefaults() throws {
        let plainDefault = try service.decodeDataURI("data:,Hello%20RFC")
        let plainText = String(data: plainDefault.data, encoding: .utf8)
        #expect(plainDefault.mimeType == "text/plain;charset=US-ASCII")
        #expect(plainDefault.isBase64 == false)
        #expect(plainText == "Hello RFC")

        let base64Default = try service.decodeDataURI("data:;base64,SGVsbG8=")
        let base64Text = String(data: base64Default.data, encoding: .utf8)
        #expect(base64Default.mimeType == "text/plain;charset=US-ASCII")
        #expect(base64Default.isBase64 == true)
        #expect(base64Text == "Hello")

        let paramOnly = try service.decodeDataURI("data:;charset=utf-8,Hi")
        let paramText = String(data: paramOnly.data, encoding: .utf8)
        #expect(paramOnly.mimeType == "text/plain;charset=utf-8")
        #expect(paramText == "Hi")
    }

    @Test("Data URI decode rejects malformed or non-data strings with .invalidDataURI")
    func dataURIDecodeRejectsMalformedInputs() {
        let malformedInputs: [String] = [
            "https://example.com/file.png",
            "data:text/plain;base64",
            "data:text/plain,Invalid%2GPercent",
            ""
        ]

        for input in malformedInputs {
            do {
                _ = try service.decodeDataURI(input)
                Issue.record("Expected invalidDataURI error for input: \(input)")
            } catch let error as DevEncodingError {
                if case .invalidDataURI = error {
                    // Expected error case
                } else {
                    Issue.record("Expected .invalidDataURI for \(input), got \(error)")
                }
            } catch {
                Issue.record("Unexpected error type for \(input): \(error)")
            }
        }
    }

    // MARK: Hex & Hex Dump

    @Test("Hex encode supports all four separator styles in lowercase and uppercase")
    func hexEncodeAllSeparatorStyles() {
        let sample = Data([0x48, 0x65, 0xFF])

        let noneLower = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: false, separator: .none))
        let noneUpper = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: true, separator: .none))
        let spaceLower = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: false, separator: .space))
        let spaceUpper = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: true, separator: .space))
        let colonLower = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: false, separator: .colon))
        let colonUpper = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: true, separator: .colon))
        let prefixLower = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: false, separator: .bytePrefix))
        let prefixUpper = service.encodeHex(data: sample, options: HexFormatOptions(uppercase: true, separator: .bytePrefix))

        #expect(noneLower == "4865ff")
        #expect(noneUpper == "4865FF")
        #expect(spaceLower == "48 65 ff")
        #expect(spaceUpper == "48 65 FF")
        #expect(colonLower == "48:65:ff")
        #expect(colonUpper == "48:65:FF")
        #expect(prefixLower == "0x48, 0x65, 0xff")
        #expect(prefixUpper == "0x48, 0x65, 0xFF")
        #expect(service.encodeHex(data: Data()) == "")
    }

    @Test("Hex decode handles mixed separators, 0x prefixes, whitespace, and Unicode round-trip")
    func hexDecodeTolerantAndRoundTrip() throws {
        let mixed = "  0x48, 0X65:6C-6c\n\t 6f  "
        let decodedText = try service.decodeHexToText(mixed)
        #expect(decodedText == "Hello")

        let unicodeSample = "বাংলা 🚀"
        let encodedUnicode = service.encodeHex(
            text: unicodeSample,
            options: HexFormatOptions(uppercase: true, separator: .space)
        )
        let decodedUnicode = try service.decodeHexToText(encodedUnicode)
        #expect(decodedUnicode == unicodeSample)
    }

    @Test("Hex decode rejects odd digits, non-hex characters, empty 0x prefix, and invalid UTF-8")
    func hexDecodeRejectsInvalidInputs() {
        let invalidHexInputs: [String] = [
            "486",
            "48 GG",
            "0x",
            "0x, 48",
            "ZZZZ"
        ]

        for input in invalidHexInputs {
            do {
                _ = try service.decodeHexToData(input)
                Issue.record("Expected invalidHex error for input: \(input)")
            } catch let error as DevEncodingError {
                if case .invalidHex = error {
                    // Expected error case
                } else {
                    Issue.record("Expected .invalidHex for \(input), got \(error)")
                }
            } catch {
                Issue.record("Unexpected error type for \(input): \(error)")
            }
        }

        #expect(throws: DevEncodingError.invalidUTF8) {
            _ = try service.decodeHexToText("FF FE FD")
        }
    }

    @Test("Hex dump formats canonical 8-digit offsets, mid-gap spacing, ASCII column, and multi-line offsets")
    func formatHexDumpCanonicalOutput() {
        #expect(service.formatHexDump(data: Data()) == "")

        let shortData = Data([0x48, 0x65, 0x6C, 0x6C, 0x6F, 0x00, 0xFF])
        let shortDump = service.formatHexDump(data: shortData, bytesPerLine: 16)
        #expect(shortDump.hasPrefix("00000000  48 65 6c 6c 6f 00 ff"))
        #expect(shortDump.hasSuffix("  |Hello..|"))

        let multiLineBytes = Data("ABCDEFGHIJKLMNOPQRST".utf8)
        let multiDump = service.formatHexDump(data: multiLineBytes, bytesPerLine: 16)
        let lines = multiDump.components(separatedBy: "\n")

        #expect(lines.count == 2)
        let expectedLine0 = "00000000  41 42 43 44 45 46 47 48  49 4a 4b 4c 4d 4e 4f 50  |ABCDEFGHIJKLMNOP|"
        #expect(lines[0] == expectedLine0)
        #expect(lines[1].hasPrefix("00000010  51 52 53 54"))
        #expect(lines[1].hasSuffix("  |QRST|"))
    }
}

// MARK: - URL & Query Inspector Tests

@Suite("DevURLInspectorService Tests")
struct DevURLInspectorServiceTests {
    private let service = DevURLInspectorService.shared

    // MARK: Parsing

    @Test("Parse extracts all components from a full URL")
    func parseFullURLAllComponents() throws {
        let input = "https://dev:secret@api.example.com:8443/v1/items?q=hello+world&page=2#results"
        let parsed = try service.parse(input)

        #expect(parsed.scheme == "https")
        #expect(parsed.user == "dev")
        #expect(parsed.password == "secret")
        #expect(parsed.host == "api.example.com")
        #expect(parsed.port == 8443)
        #expect(parsed.path == "/v1/items")
        #expect(parsed.fragment == "results")
        #expect(parsed.isQueryOnly == false)
        #expect(parsed.queryItems.count == 2)

        #expect(parsed.queryItems[0].name == "q")
        #expect(parsed.queryItems[0].value == "hello world")
        #expect(parsed.queryItems[0].isEnabled == true)

        #expect(parsed.queryItems[1].name == "page")
        #expect(parsed.queryItems[1].value == "2")
        #expect(parsed.queryItems[1].isEnabled == true)
    }

    @Test("Parse preserves query order, duplicate keys, and empty or bare values")
    func parsePreservesOrderDuplicatesAndEmptyValues() throws {
        let input = "https://example.com/list?tag=swift&tag=macos&flag=&bare&tag=pocketkit"
        let parsed = try service.parse(input)

        let names: [String] = parsed.queryItems.map { $0.name }
        let values: [String] = parsed.queryItems.map { $0.value }
        let expectedNames: [String] = ["tag", "tag", "flag", "bare", "tag"]
        let expectedValues: [String] = ["swift", "macos", "", "", "pocketkit"]

        #expect(names == expectedNames)
        #expect(values == expectedValues)
    }

    @Test("Parse decodes '+' as space and percent-encoded UTF-8 Unicode query values")
    func parseDecodesPlusAndUnicodeQueryValues() throws {
        let input = "https://example.com/search?text=hello+world&bn=%E0%A6%AC%E0%A6%BE%E0%A6%82%E0%A6%B2%E0%A6%BE&emoji=%F0%9F%9A%80"
        let parsed = try service.parse(input)

        #expect(parsed.queryItems.count == 3)
        #expect(parsed.queryItems[0].value == "hello world")
        #expect(parsed.queryItems[1].value == "বাংলা")
        #expect(parsed.queryItems[2].value == "🚀")
    }

    @Test("Parse handles schemeless domain and localhost:port URLs")
    func parseSchemelessURLs() throws {
        let domainParsed = try service.parse("example.com/search?q=pocketkit#top")
        #expect(domainParsed.scheme == "")
        #expect(domainParsed.host == "example.com")
        #expect(domainParsed.port == nil)
        #expect(domainParsed.path == "/search")
        #expect(domainParsed.fragment == "top")
        #expect(domainParsed.isQueryOnly == false)
        #expect(domainParsed.queryItems.count == 1)
        #expect(domainParsed.queryItems[0].name == "q")
        #expect(domainParsed.queryItems[0].value == "pocketkit")

        let localhostParsed = try service.parse("localhost:3000/api/v2")
        #expect(localhostParsed.scheme == "")
        #expect(localhostParsed.host == "localhost")
        #expect(localhostParsed.port == 3000)
        #expect(localhostParsed.path == "/api/v2")
        #expect(localhostParsed.isQueryOnly == false)
    }

    @Test("Parse recognizes standalone query strings with and without leading '?'")
    func parseStandaloneQueryStrings() throws {
        let withQuestion = try service.parse("?a=1&b=2#sec")
        #expect(withQuestion.isQueryOnly == true)
        #expect(withQuestion.scheme == "")
        #expect(withQuestion.host == "")
        #expect(withQuestion.path == "")
        #expect(withQuestion.fragment == "sec")
        #expect(withQuestion.queryItems.count == 2)
        #expect(withQuestion.queryItems[0].name == "a")
        #expect(withQuestion.queryItems[0].value == "1")
        #expect(withQuestion.queryItems[1].name == "b")
        #expect(withQuestion.queryItems[1].value == "2")

        let withoutQuestion = try service.parse("a=1&b=2")
        #expect(withoutQuestion.isQueryOnly == true)
        #expect(withoutQuestion.queryItems.count == 2)
        #expect(withoutQuestion.queryItems[0].name == "a")
        #expect(withoutQuestion.queryItems[1].value == "2")
    }

    @Test("Parse handles relative paths, IPv6 authorities, and opaque schemes")
    func parseRelativePathIPv6AndOpaqueScheme() throws {
        let relative = try service.parse("/v1/items?page=3#top")
        #expect(relative.scheme == "")
        #expect(relative.host == "")
        #expect(relative.path == "/v1/items")
        #expect(relative.fragment == "top")
        #expect(relative.isQueryOnly == false)
        #expect(relative.queryItems.count == 1)
        #expect(relative.queryItems[0].value == "3")

        let ipv6 = try service.parse("http://[::1]:8080/health")
        #expect(ipv6.scheme == "http")
        #expect(ipv6.host == "[::1]")
        #expect(ipv6.port == 8080)
        #expect(ipv6.path == "/health")

        let mailto = try service.parse("mailto:dev@example.com?subject=Hello%20World")
        #expect(mailto.scheme == "mailto")
        #expect(mailto.path == "dev@example.com")
        #expect(mailto.queryItems.count == 1)
        #expect(mailto.queryItems[0].name == "subject")
        #expect(mailto.queryItems[0].value == "Hello World")
    }

    @Test("Parse throws .emptyInput for empty and whitespace-only strings")
    func parseEmptyThrowsEmptyInput() {
        #expect(throws: DevURLInspectorError.emptyInput) {
            _ = try service.parse("")
        }
        #expect(throws: DevURLInspectorError.emptyInput) {
            _ = try service.parse("   \t\n  ")
        }
    }

    @Test("Parse throws .invalidURL for malformed URL inputs")
    func parseMalformedThrowsInvalidURL() {
        let malformedInputs: [String] = [
            "not a valid url",
            "https://",
            "9invalid://example.com",
            "https://example.com:99999/test",
            "https://[::1/broken"
        ]

        for input in malformedInputs {
            do {
                _ = try service.parse(input)
                Issue.record("Expected invalidURL error for input: \(input)")
            } catch let error as DevURLInspectorError {
                if case .invalidURL = error {
                    // Expected error case
                } else {
                    Issue.record("Expected .invalidURL for \(input), got \(error)")
                }
            } catch {
                Issue.record("Unexpected error type for \(input): \(error)")
            }
        }
    }

    // MARK: Building

    @Test("BuildURL round-trips a parsed full URL cleanly")
    func buildURLRoundTripFullURL() throws {
        let originalPlus = "https://dev:secret@api.example.com:8443/v1/items?q=hello+world&page=2#results"
        let parsed = try service.parse(originalPlus)

        let rebuiltWithPlus = service.buildURL(from: parsed, encodeSpaceAsPlusInQuery: true)
        #expect(rebuiltWithPlus == originalPlus)

        let rebuiltWithPercent = service.buildURL(from: parsed, encodeSpaceAsPlusInQuery: false)
        let expectedPercent = "https://dev:secret@api.example.com:8443/v1/items?q=hello%20world&page=2#results"
        #expect(rebuiltWithPercent == expectedPercent)
    }

    @Test("BuildURL omits disabled query items without deleting them from the model")
    func buildURLOmitsDisabledItems() {
        let items: [DevURLQueryItem] = [
            DevURLQueryItem(name: "env", value: "prod", isEnabled: true),
            DevURLQueryItem(name: "debug", value: "1", isEnabled: false),
            DevURLQueryItem(name: "page", value: "5", isEnabled: true)
        ]
        let parsed = DevParsedURL(
            scheme: "https",
            host: "api.example.com",
            path: "/items",
            queryItems: items
        )

        let rebuilt = service.buildURL(from: parsed)
        #expect(rebuilt == "https://api.example.com/items?env=prod&page=5")
        #expect(parsed.queryItems.count == 3)
        #expect(parsed.queryItems[1].isEnabled == false)
    }

    @Test("BuildURL percent-encodes reserved characters and Unicode in keys and values")
    func buildURLPercentEncodesReservedAndUnicode() throws {
        let items: [DevURLQueryItem] = [
            DevURLQueryItem(name: "k&1=a", value: "x&y=z#1+2%3 hello"),
            DevURLQueryItem(name: "lang", value: "বাংলা 🚀")
        ]
        let parsed = DevParsedURL(
            scheme: "https",
            host: "example.com",
            path: "/encode",
            queryItems: items
        )

        let rebuilt = service.buildURL(from: parsed, encodeSpaceAsPlusInQuery: false)
        #expect(rebuilt.contains("k%261%3Da="))
        #expect(rebuilt.contains("x%26y%3Dz%231%2B2%253%20hello"))

        let reparsed = try service.parse(rebuilt)
        #expect(reparsed.queryItems.count == 2)
        #expect(reparsed.queryItems[0].name == "k&1=a")
        #expect(reparsed.queryItems[0].value == "x&y=z#1+2%3 hello")
        #expect(reparsed.queryItems[1].name == "lang")
        #expect(reparsed.queryItems[1].value == "বাংলা 🚀")
    }

    @Test("BuildURL distinguishes space encoding modes while preserving literal '+' as %2B")
    func buildURLSpaceAsPlusToggle() {
        let parsed = DevParsedURL(
            scheme: "https",
            host: "example.com",
            path: "/search",
            queryItems: [DevURLQueryItem(name: "expr", value: "1 + 2")]
        )

        let percentSpaces = service.buildURL(from: parsed, encodeSpaceAsPlusInQuery: false)
        let plusSpaces = service.buildURL(from: parsed, encodeSpaceAsPlusInQuery: true)

        #expect(percentSpaces == "https://example.com/search?expr=1%20%2B%202")
        #expect(plusSpaces == "https://example.com/search?expr=1+%2B+2")
    }

    @Test("BuildURL formats query-only models with and without fragments")
    func buildURLQueryOnlyMode() {
        let withFragment = DevParsedURL(
            queryItems: [
                DevURLQueryItem(name: "a", value: "1"),
                DevURLQueryItem(name: "b", value: "two words")
            ],
            fragment: "summary",
            isQueryOnly: true
        )
        let builtWithFragment = service.buildURL(from: withFragment, encodeSpaceAsPlusInQuery: false)
        #expect(builtWithFragment == "a=1&b=two%20words#summary")

        let withoutFragment = DevParsedURL(
            queryItems: [
                DevURLQueryItem(name: "a", value: "1"),
                DevURLQueryItem(name: "b", value: "two words")
            ],
            isQueryOnly: true
        )
        let builtWithoutFragment = service.buildURL(from: withoutFragment, encodeSpaceAsPlusInQuery: true)
        #expect(builtWithoutFragment == "a=1&b=two+words")
    }

    // MARK: Standalone Query & Percent-Coding Helpers

    @Test("parseQueryString parses raw queries with optional '?' prefix")
    func parseQueryStringStandalone() {
        #expect(service.parseQueryString("").isEmpty)
        #expect(service.parseQueryString("?").isEmpty)

        let items = service.parseQueryString("?first=hello+world&dup=1&dup=2&bare")
        let names: [String] = items.map { $0.name }
        let values: [String] = items.map { $0.value }
        let expectedNames: [String] = ["first", "dup", "dup", "bare"]
        let expectedValues: [String] = ["hello world", "1", "2", ""]

        #expect(names == expectedNames)
        #expect(values == expectedValues)
    }

    @Test("buildQueryString skips disabled and empty items and honors encodeSpaceAsPlus")
    func buildQueryStringStandalone() {
        let items: [DevURLQueryItem] = [
            DevURLQueryItem(name: "", value: "", isEnabled: true),
            DevURLQueryItem(name: "skip", value: "yes", isEnabled: false),
            DevURLQueryItem(name: "q", value: "swift macos", isEnabled: true),
            DevURLQueryItem(name: "k", value: "v", isEnabled: true)
        ]

        let percentQuery = service.buildQueryString(from: items, encodeSpaceAsPlus: false)
        let plusQuery = service.buildQueryString(from: items, encodeSpaceAsPlus: true)

        #expect(percentQuery == "q=swift%20macos&k=v")
        #expect(plusQuery == "q=swift+macos&k=v")
    }

    @Test("Percent encode in .full mode preserves URL delimiters")
    func encodeFullModePreservesDelimiters() {
        let raw = "https://example.com/my path?q=hello world&x=1#section 2"
        let encoded = service.encode(raw, mode: .full)
        let expected = "https://example.com/my%20path?q=hello%20world&x=1#section%202"
        #expect(encoded == expected)
    }

    @Test("Percent encode in .component mode encodes delimiters and keeps RFC 3986 unreserved characters")
    func encodeComponentModeEncodesDelimiters() {
        let delimiters = "a/b?c=1&d=2#e+f%g h"
        let encodedDelimiters = service.encode(delimiters, mode: .component)
        let expectedDelimiters = "a%2Fb%3Fc%3D1%26d%3D2%23e%2Bf%25g%20h"
        #expect(encodedDelimiters == expectedDelimiters)

        let unreserved = "AZaz09-._~"
        let encodedUnreserved = service.encode(unreserved, mode: .component)
        #expect(encodedUnreserved == unreserved)
    }

    @Test("Percent decode handles plusAsSpace toggle and returns nil for invalid %ZZ sequences")
    func decodePercentEncodingModesAndInvalidEscape() {
        let raw = "hello+world%20%E0%A6%85"
        let decodedLiteralPlus = service.decode(raw, plusAsSpace: false)
        let decodedSpacePlus = service.decode(raw, plusAsSpace: true)
        let decodedInvalid = service.decode("bad%ZZvalue", plusAsSpace: false)

        #expect(decodedLiteralPlus == "hello+world অ")
        #expect(decodedSpacePlus == "hello world অ")
        #expect(decodedInvalid == nil)
    }
}

// MARK: - Escape & Unicode Inspector Tests

@Suite("DevEscapeService Tests")
struct DevEscapeServiceTests {
    private let service = DevEscapeService.shared

    // MARK: HTML Entities

    @Test("HTML escape encodes core special characters and keeps non-ASCII by default")
    func htmlEscapeSpecialCharacters() {
        let input = "<div data-x=\"a'b\">& বাংলা</div>"
        let escaped = service.escape(input, format: .htmlEntities, escapeNonASCII: false)
        let expected = "&lt;div data-x=&quot;a&#39;b&quot;&gt;&amp; বাংলা&lt;/div&gt;"
        #expect(escaped == expected)
    }

    @Test("HTML escape encodes non-ASCII scalars as uppercase hex entities when enabled")
    func htmlEscapeNonASCII() {
        let escaped = service.escape("Aঅ🚀", format: .htmlEntities, escapeNonASCII: true)
        #expect(escaped == "A&#x985;&#x1F680;")
    }

    @Test("HTML unescape decodes common named entities")
    func htmlUnescapeNamedEntities() {
        let input = "&amp;&lt;&gt;&quot;&apos;&nbsp;&copy;&mdash;&euro;&rarr;"
        let unescaped = service.unescape(input, format: .htmlEntities)
        let expected = "&<>\"'\u{00A0}\u{00A9}\u{2014}\u{20AC}\u{2192}"
        #expect(unescaped == expected)
    }

    @Test("HTML unescape decodes decimal and lowercase/uppercase hex numeric entities")
    func htmlUnescapeNumericEntities() {
        let input = "&#2437;-&#x1F680;-&#X985;"
        let unescaped = service.unescape(input, format: .htmlEntities)
        #expect(unescaped == "অ-🚀-অ")
    }

    @Test("HTML unescape leaves unknown and malformed entities intact")
    func htmlUnescapeLeavesInvalidEntitiesIntact() {
        let input = "&notanentity; &amp &; &#999999999; &#xZZ;"
        let unescaped = service.unescape(input, format: .htmlEntities)
        #expect(unescaped == input)
    }

    // MARK: JSON String

    @Test("JSON string escape and unescape round-trip quotes, backslashes, and control characters")
    func jsonStringEscapeAndUnescapeRoundTrip() {
        let input = "Line 1\n\"quoted\"\\path\r\t\u{08}\u{0C}\u{00}\u{1F}"
        let escaped = service.escape(input, format: .jsonString, escapeNonASCII: false)
        let expectedEscaped = "Line 1\\n\\\"quoted\\\"\\\\path\\r\\t\\b\\f\\u0000\\u001F"
        #expect(escaped == expectedEscaped)

        let unescaped = service.unescape(escaped, format: .jsonString)
        #expect(unescaped == input)
    }

    @Test("JSON string emits UTF-16 surrogate pairs for non-BMP scalars and decodes surrogate pairs and escaped slash")
    func jsonStringSurrogatePairsAndSlash() {
        let escaped = service.escape("🚀অ", format: .jsonString, escapeNonASCII: true)
        #expect(escaped == "\\uD83D\\uDE80\\u0985")

        let decoded = service.unescape("\\uD83D\\uDE80\\/v1\\/test", format: .jsonString)
        #expect(decoded == "🚀/v1/test")
    }

    // MARK: Swift String

    @Test("Swift string escape emits \\u{...} for non-ASCII and standard Swift control escapes")
    func swiftStringEscapeNonASCIIAndControls() {
        let input = "অ🚀\0\n\t\"'\\"
        let escaped = service.escape(input, format: .swiftString, escapeNonASCII: true)
        let expected = "\\u{0985}\\u{1F680}\\0\\n\\t\\\"\\'\\\\"
        #expect(escaped == expected)
    }

    @Test("Swift string unescape decodes \\u{...}, quotes, newline, tab, and null escapes")
    func swiftStringUnescape() {
        let input = "\\u{1F680}\\\"\\'\\n\\t\\0"
        let unescaped = service.unescape(input, format: .swiftString)
        let expected = "🚀\"'\n\t\0"
        #expect(unescaped == expected)
    }

    // MARK: JavaScript String

    @Test("JavaScript string escape and unescape round-trip single quotes, double quotes, and non-ASCII")
    func javascriptStringRoundTrip() {
        let input = "It's \"JS\" 🚀\n"
        let escaped = service.escape(input, format: .javascriptString, escapeNonASCII: true)
        let expected = "It\\'s \\\"JS\\\" \\uD83D\\uDE80\\n"
        #expect(escaped == expected)

        let unescaped = service.unescape(escaped, format: .javascriptString)
        #expect(unescaped == input)
    }

    @Test("JavaScript string unescape decodes \\xXX, UTF-16 surrogate pairs, and ES6 \\u{...} escapes")
    func javascriptStringUnescapeVariants() {
        let input = "\\x41 \\uD83D\\uDE80 \\u{1F680} \\'ok\\'"
        let unescaped = service.unescape(input, format: .javascriptString)
        #expect(unescaped == "A 🚀 🚀 'ok'")
    }

    @Test("Quoted string unescape leaves unrecognized and incomplete escape sequences intact")
    func quotedStringUnescapeLeavesMalformedEscapesIntact() {
        let input = "\\q \\xZZ \\u123 \\uD83D"
        let unescaped = service.unescape(input, format: .javascriptString)
        #expect(unescaped == input)
    }

    // MARK: Unicode Inspector

    @Test("inspectUnicode returns all zero counts and isTruncated == false for empty string")
    func inspectUnicodeEmptyString() {
        let summary = service.inspectUnicode("")

        #expect(summary.graphemeCount == 0)
        #expect(summary.scalarCount == 0)
        #expect(summary.utf8ByteCount == 0)
        #expect(summary.utf16UnitCount == 0)
        #expect(summary.scalars.isEmpty)
        #expect(summary.isTruncated == false)
    }

    @Test("inspectUnicode reports accurate details for ASCII control, ASCII printable, Bengali, and Emoji scalars")
    func inspectUnicodeMultiScriptSample() {
        let summary = service.inspectUnicode("\nAঅ🚀")

        #expect(summary.graphemeCount == 4)
        #expect(summary.scalarCount == 4)
        #expect(summary.utf8ByteCount == 9)
        #expect(summary.utf16UnitCount == 5)
        #expect(summary.isTruncated == false)
        #expect(summary.scalars.count == 4)

        let lf = summary.scalars[0]
        #expect(lf.scalarText == "<LF>")
        #expect(lf.codePoint == "U+000A")
        #expect(lf.decimalValue == 10)
        #expect(lf.utf8Hex == "0A")
        #expect(lf.utf16Hex == "000A")
        #expect(lf.categoryLabel == "ASCII Control")

        let asciiA = summary.scalars[1]
        #expect(asciiA.scalarText == "A")
        #expect(asciiA.codePoint == "U+0041")
        #expect(asciiA.decimalValue == 65)
        #expect(asciiA.utf8Hex == "41")
        #expect(asciiA.utf16Hex == "0041")
        #expect(asciiA.categoryLabel == "ASCII Printable")

        let bengali = summary.scalars[2]
        #expect(bengali.scalarText == "অ")
        #expect(bengali.codePoint == "U+0985")
        #expect(bengali.decimalValue == 2437)
        #expect(bengali.utf8Hex == "E0 A6 85")
        #expect(bengali.utf16Hex == "0985")
        #expect(bengali.categoryLabel == "Bengali")

        let rocket = summary.scalars[3]
        #expect(rocket.scalarText == "🚀")
        #expect(rocket.codePoint == "U+1F680")
        #expect(rocket.decimalValue == 128640)
        #expect(rocket.utf8Hex == "F0 9F 9A 80")
        #expect(rocket.utf16Hex == "D83D DE80")
        #expect(rocket.swiftEscape == "\\u{1F680}")
        #expect(rocket.jsEscape == "\\uD83D\\uDE80")
        #expect(rocket.htmlDecimalEntity == "&#128640;")
        #expect(rocket.htmlHexEntity == "&#x1F680;")
        #expect(rocket.categoryLabel == "Emoji / Symbol")
    }

    @Test("inspectUnicode distinguishes grapheme cluster count from scalar count for combining marks")
    func inspectUnicodeCombiningMarkGraphemeVsScalar() {
        let decomposedAccent = "e\u{0301}"
        let summary = service.inspectUnicode(decomposedAccent)

        #expect(summary.graphemeCount == 1)
        #expect(summary.scalarCount == 2)
        #expect(summary.graphemeCount < summary.scalarCount)
        #expect(summary.utf8ByteCount == 3)
        #expect(summary.utf16UnitCount == 2)
    }

    @Test("inspectUnicode distinguishes grapheme cluster count from scalar count for ZWJ family emoji")
    func inspectUnicodeZWJFamilyEmojiGraphemeVsScalar() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        let summary = service.inspectUnicode(family)

        #expect(summary.graphemeCount == 1)
        #expect(summary.scalarCount == 5)
        #expect(summary.graphemeCount < summary.scalarCount)
        #expect(summary.utf8ByteCount == 18)
        #expect(summary.utf16UnitCount == 8)
    }

    @Test("inspectUnicode truncation guard caps returned scalars while preserving exact full-string totals")
    func inspectUnicodeTruncationPreservesTotals() {
        let sample = "Aঅ🚀BCDEF"
        let summary = service.inspectUnicode(sample, maxScalars: 3)

        #expect(summary.scalars.count == 3)
        #expect(summary.isTruncated == true)
        #expect(summary.graphemeCount == 8)
        #expect(summary.scalarCount == 8)
        #expect(summary.utf8ByteCount == 13)
        #expect(summary.utf16UnitCount == 9)

        let codePoints: [String] = summary.scalars.map { $0.codePoint }
        let expectedCodePoints: [String] = ["U+0041", "U+0985", "U+1F680"]
        #expect(codePoints == expectedCodePoints)
    }

    @Test("inspectUnicode handles zero and exact-boundary maxScalars limits")
    func inspectUnicodeZeroAndBoundaryTruncation() {
        let zeroSummary = service.inspectUnicode("abc", maxScalars: 0)
        #expect(zeroSummary.scalars.isEmpty)
        #expect(zeroSummary.isTruncated == true)
        #expect(zeroSummary.scalarCount == 3)
        #expect(zeroSummary.utf8ByteCount == 3)
        #expect(zeroSummary.utf16UnitCount == 3)

        let exactSummary = service.inspectUnicode("abc", maxScalars: 3)
        #expect(exactSummary.scalars.count == 3)
        #expect(exactSummary.isTruncated == false)
    }
}
