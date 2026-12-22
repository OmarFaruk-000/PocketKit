//
//  DevJWTService.swift
//  PocketKit
//
//  Offline JWT debugger, HMAC verifier and signer.
//  Standalone: depends only on Foundation, CryptoKit and Security.
//

import Foundation
import CryptoKit
import Security

// MARK: - Models

/// HMAC-based JWS algorithms supported for verification and signing.
nonisolated enum JWTHMACAlgorithm: String, CaseIterable, Identifiable, Codable, Sendable {
    case hs256 = "HS256"
    case hs384 = "HS384"
    case hs512 = "HS512"

    nonisolated var id: String { rawValue }
}

/// Outcome of signature verification for a decoded token.
nonisolated enum JWTSignatureStatus: Equatable, Sendable {
    /// No secret was provided, so the signature was not checked.
    case unverified
    /// The HMAC signature matches the provided secret.
    case valid(algorithm: JWTHMACAlgorithm)
    /// The signature could not be verified.
    case invalid(reason: String)
    /// The token uses an algorithm that cannot be verified with a shared secret (e.g. `RS256`, `ES256`, `none`).
    case unsupportedAlgorithm(String)
}

/// Time-based validity of a token evaluated against a reference date.
nonisolated enum JWTTimeValidity: Equatable, Sendable {
    /// Token is currently valid. `expiresIn` is `nil` when the token has no `exp` claim.
    case valid(expiresIn: TimeInterval?)
    /// Token expired `expiredAgo` seconds before the reference date.
    case expired(expiredAgo: TimeInterval)
    /// Token's `nbf` lies in the future; becomes valid in `validIn` seconds.
    case notYetValid(validIn: TimeInterval)
}

/// Registered claims (RFC 7519 §4.1) extracted from the payload.
nonisolated struct JWTStandardClaims: Equatable, Sendable {
    let issuer: String?
    let subject: String?
    let audience: [String]
    let jwtID: String?
    let issuedAt: Date?
    let notBefore: Date?
    let expiresAt: Date?
}

/// Fully decoded and analysed JWT.
nonisolated struct DecodedJWT: Equatable, Sendable {
    let rawToken: String
    let rawHeaderSegment: String
    let rawPayloadSegment: String
    let rawSignatureSegment: String
    let algorithm: String?
    let tokenType: String?
    let keyID: String?
    let headerJSON: String
    let payloadJSON: String
    let claims: JWTStandardClaims
    let timeValidity: JWTTimeValidity
    let signatureStatus: JWTSignatureStatus
}

/// Errors thrown while decoding or signing tokens.
nonisolated enum DevJWTError: Error, LocalizedError, Equatable, Sendable {
    case emptyToken
    case malformedSegmentCount(Int)
    case invalidBase64URL(segment: String)
    case invalidJSON(segment: String)
    case invalidSecretBase64
    case signingFailed(String)

    nonisolated var errorDescription: String? {
        switch self {
        case .emptyToken:
            return "The token is empty."
        case .malformedSegmentCount(let count):
            return "A JWT must contain exactly 3 dot-separated segments (found \(count))."
        case .invalidBase64URL(let segment):
            return "The \(segment) segment is not valid Base64URL."
        case .invalidJSON(let segment):
            return "The \(segment) segment is not a valid JSON object."
        case .invalidSecretBase64:
            return "The secret is not valid Base64 or Base64URL."
        case .signingFailed(let reason):
            return "Signing failed: \(reason)"
        }
    }
}

// MARK: - Service

