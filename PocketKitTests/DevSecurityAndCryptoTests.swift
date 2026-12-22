//
//  DevSecurityAndCryptoTests.swift
//  PocketKitTests
//
//  Phase 4.4 (Security & Crypto Engine) — deterministic tests for
//  DevJWTService, DevCryptoHashService and DevIdentifierService.
//  Vectors: RFC 7519 / jwt.io, IEEE 802.3, NIST FIPS 180, RFC 1321, RFC 2202, RFC 4231, RFC 9562, ULID spec.
//

import Foundation
import Testing
@testable import PocketKitCore

// MARK: - Shared Fixtures & Helpers

nonisolated private enum SecurityFixtures {
    /// Canonical HS256 sample token (jwt.io) signed with `standardSecret`.
    nonisolated static let standardToken = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
    nonisolated static let standardSecret = "your-256-bit-secret"
    nonisolated static let standardHeaderSegment = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"
    nonisolated static let unitSecret = "unit-test-secret"
    /// Reference "now" used for every time-validity assertion (2023-11-14T22:13:20Z).
    nonisolated static let nowSeconds: Int = 1_700_000_000
    nonisolated static let now = Date(timeIntervalSince1970: 1_700_000_000)
}

nonisolated private func base64URLString(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

nonisolated private func makeRawToken(headerJSON: String, payloadJSON: String, signature: String) -> String {
    let header = base64URLString(Data(headerJSON.utf8))
    let payload = base64URLString(Data(payloadJSON.utf8))
    return header + "." + payload + "." + signature
}

nonisolated private func parseJSONObject(_ text: String) -> [String: Any] {
    guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: []),
          let dictionary = object as? [String: Any] else {
        return [:]
    }
    return dictionary
}

nonisolated private func isInvalidSignature(_ status: JWTSignatureStatus) -> Bool {
    if case .invalid = status { return true }
    return false
}

nonisolated private func hexBytes(_ hex: String) -> [UInt8] {
    var bytes: [UInt8] = []
    var index = hex.startIndex
    while index < hex.endIndex {
        let next = hex.index(index, offsetBy: 2)
        let pair = String(hex[index..<next])
        bytes.append(UInt8(pair, radix: 16) ?? 0)
        index = next
    }
    return bytes
}

nonisolated private func isInvalidConfiguration(_ error: DevIdentifierError?) -> Bool {
    guard let error else { return false }
    if case .invalidConfiguration = error { return true }
    return false
}

nonisolated private func captureIdentifierError(_ body: () throws -> Void) -> DevIdentifierError? {
    do {
        try body()
        return nil
    } catch let error as DevIdentifierError {
        return error
    } catch {
        return nil
    }
}

// MARK: - JWT Debugger, Verifier & Signer

@Suite("Phase 4.4 — JWT Debugger, Verifier & Signer")
struct DevJWTSecurityTests {
    let service = DevJWTService()

    private func signedToken(_ payload: String, secret: String = SecurityFixtures.unitSecret) throws -> String {
        try service.sign(payloadJSON: payload, algorithm: .hs256, secret: secret)
    }

    // MARK: Official vector

    @Test("Official HS256 vector decodes and verifies")
    func officialHS256Vector() throws {
        let decoded = try service.decode(SecurityFixtures.standardToken, secret: SecurityFixtures.standardSecret)
        let header = parseJSONObject(decoded.headerJSON)
        let payload = parseJSONObject(decoded.payloadJSON)

        let alg = header["alg"] as? String
        let typ = header["typ"] as? String
        let sub = payload["sub"] as? String
        let name = payload["name"] as? String
        let iat = (payload["iat"] as? NSNumber)?.int64Value
        let expectedIssuedAt = Date(timeIntervalSince1970: 1_516_239_022)

        #expect(alg == "HS256")
        #expect(typ == "JWT")
        #expect(sub == "1234567890")
        #expect(name == "John Doe")
        #expect(iat == 1_516_239_022)
        #expect(decoded.headerJSON.contains("\n"))
        #expect(decoded.algorithm == "HS256")
        #expect(decoded.tokenType == "JWT")
        #expect(decoded.keyID == nil)
        #expect(decoded.claims.subject == "1234567890")
        #expect(decoded.claims.issuedAt == expectedIssuedAt)
        #expect(decoded.claims.expiresAt == nil)
        #expect(decoded.signatureStatus == .valid(algorithm: .hs256))
        #expect(decoded.rawToken == SecurityFixtures.standardToken)
        #expect(decoded.rawHeaderSegment == SecurityFixtures.standardHeaderSegment)
    }

    @Test("Official vector reports raw segments")
    func officialVectorSegments() throws {
        let decoded = try service.decode(SecurityFixtures.standardToken)
        let parts = SecurityFixtures.standardToken.split(separator: ".").map(String.init)
        #expect(parts.count == 3)
        #expect(decoded.rawHeaderSegment == parts[0])
        #expect(decoded.rawPayloadSegment == parts[1])
        #expect(decoded.rawSignatureSegment == parts[2])
    }

    // MARK: Sign / decode round-trip

    @Test("Sign → decode round-trip across HS256/HS384/HS512 with kid and extra header")
    func signDecodeRoundTripAllAlgorithms() throws {
        let payload = "{\"sub\":\"user-1\",\"iss\":\"pocketkit\",\"iat\":1700000000}"
        let extra = "{\"cty\":\"app/json\",\"x-tenant\":\"pocketkit\"}"

        for algorithm in JWTHMACAlgorithm.allCases {
            let token = try service.sign(
                payloadJSON: payload,
                algorithm: algorithm,
                secret: "round-trip-secret",
                keyID: "key-2024",
                extraHeaderJSON: extra
            )
            let decoded = try service.decode(token, secret: "round-trip-secret", now: SecurityFixtures.now)
            let header = parseJSONObject(decoded.headerJSON)
            let cty = header["cty"] as? String
            let tenant = header["x-tenant"] as? String

            #expect(decoded.algorithm == algorithm.rawValue)
            #expect(decoded.tokenType == "JWT")
            #expect(decoded.keyID == "key-2024")
            #expect(cty == "app/json")
            #expect(tenant == "pocketkit")
            #expect(decoded.claims.subject == "user-1")
            #expect(decoded.claims.issuer == "pocketkit")
            #expect(decoded.signatureStatus == .valid(algorithm: algorithm))
        }
    }

    @Test("Signed header segment is canonical compact JSON")
    func signedHeaderSegmentIsCanonical() throws {
        let token = try service.sign(
            payloadJSON: "{\"sub\":\"1234567890\"}",
            algorithm: .hs256,
            secret: SecurityFixtures.standardSecret
        )
        let firstSegment = token.split(separator: ".").map(String.init)[0]
        #expect(firstSegment == SecurityFixtures.standardHeaderSegment)
    }

    @Test("Signature segment length matches HMAC output size")
    func signatureSegmentLengths() throws {
        let payload = "{\"a\":1}"
        let expectedLengths: [JWTHMACAlgorithm: Int] = [.hs256: 43, .hs384: 64, .hs512: 86]
        for algorithm in JWTHMACAlgorithm.allCases {
            let token = try service.sign(payloadJSON: payload, algorithm: algorithm, secret: "k")
            let signature = token.split(separator: ".").map(String.init)[2]
            let expected = expectedLengths[algorithm]
            #expect(signature.count == expected)
            #expect(!signature.contains("="))
            #expect(!signature.contains("+"))
            #expect(!signature.contains("/"))
        }
    }

    @Test("Canonical algorithm overrides extra header alg; custom typ is preserved")
    func extraHeaderCannotOverrideAlgorithm() throws {
        let token = try service.sign(
            payloadJSON: "{\"sub\":\"x\"}",
            algorithm: .hs384,
            secret: "s",
            extraHeaderJSON: "{\"alg\":\"none\",\"typ\":\"at+jwt\"}"
        )
        let decoded = try service.decode(token, secret: "s")
        #expect(decoded.algorithm == "HS384")
        #expect(decoded.tokenType == "at+jwt")
        #expect(decoded.signatureStatus == .valid(algorithm: .hs384))
    }

    @Test("Blank extra header is ignored")
    func blankExtraHeaderIgnored() throws {
        let token = try service.sign(
            payloadJSON: "{\"sub\":\"x\"}",
            secret: "s",
            extraHeaderJSON: "   \n "
        )
        let decoded = try service.decode(token, secret: "s")
        #expect(decoded.signatureStatus == .valid(algorithm: .hs256))
    }

