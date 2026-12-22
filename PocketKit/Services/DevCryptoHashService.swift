//
//  DevCryptoHashService.swift
//  PocketKit
//
//  Offline hash, HMAC and streaming checksum engine.
//  Standalone: depends only on Foundation, CryptoKit and Security.
//

import Foundation
import CryptoKit
import Security

// MARK: - Models

/// Digest algorithms supported by the hash engine.
nonisolated enum DevHashAlgorithm: String, CaseIterable, Identifiable, Codable, Sendable {
    case crc32 = "CRC32"
    case md5 = "MD5"
    case sha1 = "SHA-1"
    case sha256 = "SHA-256"
    case sha384 = "SHA-384"
    case sha512 = "SHA-512"

    nonisolated var id: String { rawValue }

    /// Number of hexadecimal characters in a digest produced by this algorithm.
    nonisolated var hexLength: Int {
        switch self {
        case .crc32: return 8
        case .md5: return 32
        case .sha1: return 40
        case .sha256: return 64
        case .sha384: return 96
        case .sha512: return 128
        }
    }

    /// `true` for algorithms that must not be relied upon for security (integrity-only use).
    nonisolated var isCryptographicallyBroken: Bool {
        switch self {
        case .crc32, .md5, .sha1: return true
        case .sha256, .sha384, .sha512: return false
        }
    }

    /// Infers the algorithm from a hex digest length (all supported lengths are unique).
    nonisolated static func detect(fromHexDigestLength length: Int) -> DevHashAlgorithm? {
        allCases.first { $0.hexLength == length }
    }
}

/// HMAC variants supported by the hash engine.
nonisolated enum DevHMACAlgorithm: String, CaseIterable, Identifiable, Codable, Sendable {
    case md5 = "HMAC-MD5"
    case sha1 = "HMAC-SHA1"
    case sha256 = "HMAC-SHA256"
    case sha384 = "HMAC-SHA384"
    case sha512 = "HMAC-SHA512"

    nonisolated var id: String { rawValue }
}

/// A single digest rendered as hex and Base64.
nonisolated struct DevHashResult: Identifiable, Equatable, Sendable {
    nonisolated var id: String { algorithm.rawValue }
    let algorithm: DevHashAlgorithm
    let hex: String
    let base64: String
}

/// Result of comparing a user-supplied checksum against computed digests.
nonisolated struct ChecksumVerificationResult: Equatable, Sendable {
    let isMatch: Bool
    let detectedAlgorithm: DevHashAlgorithm?
    let normalizedExpected: String
    let actualDigest: String?
}

/// Errors thrown by file hashing.
nonisolated enum DevCryptoHashError: Error, LocalizedError, Equatable, Sendable {
    case fileNotFound(String)
    case fileReadFailed(String)

    nonisolated var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "File not found: \(path)"
        case .fileReadFailed(let reason):
            return "Unable to read file: \(reason)"
        }
    }
}

// MARK: - CRC32