/// Stateless, thread-safe JWT decoder / verifier / signer.
nonisolated final class DevJWTService: Sendable {
    nonisolated static let shared = DevJWTService()

    nonisolated init() {}

    // MARK: Decode & Verify

    /// Decodes a JWT, extracts standard claims, evaluates time validity and (optionally) verifies an HMAC signature.
    nonisolated func decode(
        _ rawInput: String,
        secret: String? = nil,
        secretIsBase64Encoded: Bool = false,
        now: Date = Date()
    ) throws -> DecodedJWT {
        let token = Self.normalizeToken(rawInput)
        guard !token.isEmpty else { throw DevJWTError.emptyToken }

        let segments = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 3 else {
            throw DevJWTError.malformedSegmentCount(segments.count)
        }

        let headerSegment = segments[0]
        let payloadSegment = segments[1]
        let signatureSegment = segments[2]

        guard let headerData = Self.base64URLDecode(headerSegment) else {
            throw DevJWTError.invalidBase64URL(segment: "header")
        }
        guard let headerObject = Self.jsonObject(from: headerData) else {
            throw DevJWTError.invalidJSON(segment: "header")
        }
        guard let payloadData = Self.base64URLDecode(payloadSegment) else {
            throw DevJWTError.invalidBase64URL(segment: "payload")
        }
        guard let payloadObject = Self.jsonObject(from: payloadData) else {
            throw DevJWTError.invalidJSON(segment: "payload")
        }

        let headerJSON = try Self.prettyPrintedJSON(headerObject, segment: "header")
        let payloadJSON = try Self.prettyPrintedJSON(payloadObject, segment: "payload")

        let algorithm = headerObject["alg"] as? String
        let claims = Self.extractClaims(from: payloadObject)

        let signatureStatus = try Self.evaluateSignature(
            algorithm: algorithm,
            signingInput: "\(headerSegment).\(payloadSegment)",
            signatureSegment: signatureSegment,
            secret: secret,
            secretIsBase64Encoded: secretIsBase64Encoded
        )

        return DecodedJWT(
            rawToken: token,
            rawHeaderSegment: headerSegment,
            rawPayloadSegment: payloadSegment,
            rawSignatureSegment: signatureSegment,
            algorithm: algorithm,
            tokenType: headerObject["typ"] as? String,
            keyID: headerObject["kid"] as? String,
            headerJSON: headerJSON,
            payloadJSON: payloadJSON,
            claims: claims,
            timeValidity: Self.timeValidity(for: claims, now: now),
            signatureStatus: signatureStatus
        )
    }

    // MARK: Sign

    /// Builds and HMAC-signs a compact JWS (`header.payload.signature`).
    nonisolated func sign(
        payloadJSON: String,
        algorithm: JWTHMACAlgorithm = .hs256,
        secret: String,
        secretIsBase64Encoded: Bool = false,
        keyID: String? = nil,
        extraHeaderJSON: String? = nil
    ) throws -> String {
        guard !secret.isEmpty else {
            throw DevJWTError.signingFailed("Secret must not be empty.")
        }
        guard let payloadObject = Self.jsonObject(from: Data(payloadJSON.utf8)) else {
            throw DevJWTError.invalidJSON(segment: "payload")
        }

        // Extra header fields are merged first so the canonical fields below stay authoritative.
        var header: [String: Any] = [:]
        if let extra = extraHeaderJSON?.trimmingCharacters(in: .whitespacesAndNewlines), !extra.isEmpty {
            guard let extraObject = Self.jsonObject(from: Data(extra.utf8)) else {
                throw DevJWTError.invalidJSON(segment: "extra header")
            }
            header = extraObject
        }
        header["alg"] = algorithm.rawValue
        if header["typ"] == nil {
            header["typ"] = "JWT"
        }
        if let keyID, !keyID.isEmpty {
            header["kid"] = keyID
        }

        let headerData = try Self.compactJSONData(header)
        let payloadData = try Self.compactJSONData(payloadObject)
        let key = try Self.resolveKey(secret, base64Encoded: secretIsBase64Encoded)

        let headerSegment = Self.base64URLEncode(headerData)
        let payloadSegment = Self.base64URLEncode(payloadData)
        let signingInput = Data("\(headerSegment).\(payloadSegment)".utf8)
        let signature = Self.hmacSignature(algorithm, key: key, message: signingInput)

        return "\(headerSegment).\(payloadSegment).\(Self.base64URLEncode(signature))"
    }

    // MARK: Formatting

    /// Concise human-readable duration for countdown badges, e.g. `"45s"`, `"2h 15m"`, `"3d 4h"`.
    nonisolated func formatRelativeDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "∞" }
        // Cap to avoid Int overflow for absurd values while staying far beyond realistic token lifetimes.
        let total = Int(min(abs(seconds), 1e15).rounded(.down))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60

        if days > 0 {
            return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        }
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        if minutes > 0 {
            return secs > 0 ? "\(minutes)m \(secs)s" : "\(minutes)m"
        }
        return "\(secs)s"
    }

    // MARK: - Private Helpers

    /// Trims whitespace and strips an optional, case-insensitive `Bearer` prefix.
    nonisolated private static func normalizeToken(_ rawInput: String) -> String {
        var token = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let scheme = "bearer"
        if token.count > scheme.count,
           token.prefix(scheme.count).lowercased() == scheme,
           let separator = token.dropFirst(scheme.count).first,
           separator.isWhitespace {
            token = String(token.dropFirst(scheme.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return token
    }

    /// Decodes Base64URL (or standard Base64), tolerating missing or present `=` padding.
    nonisolated private static func base64URLDecode(_ string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.hasSuffix("=") {
            base64.removeLast()
        }
        let remainder = base64.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }

    /// Base64URL encoding without `=` padding (RFC 7515 §2).
    nonisolated private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Parses data as a top-level JSON object.
    nonisolated private static func jsonObject(from data: Data) -> [String: Any]? {
        guard !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: data, options: []) else {
            return nil
        }
        return object as? [String: Any]
    }

    nonisolated private static func prettyPrintedJSON(_ object: [String: Any], segment: String) throws -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ),
              let string = String(data: data, encoding: .utf8) else {
            throw DevJWTError.invalidJSON(segment: segment)
        }
        return string
    }

    nonisolated private static func compactJSONData(_ object: [String: Any]) throws -> Data {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.sortedKeys, .withoutEscapingSlashes]
              ) else {
            throw DevJWTError.signingFailed("Unable to serialize JSON.")
        }
        return data
    }

    nonisolated private static func extractClaims(from payload: [String: Any]) -> JWTStandardClaims {
        let audience: [String]
        if let single = payload["aud"] as? String {
            audience = [single]
        } else if let many = payload["aud"] as? [Any] {
            audience = many.compactMap { $0 as? String }
        } else {
            audience = []
        }

        return JWTStandardClaims(
            issuer: payload["iss"] as? String,
            subject: payload["sub"] as? String,
            audience: audience,
            jwtID: payload["jti"] as? String,
            issuedAt: timestamp(from: payload["iat"]),
            notBefore: timestamp(from: payload["nbf"]),
            expiresAt: timestamp(from: payload["exp"])
        )
    }

    /// Converts an integer / floating NumericDate (or numeric string) into a `Date`. Booleans are rejected.
    nonisolated private static func timestamp(from value: Any?) -> Date? {
        guard let value else { return nil }
        if let number = value as? NSNumber {
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            let seconds = number.doubleValue
            return seconds.isFinite ? Date(timeIntervalSince1970: seconds) : nil
        }
        if let string = value as? String,
           let seconds = Double(string.trimmingCharacters(in: .whitespaces)),
           seconds.isFinite {
            return Date(timeIntervalSince1970: seconds)
        }
        return nil
    }

    nonisolated private static func timeValidity(for claims: JWTStandardClaims, now: Date) -> JWTTimeValidity {
        // RFC 7519 §4.1.4: the token MUST NOT be accepted on or after `exp`.
        if let expiresAt = claims.expiresAt, expiresAt <= now {
            return .expired(expiredAgo: now.timeIntervalSince(expiresAt))
        }
        if let notBefore = claims.notBefore, notBefore > now {
            return .notYetValid(validIn: notBefore.timeIntervalSince(now))
        }
        return .valid(expiresIn: claims.expiresAt.map { $0.timeIntervalSince(now) })
    }

    nonisolated private static func evaluateSignature(
        algorithm: String?,
        signingInput: String,
        signatureSegment: String,
        secret: String?,
        secretIsBase64Encoded: Bool
    ) throws -> JWTSignatureStatus {
        guard let secret, !secret.isEmpty else { return .unverified }
        let key = try resolveKey(secret, base64Encoded: secretIsBase64Encoded)

        guard let algorithm, !algorithm.isEmpty else {
            return .invalid(reason: "Header is missing the \"alg\" parameter.")
        }
        // JWS `alg` values are case-sensitive (RFC 7515 §4.1.1).
        guard let hmacAlgorithm = JWTHMACAlgorithm(rawValue: algorithm) else {
            return .unsupportedAlgorithm(algorithm)
        }
        guard !signatureSegment.isEmpty else {
            return .invalid(reason: "Token has no signature.")
        }
        guard let providedSignature = base64URLDecode(signatureSegment) else {
            return .invalid(reason: "Signature segment is not valid Base64URL.")
        }

        let expectedSignature = hmacSignature(hmacAlgorithm, key: key, message: Data(signingInput.utf8))
        guard providedSignature.count == expectedSignature.count else {
            return .invalid(reason: "Signature length does not match \(hmacAlgorithm.rawValue).")
        }
        return constantTimeEqual(providedSignature, expectedSignature)
            ? .valid(algorithm: hmacAlgorithm)
            : .invalid(reason: "Signature does not match the provided secret.")
    }

    /// Resolves secret bytes from UTF-8 or Base64/Base64URL.
    nonisolated private static func resolveKey(_ secret: String, base64Encoded: Bool) throws -> Data {
        guard base64Encoded else { return Data(secret.utf8) }
        let cleaned = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = base64URLDecode(cleaned), !data.isEmpty else {
            throw DevJWTError.invalidSecretBase64
        }
        return data
    }

    nonisolated private static func hmacSignature(_ algorithm: JWTHMACAlgorithm, key: Data, message: Data) -> Data {
        let symmetricKey = SymmetricKey(data: key)
        switch algorithm {
        case .hs256:
            return Data(HMAC<SHA256>.authenticationCode(for: message, using: symmetricKey))
        case .hs384:
            return Data(HMAC<SHA384>.authenticationCode(for: message, using: symmetricKey))
        case .hs512:
            return Data(HMAC<SHA512>.authenticationCode(for: message, using: symmetricKey))
        }
    }

    /// Compares two byte buffers without early exit so timing does not leak the mismatch position.
    nonisolated private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (left, right) in zip(lhs, rhs) {
            difference |= left ^ right
        }
        return difference == 0
    }
}