    // MARK: Bearer prefix

    @Test("Bearer prefix is stripped case-insensitively with surrounding whitespace")
    func bearerPrefixStripping() throws {
        let token = SecurityFixtures.standardToken
        let inputs: [String] = [
            "Bearer " + token,
            "bearer " + token,
            "BEARER " + token,
            "  bearer   " + token + "  \n",
            "\tBearer\t" + token,
            "\n" + token + "\n"
        ]
        for input in inputs {
            let decoded = try service.decode(input, secret: SecurityFixtures.standardSecret)
            #expect(decoded.rawToken == token)
            #expect(decoded.signatureStatus == .valid(algorithm: .hs256))
        }
    }

    // MARK: Signature status

    @Test("Wrong secret yields invalid signature without failing decode")
    func wrongSecretIsInvalid() throws {
        let decoded = try service.decode(SecurityFixtures.standardToken, secret: "not-the-secret")
        #expect(isInvalidSignature(decoded.signatureStatus))
        #expect(decoded.claims.subject == "1234567890")
    }

    @Test("Tampered payload yields invalid signature")
    func tamperedPayloadIsInvalid() throws {
        let tokenA = try signedToken("{\"sub\":\"alice\",\"role\":\"user\"}")
        let tokenB = try signedToken("{\"sub\":\"alice\",\"role\":\"admin\"}")
        let partsA = tokenA.split(separator: ".").map(String.init)
        let partsB = tokenB.split(separator: ".").map(String.init)
        let forged = partsA[0] + "." + partsB[1] + "." + partsA[2]

        let decoded = try service.decode(forged, secret: SecurityFixtures.unitSecret)
        let payload = parseJSONObject(decoded.payloadJSON)
        let role = payload["role"] as? String
        #expect(role == "admin")
        #expect(decoded.claims.subject == "alice")
        #expect(isInvalidSignature(decoded.signatureStatus))
    }

    @Test("Tampered header yields invalid signature")
    func tamperedHeaderIsInvalid() throws {
        let token = try signedToken("{\"sub\":\"alice\"}")
        let parts = token.split(separator: ".").map(String.init)
        let forgedHeader = base64URLString(Data("{\"alg\":\"HS256\",\"typ\":\"JWT\",\"kid\":\"evil\"}".utf8))
        let forged = forgedHeader + "." + parts[1] + "." + parts[2]

        let decoded = try service.decode(forged, secret: SecurityFixtures.unitSecret)
        #expect(decoded.keyID == "evil")
        #expect(isInvalidSignature(decoded.signatureStatus))
    }

    @Test("Truncated, empty and missing-alg signatures are invalid")
    func malformedSignaturesAreInvalid() throws {
        let token = try signedToken("{\"sub\":\"alice\"}")
        let parts = token.split(separator: ".").map(String.init)

        let truncatedSignature = String(parts[2].dropLast(4))
        let truncated = parts[0] + "." + parts[1] + "." + truncatedSignature
        let truncatedResult = try service.decode(truncated, secret: SecurityFixtures.unitSecret)
        #expect(isInvalidSignature(truncatedResult.signatureStatus))

        let unsigned = parts[0] + "." + parts[1] + "."
        let unsignedResult = try service.decode(unsigned, secret: SecurityFixtures.unitSecret)
        #expect(isInvalidSignature(unsignedResult.signatureStatus))

        let missingAlg = makeRawToken(headerJSON: "{\"typ\":\"JWT\"}", payloadJSON: "{\"a\":1}", signature: "c2ln")
        let missingAlgResult = try service.decode(missingAlg, secret: "k")
        #expect(missingAlgResult.algorithm == nil)
        #expect(isInvalidSignature(missingAlgResult.signatureStatus))
    }

    @Test("No secret (nil or empty) yields unverified")
    func noSecretIsUnverified() throws {
        let withNil = try service.decode(SecurityFixtures.standardToken)
        let withEmpty = try service.decode(SecurityFixtures.standardToken, secret: "")
        #expect(withNil.signatureStatus == .unverified)
        #expect(withEmpty.signatureStatus == .unverified)
    }

    @Test("Base64 and Base64URL encoded secrets verify cleanly")
    func base64EncodedSecretVerifies() throws {
        let rawSecret = "super-secret-key-material"
        let encoded = Data(rawSecret.utf8).base64EncodedString()

        // Signed with the raw UTF-8 secret, verified with its Base64 form.
        let rawSigned = try service.sign(payloadJSON: "{\"sub\":\"b64\"}", secret: rawSecret)
        let viaBase64 = try service.decode(rawSigned, secret: encoded, secretIsBase64Encoded: true)
        #expect(viaBase64.signatureStatus == .valid(algorithm: .hs256))

        // Signed with the Base64 secret, verified with the raw secret.
        let b64Signed = try service.sign(
            payloadJSON: "{\"sub\":\"b64\"}",
            algorithm: .hs512,
            secret: encoded,
            secretIsBase64Encoded: true
        )
        let viaRaw = try service.decode(b64Signed, secret: rawSecret)
        #expect(viaRaw.signatureStatus == .valid(algorithm: .hs512))

        // Standard (+ /) and URL-safe (- _) alphabets decode to the same key bytes.
        let keyBytes = Data([0xFB, 0xFF, 0xFE, 0x01, 0x02, 0x03])
        let standard = keyBytes.base64EncodedString()
        let urlSafe = base64URLString(keyBytes)
        let tokenStandard = try service.sign(payloadJSON: "{\"a\":1}", secret: standard, secretIsBase64Encoded: true)
        let verified = try service.decode(tokenStandard, secret: urlSafe, secretIsBase64Encoded: true)
        #expect(standard != urlSafe)
        #expect(verified.signatureStatus == .valid(algorithm: .hs256))
    }