/// Streaming IEEE 802.3 CRC-32 (reflected polynomial `0xEDB88320`), compatible with `zlib.crc32`.
/// `"123456789"` → `cbf43926`.
nonisolated struct CRC32Hasher: Sendable {
    nonisolated private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB8_8320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    private var state: UInt32 = 0xFFFF_FFFF

    nonisolated init() {}

    nonisolated mutating func update(data: Data) {
        data.withUnsafeBytes { buffer in
            update(bufferPointer: buffer)
        }
    }

    nonisolated mutating func update(bufferPointer: UnsafeRawBufferPointer) {
        var crc = state
        Self.table.withUnsafeBufferPointer { table in
            for byte in bufferPointer {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        state = crc
    }

    /// Final CRC value.
    nonisolated var value: UInt32 { state ^ 0xFFFF_FFFF }

    /// Big-endian 4-byte digest.
    nonisolated func finalize() -> Data {
        let crc = value
        return Data([
            UInt8(truncatingIfNeeded: crc >> 24),
            UInt8(truncatingIfNeeded: crc >> 16),
            UInt8(truncatingIfNeeded: crc >> 8),
            UInt8(truncatingIfNeeded: crc)
        ])
    }
}

// MARK: - Service

/// Stateless, thread-safe hashing / HMAC / checksum service.
nonisolated final class DevCryptoHashService: Sendable {
    nonisolated static let shared = DevCryptoHashService()

    nonisolated init() {}

    // MARK: Text & Data Hashing

    nonisolated func hash(data: Data, algorithm: DevHashAlgorithm, uppercase: Bool = false) -> DevHashResult {
        var hasher = MultiAlgorithmHasher(algorithms: [algorithm])
        hasher.update(data)
        return hasher.finalize(uppercase: uppercase)[0]
    }

    nonisolated func hash(text: String, algorithm: DevHashAlgorithm, uppercase: Bool = false) -> DevHashResult {
        hash(data: Data(text.utf8), algorithm: algorithm, uppercase: uppercase)
    }

    /// Computes all algorithms in `DevHashAlgorithm.allCases` order in a single pass.
    nonisolated func hashAll(data: Data, uppercase: Bool = false) -> [DevHashResult] {
        var hasher = MultiAlgorithmHasher(algorithms: DevHashAlgorithm.allCases)
        hasher.update(data)
        return hasher.finalize(uppercase: uppercase)
    }

    nonisolated func hashAll(text: String, uppercase: Bool = false) -> [DevHashResult] {
        hashAll(data: Data(text.utf8), uppercase: uppercase)
    }

    // MARK: HMAC

    nonisolated func hmac(
        data: Data,
        key: Data,
        algorithm: DevHMACAlgorithm,
        uppercase: Bool = false
    ) -> (hex: String, base64: String) {
        let symmetricKey = SymmetricKey(data: key)
        let mac: Data
        switch algorithm {
        case .md5:
            mac = Data(HMAC<Insecure.MD5>.authenticationCode(for: data, using: symmetricKey))
        case .sha1:
            mac = Data(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: symmetricKey))
        case .sha256:
            mac = Data(HMAC<SHA256>.authenticationCode(for: data, using: symmetricKey))
        case .sha384:
            mac = Data(HMAC<SHA384>.authenticationCode(for: data, using: symmetricKey))
        case .sha512:
            mac = Data(HMAC<SHA512>.authenticationCode(for: data, using: symmetricKey))
        }
        return (Self.hexEncoded(mac, uppercase: uppercase), mac.base64EncodedString())
    }

    nonisolated func hmac(
        text: String,
        key: String,
        algorithm: DevHMACAlgorithm,
        uppercase: Bool = false
    ) -> (hex: String, base64: String) {
        hmac(data: Data(text.utf8), key: Data(key.utf8), algorithm: algorithm, uppercase: uppercase)
    }

    // MARK: Streaming File Hashing

    /// Hashes a file in fixed-size chunks with constant memory, updating every requested hasher in one pass.
    /// Runs off the caller's actor (`@concurrent`) and checks for cancellation before each chunk.
    @concurrent
    nonisolated func hashFile(
        at url: URL,
        algorithms: [DevHashAlgorithm] = DevHashAlgorithm.allCases,
        uppercase: Bool = false,
        chunkSize: Int = 65_536
    ) async throws -> [DevHashResult] {
        let path = url.path(percentEncoded: false)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw DevCryptoHashError.fileNotFound(path)
        }
        guard !isDirectory.boolValue else {
            throw DevCryptoHashError.fileReadFailed("\(path) is a directory.")
        }

        var hasher = MultiAlgorithmHasher(algorithms: algorithms)
        guard !hasher.isEmpty else { return [] }

        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw DevCryptoHashError.fileReadFailed(error.localizedDescription)
        }
        defer { try? handle.close() }

        let readSize = max(1, chunkSize)
        while true {
            try Task.checkCancellation()
            // Drain autoreleased buffers every chunk so multi-GB files stay at O(1) memory.
            let reachedEnd = try Self.withAutoreleasePool { () throws -> Bool in
                let chunk: Data?
                do {
                    chunk = try handle.read(upToCount: readSize)
                } catch {
                    throw DevCryptoHashError.fileReadFailed(error.localizedDescription)
                }
                guard let chunk, !chunk.isEmpty else { return true }
                hasher.update(chunk)
                return false
            }
            if reachedEnd { break }
        }

        return hasher.finalize(uppercase: uppercase)
    }

    // MARK: Checksum Verification

    /// Normalizes `expected`, detects its algorithm by length and compares it in constant time.
    nonisolated func verifyChecksum(expected: String, against results: [DevHashResult]) -> ChecksumVerificationResult {
        let normalized = Self.normalizeHexDigest(expected)

        guard !normalized.isEmpty,
              normalized.utf8.allSatisfy(Self.isHexDigit),
              let algorithm = DevHashAlgorithm.detect(fromHexDigestLength: normalized.count) else {
            return ChecksumVerificationResult(
                isMatch: false,
                detectedAlgorithm: nil,
                normalizedExpected: normalized,
                actualDigest: nil
            )
        }

        guard let result = results.first(where: { $0.algorithm == algorithm }) else {
            return ChecksumVerificationResult(
                isMatch: false,
                detectedAlgorithm: algorithm,
                normalizedExpected: normalized,
                actualDigest: nil
            )
        }

        let actual = result.hex.lowercased()
        return ChecksumVerificationResult(
            isMatch: constantTimeEqual(Data(normalized.utf8), Data(actual.utf8)),
            detectedAlgorithm: algorithm,
            normalizedExpected: normalized,
            actualDigest: actual
        )
    }

    /// Compares two byte buffers without early exit so timing does not leak the mismatch position.
    /// Lengths are treated as public information.
    nonisolated func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (left, right) in zip(lhs, rhs) {
            difference |= left ^ right
        }
        return difference == 0
    }

    // MARK: - Private Helpers

    /// Lowercases, strips a leading `0x`, and removes whitespace, `:` and `-` separators.
    nonisolated private static func normalizeHexDigest(_ input: String) -> String {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("0x") {
            value.removeFirst(2)
        }
        return String(value.unicodeScalars.filter { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar) && scalar != ":" && scalar != "-"
        }.map(Character.init))
    }

    nonisolated private static func isHexDigit(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "a")...UInt8(ascii: "f"),
             UInt8(ascii: "A")...UInt8(ascii: "F"):
            return true
        default:
            return false
        }
    }

    nonisolated fileprivate static func hexEncoded(_ data: Data, uppercase: Bool) -> String {
        let digits = Array((uppercase ? "0123456789ABCDEF" : "0123456789abcdef").utf8)
        var output = [UInt8]()
        output.reserveCapacity(data.count * 2)
        for byte in data {
            output.append(digits[Int(byte >> 4)])
            output.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
    }

    nonisolated private static func withAutoreleasePool<T>(_ body: () throws -> T) rethrows -> T {
        #if canImport(ObjectiveC)
        return try autoreleasepool(invoking: body)
        #else
        return try body()
        #endif
    }
}