    @Test("Invalid Base64 secret throws invalidSecretBase64")
    func invalidBase64SecretThrows() throws {
        let token = try signedToken("{\"a\":1}")
        #expect(throws: DevJWTError.invalidSecretBase64) {
            try service.decode(token, secret: "!!!not-base64!!!", secretIsBase64Encoded: true)
        }
        #expect(throws: DevJWTError.invalidSecretBase64) {
            try service.sign(payloadJSON: "{\"a\":1}", secret: "%%%", secretIsBase64Encoded: true)
        }
    }

    @Test("Asymmetric and none algorithms decode and report unsupportedAlgorithm")
    func unsupportedAlgorithms() throws {
        let algorithms: [String] = ["RS256", "ES256", "PS512", "none"]
        for algorithm in algorithms {
            let signature = algorithm == "none" ? "" : "c2lnbmF0dXJl"
            let token = makeRawToken(
                headerJSON: "{\"alg\":\"\(algorithm)\",\"typ\":\"JWT\"}",
                payloadJSON: "{\"sub\":\"asym\"}",
                signature: signature
            )
            let withSecret = try service.decode(token, secret: "shared")
            let withoutSecret = try service.decode(token)
            #expect(withSecret.algorithm == algorithm)
            #expect(withSecret.claims.subject == "asym")
            #expect(withSecret.signatureStatus == .unsupportedAlgorithm(algorithm))
            #expect(withoutSecret.signatureStatus == .unverified)
        }
    }

    @Test("Algorithm names are case-sensitive")
    func algorithmCaseSensitivity() throws {
        let token = makeRawToken(
            headerJSON: "{\"alg\":\"hs256\"}",
            payloadJSON: "{\"a\":1}",
            signature: "c2ln"
        )
        let decoded = try service.decode(token, secret: "k")
        #expect(decoded.signatureStatus == .unsupportedAlgorithm("hs256"))
    }

    // MARK: Claims

    @Test("Standard string claims iss, sub, jti and single-string aud")
    func standardStringClaims() throws {
        let payload = "{\"iss\":\"https://issuer.example\",\"sub\":\"user-42\",\"jti\":\"id-7\",\"aud\":\"api.example\"}"
        let decoded = try service.decode(try signedToken(payload))
        let expectedAudience: [String] = ["api.example"]
        #expect(decoded.claims.issuer == "https://issuer.example")
        #expect(decoded.claims.subject == "user-42")
        #expect(decoded.claims.jwtID == "id-7")
        #expect(decoded.claims.audience == expectedAudience)
    }

    @Test("Array and absent aud claims")
    func audienceArrayAndAbsent() throws {
        let arrayPayload = "{\"aud\":[\"a.example\",\"b.example\",42]}"
        let arrayDecoded = try service.decode(try signedToken(arrayPayload))
        let expectedAudience: [String] = ["a.example", "b.example"]
        #expect(arrayDecoded.claims.audience == expectedAudience)

        let absentDecoded = try service.decode(try signedToken("{\"sub\":\"x\"}"))
        let emptyAudience: [String] = []
        #expect(absentDecoded.claims.audience == emptyAudience)
        #expect(absentDecoded.claims.issuer == nil)
        #expect(absentDecoded.claims.jwtID == nil)
    }

    @Test("Integer and floating Unix timestamps")
    func integerAndFloatingTimestamps() throws {
        let payload = "{\"iat\":1700000000.5,\"nbf\":1700000100,\"exp\":1700003600.25}"
        let decoded = try service.decode(try signedToken(payload), now: SecurityFixtures.now)
        let expectedIssued = Date(timeIntervalSince1970: 1_700_000_000.5)
        let expectedNotBefore = Date(timeIntervalSince1970: 1_700_000_100)
        let expectedExpires = Date(timeIntervalSince1970: 1_700_003_600.25)
        #expect(decoded.claims.issuedAt == expectedIssued)
        #expect(decoded.claims.notBefore == expectedNotBefore)
        #expect(decoded.claims.expiresAt == expectedExpires)
    }

    @Test("Numeric-string timestamps are accepted and booleans are rejected")
    func stringAndBooleanTimestamps() throws {
        let stringPayload = "{\"exp\":\"1700003600\"}"
        let stringDecoded = try service.decode(try signedToken(stringPayload), now: SecurityFixtures.now)
        let expectedExpires = Date(timeIntervalSince1970: 1_700_003_600)
        #expect(stringDecoded.claims.expiresAt == expectedExpires)

        let boolPayload = "{\"exp\":true,\"iat\":false}"
        let boolDecoded = try service.decode(try signedToken(boolPayload), now: SecurityFixtures.now)
        #expect(boolDecoded.claims.expiresAt == nil)
        #expect(boolDecoded.claims.issuedAt == nil)
    }

    // MARK: Time validity

    @Test("No exp claim is valid without a countdown")
    func validityWithoutExpiry() throws {
        let decoded = try service.decode(try signedToken("{\"sub\":\"x\"}"), now: SecurityFixtures.now)
        #expect(decoded.timeValidity == .valid(expiresIn: nil))
    }

    @Test("Future exp is valid with positive remaining time")
    func validityWithFutureExpiry() throws {
        let payload = "{\"exp\":\(SecurityFixtures.nowSeconds + 3_600)}"
        let decoded = try service.decode(try signedToken(payload), now: SecurityFixtures.now)
        #expect(decoded.timeValidity == .valid(expiresIn: 3_600))
    }

    @Test("Past exp is expired and exp equal to now is expired")
    func validityExpired() throws {
        let pastPayload = "{\"exp\":\(SecurityFixtures.nowSeconds - 120)}"
        let past = try service.decode(try signedToken(pastPayload), now: SecurityFixtures.now)
        #expect(past.timeValidity == .expired(expiredAgo: 120))

        let boundaryPayload = "{\"exp\":\(SecurityFixtures.nowSeconds)}"
        let boundary = try service.decode(try signedToken(boundaryPayload), now: SecurityFixtures.now)
        #expect(boundary.timeValidity == .expired(expiredAgo: 0))
    }

    @Test("Future nbf is not yet valid")
    func validityNotYetValid() throws {
        let payload = "{\"nbf\":\(SecurityFixtures.nowSeconds + 90),\"exp\":\(SecurityFixtures.nowSeconds + 3_600)}"
        let decoded = try service.decode(try signedToken(payload), now: SecurityFixtures.now)
        #expect(decoded.timeValidity == .notYetValid(validIn: 90))
    }

    @Test("Past nbf with future exp is valid")
    func validityAfterNotBefore() throws {
        let payload = "{\"nbf\":\(SecurityFixtures.nowSeconds - 10),\"exp\":\(SecurityFixtures.nowSeconds + 60)}"
        let decoded = try service.decode(try signedToken(payload), now: SecurityFixtures.now)
        #expect(decoded.timeValidity == .valid(expiresIn: 60))
    }

    // MARK: Formatting

    @Test("formatRelativeDuration formats seconds")
    func formatSeconds() {
        #expect(service.formatRelativeDuration(0) == "0s")
        #expect(service.formatRelativeDuration(45) == "45s")
        #expect(service.formatRelativeDuration(45.9) == "45s")
        #expect(service.formatRelativeDuration(-45) == "45s")
        #expect(service.formatRelativeDuration(.infinity) == "∞")
    }

    @Test("formatRelativeDuration formats minutes and hours")
    func formatMinutesAndHours() {
        #expect(service.formatRelativeDuration(60) == "1m")
        #expect(service.formatRelativeDuration(90) == "1m 30s")
        #expect(service.formatRelativeDuration(3_600) == "1h")
        #expect(service.formatRelativeDuration(8_100) == "2h 15m")
    }

    @Test("formatRelativeDuration formats days")
    func formatDays() {
        #expect(service.formatRelativeDuration(86_400) == "1d")
        #expect(service.formatRelativeDuration(3 * 86_400 + 4 * 3_600) == "3d 4h")
        #expect(service.formatRelativeDuration(3 * 86_400 + 59) == "3d")
    }

    // MARK: Errors

    @Test("Empty token throws emptyToken")
    func emptyTokenError() {
        #expect(throws: DevJWTError.emptyToken) { try service.decode("") }
        #expect(throws: DevJWTError.emptyToken) { try service.decode("  \n\t ") }
    }

    @Test("Wrong segment count throws malformedSegmentCount")
    func malformedSegmentCountError() {
        #expect(throws: DevJWTError.malformedSegmentCount(1)) { try service.decode("abc") }
        #expect(throws: DevJWTError.malformedSegmentCount(2)) { try service.decode("a.b") }
        #expect(throws: DevJWTError.malformedSegmentCount(4)) { try service.decode("a.b.c.d") }
    }

    @Test("Invalid Base64URL segments throw invalidBase64URL")
    func invalidBase64URLError() {
        #expect(throws: DevJWTError.invalidBase64URL(segment: "header")) { try service.decode("a.b.c") }
        #expect(throws: DevJWTError.invalidBase64URL(segment: "header")) { try service.decode("@@@@.e30.sig") }
        let headerSegment = base64URLString(Data("{\"alg\":\"HS256\"}".utf8))
        let token = headerSegment + ".a.sig"
        #expect(throws: DevJWTError.invalidBase64URL(segment: "payload")) { try service.decode(token) }
    }

    @Test("Non-JSON or non-object segments throw invalidJSON")
    func invalidJSONError() {
        let badHeader = makeRawToken(headerJSON: "not json", payloadJSON: "{\"a\":1}", signature: "sig")
        #expect(throws: DevJWTError.invalidJSON(segment: "header")) { try service.decode(badHeader) }

        let badPayload = makeRawToken(headerJSON: "{\"alg\":\"HS256\"}", payloadJSON: "not json", signature: "sig")
        #expect(throws: DevJWTError.invalidJSON(segment: "payload")) { try service.decode(badPayload) }

        let arrayPayload = makeRawToken(headerJSON: "{\"alg\":\"HS256\"}", payloadJSON: "[1,2,3]", signature: "sig")
        #expect(throws: DevJWTError.invalidJSON(segment: "payload")) { try service.decode(arrayPayload) }
    }

    @Test("sign rejects non-object payloads, bad extra headers and empty secrets")
    func signErrors() {
        let invalidPayloads: [String] = ["[1,2,3]", "\"text\"", "42", "not json", ""]
        for payload in invalidPayloads {
            #expect(throws: DevJWTError.invalidJSON(segment: "payload")) {
                try service.sign(payloadJSON: payload, secret: "k")
            }
        }
        #expect(throws: DevJWTError.invalidJSON(segment: "extra header")) {
            try service.sign(payloadJSON: "{\"a\":1}", secret: "k", extraHeaderJSON: "[1]")
        }
        #expect(throws: DevJWTError.signingFailed("Secret must not be empty.")) {
            try service.sign(payloadJSON: "{\"a\":1}", secret: "")
        }
    }

    @Test("Error descriptions are human readable")
    func errorDescriptions() {
        #expect(DevJWTError.emptyToken.errorDescription == "The token is empty.")
        let malformed = DevJWTError.malformedSegmentCount(2).errorDescription ?? ""
        #expect(malformed.contains("found 2"))
        let secretDescription = DevJWTError.invalidSecretBase64.errorDescription ?? ""
        #expect(!secretDescription.isEmpty)
    }
}

// MARK: - Hash, HMAC & Streaming Checksum

@Suite("Phase 4.4 — Hash, HMAC & Streaming Checksum")
struct DevCryptoHashTests {
    let service = DevCryptoHashService()

    /// Verifies hex (lower + upper), Base64 and the Data/text entry points for one vector.
    private func check(_ algorithm: DevHashAlgorithm, input: String, expectedHex: String) {
        let result = service.hash(text: input, algorithm: algorithm)
        let dataResult = service.hash(data: Data(input.utf8), algorithm: algorithm)
        let upper = service.hash(text: input, algorithm: algorithm, uppercase: true)
        let decodedBase64 = Array(Data(base64Encoded: result.base64) ?? Data())
        let expectedBytes = hexBytes(expectedHex)

        #expect(result.algorithm == algorithm)
        #expect(result.hex == expectedHex)
        #expect(upper.hex == expectedHex.uppercased())
        #expect(dataResult == result)
        #expect(!result.base64.isEmpty)
        #expect(decodedBytes(result) == expectedBytes)
        #expect(decodedBase64 == expectedBytes)
    }

    private func decodedBytes(_ result: DevHashResult) -> [UInt8] {
        hexBytes(result.hex)
    }

    // MARK: CRC32

    @Test("CRC32 empty input is 00000000")
    func crc32Empty() {
        let result = service.hash(text: "", algorithm: .crc32)
        #expect(result.hex == "00000000")
        #expect(result.base64 == "AAAAAA==")
    }

    @Test("CRC32 IEEE 802.3 check value")
    func crc32CheckValue() {
        let result = service.hash(text: "123456789", algorithm: .crc32)
        #expect(result.hex == "cbf43926")
        let abc = service.hash(text: "abc", algorithm: .crc32)
        #expect(abc.hex == "352441c2")
    }

    @Test("CRC32 uppercase output")
    func crc32Uppercase() {
        let result = service.hash(text: "123456789", algorithm: .crc32, uppercase: true)
        #expect(result.hex == "CBF43926")
    }

    @Test("CRC32Hasher streaming equals one-shot")
    func crc32StreamingHasher() {
        var hasher = CRC32Hasher()
        hasher.update(data: Data("1234".utf8))
        hasher.update(data: Data("56789".utf8))
        #expect(hasher.value == 0xCBF4_3926)
        let digest = Array(hasher.finalize())
        let expected: [UInt8] = [0xCB, 0xF4, 0x39, 0x26]
        #expect(digest == expected)
    }

    // MARK: Digest vectors

    @Test("MD5 RFC 1321 vectors")
    func md5Vectors() {
        check(.md5, input: "", expectedHex: "d41d8cd98f00b204e9800998ecf8427e")
        check(.md5, input: "abc", expectedHex: "900150983cd24fb0d6963f7d28e17f72")
    }

    @Test("SHA-1 NIST vectors")
    func sha1Vectors() {
        check(.sha1, input: "", expectedHex: "da39a3ee5e6b4b0d3255bfef95601890afd80709")
        check(.sha1, input: "abc", expectedHex: "a9993e364706816aba3e25717850c26c9cd0d89d")
    }