// MARK: - Multi-Algorithm Hasher

/// Holds one incremental hasher per requested algorithm so data is traversed only once.
nonisolated private struct MultiAlgorithmHasher {
    private let order: [DevHashAlgorithm]
    private var crc32: CRC32Hasher?
    private var md5: Insecure.MD5?
    private var sha1: Insecure.SHA1?
    private var sha256: SHA256?
    private var sha384: SHA384?
    private var sha512: SHA512?

    nonisolated init(algorithms: [DevHashAlgorithm]) {
        // De-duplicate while preserving the caller's order.
        var seen = Set<DevHashAlgorithm>()
        order = algorithms.filter { seen.insert($0).inserted }
        for algorithm in order {
            switch algorithm {
            case .crc32: crc32 = CRC32Hasher()
            case .md5: md5 = Insecure.MD5()
            case .sha1: sha1 = Insecure.SHA1()
            case .sha256: sha256 = SHA256()
            case .sha384: sha384 = SHA384()
            case .sha512: sha512 = SHA512()
            }
        }
    }

    nonisolated var isEmpty: Bool { order.isEmpty }

    nonisolated mutating func update(_ data: Data) {
        crc32?.update(data: data)
        md5?.update(data: data)
        sha1?.update(data: data)
        sha256?.update(data: data)
        sha384?.update(data: data)
        sha512?.update(data: data)
    }

    nonisolated func finalize(uppercase: Bool) -> [DevHashResult] {
        order.compactMap { algorithm -> DevHashResult? in
            let digest: Data?
            switch algorithm {
            case .crc32: digest = crc32?.finalize()
            case .md5: digest = md5.map { Data($0.finalize()) }
            case .sha1: digest = sha1.map { Data($0.finalize()) }
            case .sha256: digest = sha256.map { Data($0.finalize()) }
            case .sha384: digest = sha384.map { Data($0.finalize()) }
            case .sha512: digest = sha512.map { Data($0.finalize()) }
            }
            guard let digest else { return nil }
            return DevHashResult(
                algorithm: algorithm,
                hex: DevCryptoHashService.hexEncoded(digest, uppercase: uppercase),
                base64: digest.base64EncodedString()
            )
        }
    }
}