    @Test("SHA-256 NIST vectors")
    func sha256Vectors() {
        check(.sha256, input: "", expectedHex: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        check(.sha256, input: "abc", expectedHex: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("SHA-384 NIST vectors")
    func sha384Vectors() {
        check(
            .sha384,
            input: "",
            expectedHex: "38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b"
        )
        check(
            .sha384,
            input: "abc",
            expectedHex: "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7"
        )
    }

    @Test("SHA-512 NIST vectors")
    func sha512Vectors() {
        check(
            .sha512,
            input: "",
            expectedHex: "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e"
        )
        check(
            .sha512,
            input: "abc",
            expectedHex: "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"
        )
    }

    // MARK: hashAll & algorithm metadata

    @Test("hashAll returns all six algorithms in allCases order")
    func hashAllOrder() {
        let results = service.hashAll(text: "abc")
        let actualOrder: [DevHashAlgorithm] = results.map { $0.algorithm }
        let expectedOrder: [DevHashAlgorithm] = DevHashAlgorithm.allCases
        #expect(results.count == 6)
        #expect(actualOrder == expectedOrder)
        for result in results {
            #expect(result.hex.count == result.algorithm.hexLength)
            #expect(result.id == result.algorithm.rawValue)
        }
        let upper = service.hashAll(text: "abc", uppercase: true)
        #expect(upper.count == 6)
        for result in upper {
            #expect(result.hex == result.hex.uppercased())
        }
    }

    @Test("hashAll results agree with single-algorithm hashing")
    func hashAllMatchesIndividual() {
        let results = service.hashAll(text: "PocketKit")
        for result in results {
            let single = service.hash(text: "PocketKit", algorithm: result.algorithm)
            #expect(single == result)
        }
    }

    @Test("hexLength and detect(fromHexDigestLength:)")
    func hexLengthAndDetection() {
        let expectedLengths: [DevHashAlgorithm: Int] = [
            .crc32: 8, .md5: 32, .sha1: 40, .sha256: 64, .sha384: 96, .sha512: 128
        ]
        for algorithm in DevHashAlgorithm.allCases {
            let expected = expectedLengths[algorithm]
            #expect(algorithm.hexLength == expected)
            #expect(DevHashAlgorithm.detect(fromHexDigestLength: algorithm.hexLength) == algorithm)
        }
        #expect(DevHashAlgorithm.detect(fromHexDigestLength: 0) == nil)
        #expect(DevHashAlgorithm.detect(fromHexDigestLength: 7) == nil)
        #expect(DevHashAlgorithm.detect(fromHexDigestLength: 129) == nil)
    }

    @Test("isCryptographicallyBroken flags CRC32, MD5 and SHA-1 only")
    func brokenAlgorithmFlags() {
        #expect(DevHashAlgorithm.crc32.isCryptographicallyBroken)
        #expect(DevHashAlgorithm.md5.isCryptographicallyBroken)
        #expect(DevHashAlgorithm.sha1.isCryptographicallyBroken)
        #expect(!DevHashAlgorithm.sha256.isCryptographicallyBroken)
        #expect(!DevHashAlgorithm.sha384.isCryptographicallyBroken)
        #expect(!DevHashAlgorithm.sha512.isCryptographicallyBroken)
    }

    // MARK: HMAC

    @Test("HMAC RFC 2202 / RFC 4231 vectors (key Jefe)")
    func hmacOfficialVectors() {
        let key = "Jefe"
        let message = "what do ya want for nothing?"
        let expected: [DevHMACAlgorithm: String] = [
            .md5: "750c783e6ab0b503eaa86e310a5db738",
            .sha1: "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79",
            .sha256: "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843",
            .sha384: "af45d2e376484031617f78d2b58a6b1b9c7ef464f5a01b47e42ec3736322445e8e2240ca5e69e2c78b3239ecfab21649",
            .sha512: "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737"
        ]
        #expect(expected.count == DevHMACAlgorithm.allCases.count)
        for algorithm in DevHMACAlgorithm.allCases {
            let mac = service.hmac(text: message, key: key, algorithm: algorithm)
            let expectedHex = expected[algorithm] ?? ""
            let macBytes = Array(Data(base64Encoded: mac.base64) ?? Data())
            let expectedBytes = hexBytes(expectedHex)
            #expect(mac.hex == expectedHex)
            #expect(macBytes == expectedBytes)
        }
    }

    @Test("HMAC uppercase and Data/text entry points agree")
    func hmacUppercaseAndDataOverload() {
        let textMac = service.hmac(text: "what do ya want for nothing?", key: "Jefe", algorithm: .sha256, uppercase: true)
        let dataMac = service.hmac(
            data: Data("what do ya want for nothing?".utf8),
            key: Data("Jefe".utf8),
            algorithm: .sha256,
            uppercase: true
        )
        #expect(textMac.hex == "5BDCC146BF60754E6A042426089575C75A003F089D2739839DEC58B964EC3843")
        #expect(textMac.hex == dataMac.hex)
        #expect(textMac.base64 == dataMac.base64)
    }

    // MARK: Unicode

    @Test("Multi-byte UTF-8 hashes identically via text and data")
    func multiByteUTF8() {
        let input = "বাংলা PocketKit 🚀"
        let data = Data(input.utf8)
        #expect(data.count > input.count)
        for algorithm in DevHashAlgorithm.allCases {
            let fromText = service.hash(text: input, algorithm: algorithm)
            let fromData = service.hash(data: data, algorithm: algorithm)
            #expect(fromText == fromData)
        }
        let allText = service.hashAll(text: input)
        let allData = service.hashAll(data: data)
        #expect(allText == allData)
    }

    // MARK: Streaming files

    @Test("Streaming hashFile matches in-memory hashAll for all algorithms")
    func streamingFileMatchesInMemory() async throws {
        var bytes = [UInt8]()
        bytes.reserveCapacity(150_000)
        for index in 0..<150_000 {
            bytes.append(UInt8(truncatingIfNeeded: index &* 31 &+ (index >> 8)))
        }
        let data = Data(bytes)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketkit-hash-\(UUID().uuidString).bin")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let expected = service.hashAll(data: data)
        let streamed = try await service.hashFile(at: url, chunkSize: 65_536)
        #expect(streamed.count == 6)
        #expect(streamed == expected)

        // A chunk size that does not divide the file length must not change the digests.
        let oddChunks = try await service.hashFile(at: url, chunkSize: 7_919)
        #expect(oddChunks == expected)

        let upperExpected = service.hashAll(data: data, uppercase: true)
        let upperStreamed = try await service.hashFile(at: url, uppercase: true, chunkSize: 65_536)
        #expect(upperStreamed == upperExpected)
    }

    @Test("Streaming hashFile honours the requested algorithm subset and order")
    func streamingFileSubset() async throws {
        let data = Data("abc".utf8)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketkit-hash-subset-\(UUID().uuidString).bin")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let requested: [DevHashAlgorithm] = [.sha256, .crc32, .sha256]
        let results = try await service.hashFile(at: url, algorithms: requested)
        let order: [DevHashAlgorithm] = results.map { $0.algorithm }
        let expectedOrder: [DevHashAlgorithm] = [.sha256, .crc32]
        #expect(order == expectedOrder)
        #expect(results[0].hex == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(results[1].hex == "352441c2")

        let none = try await service.hashFile(at: url, algorithms: [])
        #expect(none.isEmpty)
    }

    @Test("Streaming hashFile of an empty file yields empty-input digests")
    func streamingEmptyFile() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketkit-hash-empty-\(UUID().uuidString).bin")
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let streamed = try await service.hashFile(at: url)
        let expected = service.hashAll(data: Data())
        #expect(streamed == expected)
        #expect(streamed[0].hex == "00000000")
    }

    @Test("Missing file throws fileNotFound")
    func missingFileThrows() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketkit-missing-\(UUID().uuidString).bin")
        let path = url.path(percentEncoded: false)
        var thrown: DevCryptoHashError?
        do {
            _ = try await service.hashFile(at: url)
        } catch let error as DevCryptoHashError {
            thrown = error
        } catch {
            thrown = nil
        }
        let expected = DevCryptoHashError.fileNotFound(path)
        #expect(thrown == expected)
    }

    @Test("Directory path throws fileReadFailed")
    func directoryThrows() async {
        let url = FileManager.default.temporaryDirectory
        var isReadFailure = false
        do {
            _ = try await service.hashFile(at: url)
        } catch let error as DevCryptoHashError {
            if case .fileReadFailed = error { isReadFailure = true }
        } catch {
            isReadFailure = false
        }
        #expect(isReadFailure)
    }

    // MARK: verifyChecksum

    @Test("verifyChecksum normalises case, whitespace, separators and 0x prefix")
    func verifyChecksumNormalisation() {
        let results = service.hashAll(text: "abc")
        let md5 = "900150983cd24fb0d6963f7d28e17f72"
        var colonSeparated = ""
        var dashSeparated = ""
        let pairs = stride(from: 0, to: md5.count, by: 2).map { offset -> String in
            let start = md5.index(md5.startIndex, offsetBy: offset)
            let end = md5.index(start, offsetBy: 2)
            return String(md5[start..<end])
        }
        colonSeparated = pairs.joined(separator: ":")
        dashSeparated = pairs.joined(separator: "-")

        let variants: [String] = [
            md5,
            md5.uppercased(),
            "  " + md5 + "\n",
            colonSeparated,
            dashSeparated.uppercased(),
            "0x" + md5,
            "0X" + md5.uppercased()
        ]
        for variant in variants {
            let outcome = service.verifyChecksum(expected: variant, against: results)
            #expect(outcome.isMatch)
            #expect(outcome.detectedAlgorithm == .md5)
            #expect(outcome.normalizedExpected == md5)
            #expect(outcome.actualDigest == md5)
        }
    }

    @Test("verifyChecksum auto-detects MD5, SHA-256, SHA-512 and CRC32")
    func verifyChecksumAutoDetect() {
        let results = service.hashAll(text: "abc")
        let sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let sha512 = "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"

        let md5Outcome = service.verifyChecksum(expected: "900150983cd24fb0d6963f7d28e17f72", against: results)
        let sha256Outcome = service.verifyChecksum(expected: sha256, against: results)
        let sha512Outcome = service.verifyChecksum(expected: sha512.uppercased(), against: results)
        let crcOutcome = service.verifyChecksum(expected: "352441C2", against: results)

        #expect(md5Outcome.isMatch && md5Outcome.detectedAlgorithm == .md5)
        #expect(sha256Outcome.isMatch && sha256Outcome.detectedAlgorithm == .sha256)
        #expect(sha512Outcome.isMatch && sha512Outcome.detectedAlgorithm == .sha512)
        #expect(crcOutcome.isMatch && crcOutcome.detectedAlgorithm == .crc32)
    }

    @Test("verifyChecksum rejects nibble mismatches and unknown lengths")
    func verifyChecksumMismatch() {
        let results = service.hashAll(text: "abc")

        let nibble = service.verifyChecksum(expected: "900150983cd24fb0d6963f7d28e17f73", against: results)
        #expect(!nibble.isMatch)
        #expect(nibble.detectedAlgorithm == .md5)
        #expect(nibble.actualDigest == "900150983cd24fb0d6963f7d28e17f72")

        let unknownLength = service.verifyChecksum(expected: "abcdef", against: results)
        #expect(!unknownLength.isMatch)
        #expect(unknownLength.detectedAlgorithm == nil)
        #expect(unknownLength.actualDigest == nil)

        let nonHex = service.verifyChecksum(expected: String(repeating: "z", count: 32), against: results)
        #expect(!nonHex.isMatch)
        #expect(nonHex.detectedAlgorithm == nil)

        let empty = service.verifyChecksum(expected: "   ", against: results)
        #expect(!empty.isMatch)
        #expect(empty.detectedAlgorithm == nil)
        #expect(empty.normalizedExpected.isEmpty)
    }

    @Test("verifyChecksum reports detected algorithm absent from computed results")
    func verifyChecksumMissingAlgorithm() {
        let onlyMD5 = [service.hash(text: "abc", algorithm: .md5)]
        let sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let outcome = service.verifyChecksum(expected: sha256, against: onlyMD5)
        #expect(!outcome.isMatch)
        #expect(outcome.detectedAlgorithm == .sha256)
        #expect(outcome.actualDigest == nil)
    }

    // MARK: constantTimeEqual

    @Test("constantTimeEqual compares equal, empty, differing and different-length buffers")
    func constantTimeEquality() {
        let a = Data([0x01, 0x02, 0x03, 0x04])
        let sameAsA = Data([0x01, 0x02, 0x03, 0x04])
        let oneBitOff = Data([0x01, 0x02, 0x03, 0x05])
        let shorter = Data([0x01, 0x02, 0x03])
        #expect(service.constantTimeEqual(a, sameAsA))
        #expect(service.constantTimeEqual(Data(), Data()))
        #expect(!service.constantTimeEqual(a, oneBitOff))
        #expect(!service.constantTimeEqual(a, shorter))
        #expect(!service.constantTimeEqual(shorter, a))
        #expect(!service.constantTimeEqual(Data(), a))
    }
}

// MARK: - Identifiers & Secrets

@Suite("Phase 4.4 — UUID, ULID, NanoID & Secrets")
struct DevIdentifierTests {
    let service = DevIdentifierService()

    private static let hexDigits: Set<Character> = Set("0123456789abcdef")
    private static let crockford: Set<Character> = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let symbols: Set<Character> = Set("!@#$%^&*()-_=+[]{}<>?/~|.,:;")
    private static let ambiguous: Set<Character> = ["0", "O", "o", "1", "l", "I", "|"]

    private func hasCanonicalUUIDLayout(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        let lengths: [Int] = parts.map { $0.count }
        let expected: [Int] = [8, 4, 4, 4, 12]
        guard text.count == 36, lengths == expected else { return false }
        let digits = text.lowercased().filter { $0 != "-" }
        return digits.allSatisfy { Self.hexDigits.contains($0) }
    }

    // MARK: CSPRNG

    @Test("randomBytes returns requested count, empty for zero and rejects negatives")
    func randomBytesBehaviour() throws {
        let first = try service.randomBytes(count: 32)
        let second = try service.randomBytes(count: 32)
        let empty = try service.randomBytes(count: 0)
        #expect(first.count == 32)
        #expect(first != second)
        #expect(empty.isEmpty)
        let error = captureIdentifierError { _ = try service.randomBytes(count: -1) }
        #expect(isInvalidConfiguration(error))
    }

    // MARK: UUID v4

    @Test("UUID v4 has canonical 36-character lowercase layout")
    func uuidV4Format() {
        let uuid = service.generateUUIDv4()
        #expect(uuid.count == 36)
        #expect(hasCanonicalUUIDLayout(uuid))
        #expect(uuid == uuid.lowercased())
        let parsed = UUID(uuidString: uuid)
        #expect(parsed != nil)
    }

    @Test("UUID v4 inspects as version 4, RFC variant, no timestamp")
    func uuidV4Inspection() throws {
        for _ in 0..<25 {
            let info = try service.inspectUUID(service.generateUUIDv4())
            #expect(info.version == 4)
            #expect(info.variant == "RFC 4122 / 9562")
            #expect(info.timestamp == nil)
        }
    }

    @Test("UUID v4 uppercase toggle")
    func uuidV4Uppercase() throws {
        let upper = service.generateUUIDv4(uppercase: true)
        let lower = service.generateUUIDv4(uppercase: false)
        #expect(upper == upper.uppercased())
        #expect(lower == lower.lowercased())
        #expect(upper.count == 36)
        let info = try service.inspectUUID(upper)
        #expect(info.canonical == upper.lowercased())
    }

    @Test("Consecutive UUID v4 values are unique")
    func uuidV4Uniqueness() {
        var seen = Set<String>()
        for _ in 0..<200 {
            seen.insert(service.generateUUIDv4())
        }
        #expect(seen.count == 200)
    }

    // MARK: UUID v7

    @Test("UUID v7 embeds the exact millisecond timestamp")
    func uuidV7Timestamp() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000.25)
        let uuid = try service.generateUUIDv7(date: date)
        let info = try service.inspectUUID(uuid)
        let decoded = info.timestamp ?? Date.distantPast
        let delta = abs(decoded.timeIntervalSince1970 - 1_700_000_000.25)
        #expect(hasCanonicalUUIDLayout(uuid))
        #expect(info.version == 7)
        #expect(info.variant == "RFC 4122 / 9562")
        #expect(delta < 0.0005)
    }

    @Test("UUID v7 sorts lexicographically by generation time")
    func uuidV7Ordering() throws {
        let t1 = Date(timeIntervalSince1970: 1_700_000_000.5)
        let t2 = Date(timeIntervalSince1970: 1_700_000_001.5)
        let t3 = Date(timeIntervalSince1970: 1_700_086_400.5)
        let u1 = try service.generateUUIDv7(date: t1)
        let u2 = try service.generateUUIDv7(date: t2)
        let u3 = try service.generateUUIDv7(date: t3)
        #expect(u1 < u2)
        #expect(u2 < u3)
        let sorted = [u3, u1, u2].sorted()
        let expected = [u1, u2, u3]
        #expect(sorted == expected)
    }

    @Test("UUID v7 uppercase and out-of-range dates")
    func uuidV7UppercaseAndRange() throws {
        let upper = try service.generateUUIDv7(date: SecurityFixtures.now, uppercase: true)
        #expect(upper == upper.uppercased())

        let negative = captureIdentifierError {
            _ = try service.generateUUIDv7(date: Date(timeIntervalSince1970: -1))
        }
        #expect(isInvalidConfiguration(negative))
        let tooFar = captureIdentifierError {
            _ = try service.generateUUIDv7(date: Date(timeIntervalSince1970: 1e13))
        }
        #expect(isInvalidConfiguration(tooFar))
    }

    @Test("RFC 9562 UUID v7 example decodes to its timestamp")
    func rfc9562V7Example() throws {
        let info = try service.inspectUUID("017F22E2-79B0-7CC3-98C4-DC0C0C07398F")
        let expectedDate = Date(timeIntervalSince1970: 1_645_557_742)
        #expect(info.version == 7)
        #expect(info.variant == "RFC 4122 / 9562")
        #expect(info.canonical == "017f22e2-79b0-7cc3-98c4-dc0c0c07398f")
        #expect(info.timestamp == expectedDate)
    }

    // MARK: Bulk UUIDs

    @Test("generateUUIDs returns the requested count and clamps to 1...500")
    func bulkUUIDCountsAndClamping() throws {
        let five = try service.generateUUIDs(version: 4, count: 5)
        let sevenV7 = try service.generateUUIDs(version: 7, count: 7)
        let zero = try service.generateUUIDs(version: 4, count: 0)
        let negative = try service.generateUUIDs(version: 4, count: -3)
        let huge = try service.generateUUIDs(version: 4, count: 1_000)
        #expect(five.count == 5)
        #expect(sevenV7.count == 7)
        #expect(zero.count == 1)
        #expect(negative.count == 1)
        #expect(huge.count == 500)
        #expect(Set(huge).count == 500)
        let versions = try sevenV7.map { try service.inspectUUID($0).version }
        let expectedVersions: [Int] = Array(repeating: 7, count: 7)
        #expect(versions == expectedVersions)
    }

    @Test("generateUUIDs rejects unsupported versions")
    func bulkUUIDUnsupportedVersion() {
        for version in [0, 1, 3, 5, 6, 8] {
            let error = captureIdentifierError { _ = try service.generateUUIDs(version: version, count: 3) }
            #expect(isInvalidConfiguration(error))
        }
    }

    // MARK: inspectUUID

    @Test("inspectUUID accepts dashed, compact, braced, urn and padded forms")
    func inspectUUIDFormats() throws {
        let canonical = "f47ac10b-58cc-4372-a567-0e02b2c3d479"
        let inputs: [String] = [
            canonical,
            "f47ac10b58cc4372a5670e02b2c3d479",
            canonical.uppercased(),
            "{" + canonical + "}",
            "urn:uuid:" + canonical,
            "  " + canonical + "\n"
        ]
        for input in inputs {
            let info = try service.inspectUUID(input)
            #expect(info.canonical == canonical)
            #expect(info.version == 4)
            #expect(info.variant == "RFC 4122 / 9562")
            #expect(info.timestamp == nil)
        }
    }

    @Test("inspectUUID classifies versions and variants")
    func inspectUUIDVariants() throws {
        let dns = try service.inspectUUID("6ba7b810-9dad-11d1-80b4-00c04fd430c8")
        #expect(dns.version == 1)
        #expect(dns.variant == "RFC 4122 / 9562")

        let nilUUID = try service.inspectUUID("00000000-0000-0000-0000-000000000000")
        #expect(nilUUID.version == 0)
        #expect(nilUUID.variant == "NCS")

        let microsoft = try service.inspectUUID("00000000-0000-0000-c000-000000000046")
        #expect(microsoft.variant == "Microsoft")

        let future = try service.inspectUUID("00000000-0000-0000-e000-000000000000")
        #expect(future.variant == "Future")
    }

    @Test("inspectUUID rejects malformed strings with invalidUUID")
    func inspectUUIDRejectsMalformed() {
        let inputs: [String] = [
            "",
            "not-a-uuid",
            "f47ac10b-58cc-4372-a567-0e02b2c3d47",
            "f47ac10b58cc4372a5670e02b2c3d47",
            "f47ac10b-58cc-4372-a567-0e02b2c3d47g",
            "f47ac10b158cc-4372-a567-0e02b2c3d479",
            "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz",
            "0123456789abcdef0123456789abcdef0123"
        ]
        for input in inputs {
            #expect(throws: DevIdentifierError.invalidUUID(input)) {
                try service.inspectUUID(input)
            }
        }
    }

    // MARK: ULID

    @Test("generateULID is 26 Crockford Base32 characters")
    func ulidFormat() throws {
        for _ in 0..<25 {
            let ulid = try service.generateULID()
            #expect(ulid.count == 26)
            #expect(ulid.allSatisfy { Self.crockford.contains($0) })
            let first = ulid.first ?? "Z"
            #expect("01234567".contains(first))
        }
    }

    @Test("inspectULID recovers exact timestamp and 80-bit randomness")
    func ulidRoundTrip() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000.5)
        let ulid = try service.generateULID(date: date)
        let info = try service.inspectULID(ulid)
        let delta = abs(info.timestamp.timeIntervalSince1970 - 1_700_000_000.5)
        #expect(info.canonical == ulid)
        #expect(info.unixMilliseconds == 1_700_000_000_500)
        #expect(delta < 0.0005)
        #expect(info.randomnessHex.count == 20)
        #expect(info.randomnessHex == info.randomnessHex.uppercased())
        #expect(info.randomnessHex.allSatisfy { $0.isHexDigit })
    }

    @Test("Official ULID specification example decodes to its timestamp")
    func ulidSpecExample() throws {
        let info = try service.inspectULID("01ARZ3NDEKTSV4RRFFQ69G5FAV")
        #expect(info.unixMilliseconds == 1_469_922_850_259)
        #expect(info.canonical == "01ARZ3NDEKTSV4RRFFQ69G5FAV")
        #expect(info.randomnessHex.count == 20)
    }

    @Test("ULID min and max boundary values")
    func ulidBoundaries() throws {
        let minimum = try service.inspectULID(String(repeating: "0", count: 26))
        #expect(minimum.unixMilliseconds == 0)
        #expect(minimum.randomnessHex == String(repeating: "0", count: 20))

        let maximum = try service.inspectULID("7" + String(repeating: "Z", count: 25))
        #expect(maximum.unixMilliseconds == 281_474_976_710_655)
        #expect(maximum.randomnessHex == String(repeating: "F", count: 20))
    }

    @Test("generateULIDs at a fixed date are strictly ascending")
    func ulidMonotonicOrdering() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000.5)
        let ulids = try service.generateULIDs(count: 200, date: date)
        let timePrefixes = Set(ulids.map { String($0.prefix(10)) })
        let ascending = zip(ulids, ulids.dropFirst()).allSatisfy { $0 < $1 }
        #expect(ulids.count == 200)
        #expect(timePrefixes.count == 1)
        #expect(ascending)
        #expect(Set(ulids).count == 200)
    }

    @Test("generateULIDs clamps counts to 1...500")
    func ulidBulkClamping() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000.5)
        let zero = try service.generateULIDs(count: 0, date: date)
        let negative = try service.generateULIDs(count: -9, date: date)
        let huge = try service.generateULIDs(count: 9_999, date: date)
        #expect(zero.count == 1)
        #expect(negative.count == 1)
        #expect(huge.count == 500)
    }

    @Test("inspectULID normalises lowercase, whitespace and Crockford confusables")
    func ulidNormalisation() throws {
        let canonical = "01ARZ3NDEKTSV4RRFFQ69G5FAV"
        let inputs: [String] = [
            canonical.lowercased(),
            "OIARZ3NDEKTSV4RRFFQ69G5FAV",
            "oiarz3ndektsv4rrffq69g5fav",
            "0LARZ3NDEKTSV4RRFFQ69G5FAV",
            "  " + canonical + "\n"
        ]
        for input in inputs {
            let info = try service.inspectULID(input)
            #expect(info.canonical == canonical)
            #expect(info.unixMilliseconds == 1_469_922_850_259)
        }
    }

    @Test("inspectULID rejects wrong length, invalid symbols and timestamp overflow")
    func ulidRejectsInvalid() {
        let inputs: [String] = [
            "",
            "01ARZ3NDEKTSV4RRFFQ69G5FA",
            "01ARZ3NDEKTSV4RRFFQ69G5FAVV",
            "01ARZ3NDEKTSV4RRFFQ69G5FAU",
            "01ARZ3NDEKTSV4RRFFQ69G5FA!",
            "81ARZ3NDEKTSV4RRFFQ69G5FAV",
            "ZZZZZZZZZZZZZZZZZZZZZZZZZZ"
        ]
        for input in inputs {
            #expect(throws: DevIdentifierError.invalidULID(input)) {
                try service.inspectULID(input)
            }
        }
    }

    @Test("ULID generation rejects out-of-range dates")
    func ulidRejectsOutOfRangeDates() {
        let negative = captureIdentifierError { _ = try service.generateULID(date: Date(timeIntervalSince1970: -5)) }
        let bulk = captureIdentifierError { _ = try service.generateULIDs(count: 2, date: Date(timeIntervalSince1970: -5)) }
        #expect(isInvalidConfiguration(negative))
        #expect(isInvalidConfiguration(bulk))
    }

    // MARK: NanoID

    @Test("NanoID defaults to 21 characters from the default alphabet")
    func nanoIDDefaults() throws {
        let alphabet = Set(DevIdentifierService.defaultNanoIDAlphabet)
        let id = try service.generateNanoID()
        #expect(id.count == 21)
        #expect(id.allSatisfy { alphabet.contains($0) })
        let other = try service.generateNanoID()
        #expect(id != other)
    }

    @Test("NanoID honours custom length and custom alphabet")
    func nanoIDCustom() throws {
        let hexAlphabet = "0123456789abcdef"
        let allowed = Set(hexAlphabet)
        let id = try service.generateNanoID(length: 64, alphabet: hexAlphabet)
        #expect(id.count == 64)
        #expect(id.allSatisfy { allowed.contains($0) })

        let single = try service.generateNanoID(length: 1)
        #expect(single.count == 1)

        // Duplicate alphabet characters collapse to the unique set.
        let binary = try service.generateNanoID(length: 40, alphabet: "aabb")
        #expect(binary.allSatisfy { $0 == "a" || $0 == "b" })
    }

    @Test("NanoID rejects invalid configuration")
    func nanoIDRejectsInvalid() {
        var oversized = ""
        for offset in 0..<257 {
            if let scalar = Unicode.Scalar(0x4E00 + offset) {
                oversized.append(Character(scalar))
            }
        }
        let emptyAlphabet = captureIdentifierError { _ = try service.generateNanoID(alphabet: "") }
        let oneCharacter = captureIdentifierError { _ = try service.generateNanoID(alphabet: "a") }
        let duplicatesOnly = captureIdentifierError { _ = try service.generateNanoID(alphabet: "aaaa") }
        let zeroLength = captureIdentifierError { _ = try service.generateNanoID(length: 0) }
        let negativeLength = captureIdentifierError { _ = try service.generateNanoID(length: -5) }
        let tooLargeAlphabet = captureIdentifierError { _ = try service.generateNanoID(alphabet: oversized) }
        #expect(isInvalidConfiguration(emptyAlphabet))
        #expect(isInvalidConfiguration(oneCharacter))
        #expect(isInvalidConfiguration(duplicatesOnly))
        #expect(isInvalidConfiguration(zeroLength))
        #expect(isInvalidConfiguration(negativeLength))
        #expect(isInvalidConfiguration(tooLargeAlphabet))
    }

    // MARK: Passwords

    @Test("Password length is exact and options clamp to 4...256")
    func passwordLengthAndClamping() throws {
        let defaultResult = try service.generatePassword()
        #expect(defaultResult.value.count == 24)

        #expect(PasswordGeneratorOptions(length: 1).length == 4)
        #expect(PasswordGeneratorOptions(length: 1_000).length == 256)
        var mutable = PasswordGeneratorOptions()
        mutable.length = 9_999
        #expect(mutable.length == 256)
        mutable.length = -3
        #expect(mutable.length == 4)

        for length in [4, 16, 64, 256] {
            let result = try service.generatePassword(options: PasswordGeneratorOptions(length: length))
            #expect(result.value.count == length)
        }
        let low = try service.generatePassword(options: PasswordGeneratorOptions(length: 0))
        let high = try service.generatePassword(options: PasswordGeneratorOptions(length: 5_000))
        #expect(low.value.count == 4)
        #expect(high.value.count == 256)
    }

    @Test("Password contains every enabled character class")
    func passwordIncludesEveryEnabledClass() throws {
        // Minimum length (4) with four classes is the tightest case for the guarantee.
        for _ in 0..<100 {
            let result = try service.generatePassword(options: PasswordGeneratorOptions(length: 4))
            let value = result.value
            let hasUpper = value.contains { $0.isASCII && $0.isUppercase }
            let hasLower = value.contains { $0.isASCII && $0.isLowercase }
            let hasDigit = value.contains { $0.isASCII && $0.isNumber }
            let hasSymbol = value.contains { Self.symbols.contains($0) }
            #expect(hasUpper)
            #expect(hasLower)
            #expect(hasDigit)
            #expect(hasSymbol)
        }
    }

    @Test("Password restricted to a single enabled class")
    func passwordSingleClass() throws {
        let digitsOnly = PasswordGeneratorOptions(
            length: 32,
            includeUppercase: false,
            includeLowercase: false,
            includeDigits: true,
            includeSymbols: false
        )
        let digitResult = try service.generatePassword(options: digitsOnly)
        #expect(digitResult.value.allSatisfy { $0.isASCII && $0.isNumber })

        let symbolsOnly = PasswordGeneratorOptions(
            length: 32,
            includeUppercase: false,
            includeLowercase: false,
            includeDigits: false,
            includeSymbols: true
        )
        let symbolResult = try service.generatePassword(options: symbolsOnly)
        #expect(symbolResult.value.allSatisfy { Self.symbols.contains($0) })
    }

    @Test("excludeAmbiguous removes 0 O o 1 l I and |")
    func passwordExcludesAmbiguous() throws {
        let options = PasswordGeneratorOptions(length: 128, excludeAmbiguous: true)
        for _ in 0..<50 {
            let result = try service.generatePassword(options: options)
            let clean = result.value.allSatisfy { !Self.ambiguous.contains($0) }
            #expect(result.value.count == 128)
            #expect(clean)
        }
    }

    @Test("Password entropy follows length × log2(pool size)")
    func passwordEntropyFormula() throws {
        let alnumLower = PasswordGeneratorOptions(
            length: 16,
            includeUppercase: false,
            includeLowercase: true,
            includeDigits: true,
            includeSymbols: false
        )
        let alnumResult = try service.generatePassword(options: alnumLower)
        let expectedAlnum = 16.0 * log2(36.0)
        #expect(abs(alnumResult.entropyBits - expectedAlnum) < 1e-9)

        // Ambiguity filtering leaves 24 lowercase + 8 digits = 32 symbols = exactly 5 bits each.
        let unambiguous = PasswordGeneratorOptions(
            length: 20,
            includeUppercase: false,
            includeLowercase: true,
            includeDigits: true,
            includeSymbols: false,
            excludeAmbiguous: true
        )
        let unambiguousResult = try service.generatePassword(options: unambiguous)
        #expect(abs(unambiguousResult.entropyBits - 100.0) < 1e-9)
        #expect(unambiguousResult.strength == .veryStrong)

        let full = try service.generatePassword(options: PasswordGeneratorOptions(length: 24))
        let expectedFull = 24.0 * log2(90.0)
        #expect(abs(full.entropyBits - expectedFull) < 1e-9)
    }

    @Test("Password strength progresses from weak to very strong")
    func passwordStrengthProgression() throws {
        func strength(forLength length: Int) throws -> PasswordStrength {
            let options = PasswordGeneratorOptions(
                length: length,
                includeUppercase: false,
                includeLowercase: true,
                includeDigits: false,
                includeSymbols: false
            )
            return try service.generatePassword(options: options).strength
        }
        // Lowercase-only ≈ 4.70 bits per character.
        let weak = try strength(forLength: 4)
        let fair = try strength(forLength: 10)
        let strong = try strength(forLength: 14)
        let veryStrong = try strength(forLength: 20)
        #expect(weak == .weak)
        #expect(fair == .fair)
        #expect(strong == .strong)
        #expect(veryStrong == .veryStrong)
        #expect(PasswordStrength.veryStrong.rawValue == "Very Strong")
    }

    @Test("Password generation throws when every class is disabled")
    func passwordRequiresAClass() {
        let options = PasswordGeneratorOptions(
            length: 16,
            includeUppercase: false,
            includeLowercase: false,
            includeDigits: false,
            includeSymbols: false
        )
        let error = captureIdentifierError { _ = try service.generatePassword(options: options) }
        #expect(isInvalidConfiguration(error))
    }

    @Test("Consecutive passwords differ")
    func passwordsDiffer() throws {
        let first = try service.generatePassword()
        let second = try service.generatePassword()
        #expect(first.value != second.value)
    }

    // MARK: API keys

    @Test("API key uses prefix and Base64URL without +, / or =")
    func apiKeyBase64URL() throws {
        let urlSafe = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        for _ in 0..<50 {
            let result = try service.generateAPIKey(prefix: "pk_live_", byteCount: 32, base64URL: true)
            let body = String(result.value.dropFirst("pk_live_".count))
            #expect(result.value.hasPrefix("pk_live_"))
            #expect(body.count == 43)
            #expect(body.allSatisfy { urlSafe.contains($0) })
            #expect(!body.contains("+"))
            #expect(!body.contains("/"))
            #expect(!body.contains("="))
        }
    }

    @Test("API key hex encoding is lowercase with exact entropy")
    func apiKeyHex() throws {
        let result = try service.generateAPIKey(prefix: "sk_test_", byteCount: 16, base64URL: false)
        let body = String(result.value.dropFirst("sk_test_".count))
        #expect(result.value.hasPrefix("sk_test_"))
        #expect(body.count == 32)
        #expect(body.allSatisfy { Self.hexDigits.contains($0) })
        #expect(result.entropyBits == Double(16 * 8))
        #expect(result.strength == .veryStrong)
    }

    @Test("API key entropy is byteCount × 8 and drives strength")
    func apiKeyEntropyAndStrength() throws {
        let counts: [Int] = [1, 4, 8, 10, 16, 32, 1_024]
        for byteCount in counts {
            let result = try service.generateAPIKey(byteCount: byteCount)
            #expect(result.entropyBits == Double(byteCount * 8))
        }
        let weak = try service.generateAPIKey(byteCount: 4)
        let fair = try service.generateAPIKey(byteCount: 8)
        let strong = try service.generateAPIKey(byteCount: 10)
        let veryStrong = try service.generateAPIKey(byteCount: 16)
        #expect(weak.strength == .weak)
        #expect(fair.strength == .fair)
        #expect(strong.strength == .strong)
        #expect(veryStrong.strength == .veryStrong)
    }

    @Test("API key supports an empty prefix and is unique per call")
    func apiKeyEmptyPrefixAndUniqueness() throws {
        let first = try service.generateAPIKey(prefix: "", byteCount: 24, base64URL: false)
        let second = try service.generateAPIKey(prefix: "", byteCount: 24, base64URL: false)
        #expect(first.value.count == 48)
        #expect(first.value != second.value)
    }

    @Test("API key rejects invalid byte counts")
    func apiKeyRejectsInvalidByteCount() {
        for byteCount in [0, -1, 1_025, 100_000] {
            let error = captureIdentifierError { _ = try service.generateAPIKey(byteCount: byteCount) }
            #expect(isInvalidConfiguration(error))
        }
    }

    @Test("Identifier error descriptions are human readable")
    func identifierErrorDescriptions() {
        let uuid = DevIdentifierError.invalidUUID("abc").errorDescription ?? ""
        let ulid = DevIdentifierError.invalidULID("abc").errorDescription ?? ""
        let config = DevIdentifierError.invalidConfiguration("Enable at least one character set.").errorDescription
        #expect(uuid.contains("abc"))
        #expect(ulid.contains("abc"))
        #expect(config == "Enable at least one character set.")
    }
}
