//
//  DevIdentifierService.swift
//  PocketKit
//
//  Offline UUID v4/v7, ULID, NanoID, password and API-key generator.
//  Standalone: depends only on Foundation, CryptoKit and Security.
//  All randomness comes from `SecRandomCopyBytes` (CSPRNG).
//

import Foundation
import CryptoKit
import Security

// MARK: - Models

/// Details extracted from a UUID string.
nonisolated struct ParsedUUIDInfo: Equatable, Sendable {
    let canonical: String
    let version: Int
    /// `"RFC 4122 / 9562"`, `"NCS"`, `"Microsoft"` or `"Future"`.
    let variant: String
    /// Embedded Unix millisecond timestamp (UUID v7 only).
    let timestamp: Date?
}

/// Details extracted from a ULID string.
nonisolated struct ParsedULIDInfo: Equatable, Sendable {
    /// Uppercase 26-character Crockford Base32.
    let canonical: String
    let timestamp: Date
    let unixMilliseconds: UInt64
    /// 20 uppercase hex characters (80 bits).
    let randomnessHex: String
}

nonisolated enum PasswordStrength: String, Equatable, Sendable {
    case weak = "Weak"
    case fair = "Fair"
    case strong = "Strong"
    case veryStrong = "Very Strong"
}

/// Options for `DevIdentifierService.generatePassword(options:)`.
nonisolated struct PasswordGeneratorOptions: Equatable, Sendable {
    nonisolated static let lengthRange: ClosedRange<Int> = 4...256

    /// Password length, always clamped to `4...256`.
    var length: Int = 24 {
        didSet { length = Self.clampLength(length) }
    }
    var includeUppercase: Bool = true
    var includeLowercase: Bool = true
    var includeDigits: Bool = true
    var includeSymbols: Bool = true
    /// Excludes `0`, `O`, `o`, `1`, `l`, `I`, `|`.
    var excludeAmbiguous: Bool = false

    nonisolated init(
        length: Int = 24,
        includeUppercase: Bool = true,
        includeLowercase: Bool = true,
        includeDigits: Bool = true,
        includeSymbols: Bool = true,
        excludeAmbiguous: Bool = false
    ) {
        self.length = Self.clampLength(length)
        self.includeUppercase = includeUppercase
        self.includeLowercase = includeLowercase
        self.includeDigits = includeDigits
        self.includeSymbols = includeSymbols
        self.excludeAmbiguous = excludeAmbiguous
    }

    nonisolated static func clampLength(_ value: Int) -> Int {
        min(max(value, lengthRange.lowerBound), lengthRange.upperBound)
    }
}

/// A generated secret with its estimated strength.
nonisolated struct GeneratedSecretResult: Equatable, Sendable {
    let value: String
    let entropyBits: Double
    let strength: PasswordStrength
}

nonisolated enum DevIdentifierError: Error, LocalizedError, Equatable, Sendable {
    case invalidUUID(String)
    case invalidULID(String)
    case invalidConfiguration(String)
    case randomGenerationFailed

    nonisolated var errorDescription: String? {
        switch self {
        case .invalidUUID(let input):
            return "\"\(input)\" is not a valid UUID."
        case .invalidULID(let input):
            return "\"\(input)\" is not a valid ULID."
        case .invalidConfiguration(let reason):
            return reason
        case .randomGenerationFailed:
            return "The system random number generator failed."
        }
    }
}

// MARK: - Service

/// Stateless, thread-safe identifier and secret generator.
nonisolated final class DevIdentifierService: Sendable {
    nonisolated static let shared = DevIdentifierService()

    nonisolated static let defaultNanoIDAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"

    /// Crockford Base32 alphabet used by ULID.
    nonisolated private static let crockfordAlphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ".utf8)
    /// Largest value representable in a 48-bit millisecond timestamp (UUID v7 / ULID).
    nonisolated private static let maxTimestampMilliseconds: UInt64 = (1 << 48) - 1
    nonisolated private static let maxBulkCount = 500

    nonisolated private static let uppercaseCharacters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    nonisolated private static let lowercaseCharacters = Array("abcdefghijklmnopqrstuvwxyz")
    nonisolated private static let digitCharacters = Array("0123456789")
    nonisolated private static let symbolCharacters = Array("!@#$%^&*()-_=+[]{}<>?/~|.,:;")
    nonisolated private static let ambiguousCharacters: Set<Character> = ["0", "O", "o", "1", "l", "I", "|"]

    nonisolated init() {}

    // MARK: CSPRNG

    /// Returns `count` cryptographically secure random bytes.
    nonisolated func randomBytes(count: Int) throws -> [UInt8] {
        guard count >= 0 else {
            throw DevIdentifierError.invalidConfiguration("Byte count must not be negative.")
        }
        guard count > 0 else { return [] }

        var bytes = [UInt8](repeating: 0, count: count)
        let status = bytes.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw DevIdentifierError.randomGenerationFailed
        }
        return bytes
    }

    // MARK: UUID v4 / v7 (RFC 9562)

    nonisolated func generateUUIDv4(uppercase: Bool = false) -> String {
        var bytes: [UInt8]
        if let random = try? randomBytes(count: 16) {
            bytes = random
        } else {
            // Extremely unlikely fallback: Foundation's UUID is itself backed by the system CSPRNG.
            bytes = withUnsafeBytes(of: UUID().uuid) { Array($0) }
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x40 // version 4
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC 9562 variant `10`
        return Self.formatUUID(bytes, uppercase: uppercase)
    }

    nonisolated func generateUUIDv7(date: Date = Date(), uppercase: Bool = false) throws -> String {
        let milliseconds = try Self.unixMilliseconds(from: date)
        var bytes = try randomBytes(count: 16)

        // Bytes 0...5: 48-bit big-endian Unix epoch milliseconds.
        for index in 0..<6 {
            bytes[index] = UInt8(truncatingIfNeeded: milliseconds >> UInt64((5 - index) * 8))
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x70 // version 7
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC 9562 variant `10`
        return Self.formatUUID(bytes, uppercase: uppercase)
    }

    /// Generates `count` (clamped to `1...500`) UUIDs of version 4 or 7.
    nonisolated func generateUUIDs(version: Int, count: Int, uppercase: Bool = false) throws -> [String] {
        let total = min(max(count, 1), Self.maxBulkCount)
        switch version {
        case 4:
            return (0..<total).map { _ in generateUUIDv4(uppercase: uppercase) }
        case 7:
            return try (0..<total).map { _ in try generateUUIDv7(uppercase: uppercase) }
        default:
            throw DevIdentifierError.invalidConfiguration("Unsupported UUID version \(version). Supported versions: 4, 7.")
        }
    }

    /// Parses dashed, braced, `urn:uuid:` or bare 32-hex UUIDs.
    nonisolated func inspectUUID(_ input: String) throws -> ParsedUUIDInfo {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("urn:uuid:") {
            text.removeFirst("urn:uuid:".count)
        }
        if text.hasPrefix("{"), text.hasSuffix("}"), text.count >= 2 {
            text = String(text.dropFirst().dropLast())
        }

        var utf8 = Array(text.utf8)
        if utf8.count == 36 {
            let dash = UInt8(ascii: "-")
            guard utf8[8] == dash, utf8[13] == dash, utf8[18] == dash, utf8[23] == dash else {
                throw DevIdentifierError.invalidUUID(input)
            }
            utf8.removeAll { $0 == dash }
        }
        guard utf8.count == 32 else { throw DevIdentifierError.invalidUUID(input) }

        var bytes = [UInt8]()
        bytes.reserveCapacity(16)
        var index = 0
        while index < 32 {
            guard let high = Self.hexNibble(utf8[index]), let low = Self.hexNibble(utf8[index + 1]) else {
                throw DevIdentifierError.invalidUUID(input)
            }
            bytes.append(high << 4 | low)
            index += 2
        }

        let version = Int(bytes[6] >> 4)
        let variant: String
        let variantByte = bytes[8]
        if variantByte & 0x80 == 0 {
            variant = "NCS"
        } else if variantByte & 0xC0 == 0x80 {
            variant = "RFC 4122 / 9562"
        } else if variantByte & 0xE0 == 0xC0 {
            variant = "Microsoft"
        } else {
            variant = "Future"
        }

        var timestamp: Date?
        if version == 7 {
            let milliseconds = bytes[0..<6].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            timestamp = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        }

        return ParsedUUIDInfo(
            canonical: Self.formatUUID(bytes, uppercase: false),
            version: version,
            variant: variant,
            timestamp: timestamp
        )
    }

    // MARK: ULID (Crockford Base32)

    nonisolated func generateULID(date: Date = Date()) throws -> String {
        let milliseconds = try Self.unixMilliseconds(from: date)
        let randomness = try randomBytes(count: 10)
        return Self.encodeULID(milliseconds: milliseconds, randomness: randomness)
    }

    /// Generates `count` (clamped to `1...500`) ULIDs sharing one millisecond; randomness is
    /// incremented monotonically so the list sorts strictly ascending.
    nonisolated func generateULIDs(count: Int, date: Date = Date()) throws -> [String] {
        let total = min(max(count, 1), Self.maxBulkCount)
        let milliseconds = try Self.unixMilliseconds(from: date)
        var randomness = try randomBytes(count: 10)

        var results = [String]()
        results.reserveCapacity(total)
        for index in 0..<total {
            if index > 0 {
                guard Self.incrementBigEndian(&randomness) else {
                    throw DevIdentifierError.invalidConfiguration("ULID randomness overflowed within the same millisecond.")
                }
            }
            results.append(Self.encodeULID(milliseconds: milliseconds, randomness: randomness))
        }
        return results
    }

    nonisolated func inspectULID(_ input: String) throws -> ParsedULIDInfo {
        let normalized = String(
            input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().map { character -> Character in
                switch character {
                case "I", "L": return "1"
                case "O": return "0"
                default: return character
                }
            }
        )

        let utf8 = Array(normalized.utf8)
        guard utf8.count == 26 else { throw DevIdentifierError.invalidULID(input) }

        var values = [UInt8]()
        values.reserveCapacity(26)
        for byte in utf8 {
            guard let value = Self.crockfordValue(byte) else { throw DevIdentifierError.invalidULID(input) }
            values.append(value)
        }
        // 26 chars × 5 bits = 130 bits; the top 2 bits must be zero, so the first char must be <= '7'.
        guard values[0] <= 7 else { throw DevIdentifierError.invalidULID(input) }

        let milliseconds = values[0..<10].reduce(UInt64(0)) { ($0 << 5) | UInt64($1) }

        // Unpack the trailing 16 characters (80 bits) into 10 bytes.
        var randomness = [UInt8]()
        randomness.reserveCapacity(10)
        var buffer: UInt32 = 0
        var bitCount = 0
        for value in values[10...] {
            buffer = (buffer << 5) | UInt32(value)
            bitCount += 5
            if bitCount >= 8 {
                bitCount -= 8
                randomness.append(UInt8(truncatingIfNeeded: buffer >> UInt32(bitCount)))
            }
        }

        return ParsedULIDInfo(
            canonical: normalized,
            timestamp: Date(timeIntervalSince1970: Double(milliseconds) / 1000),
            unixMilliseconds: milliseconds,
            randomnessHex: Self.hexEncoded(randomness, uppercase: true)
        )
    }

    // MARK: NanoID

    /// Generates a NanoID using bitmask rejection sampling (zero modulo bias).
    nonisolated func generateNanoID(
        length: Int = 21,
        alphabet: String = DevIdentifierService.defaultNanoIDAlphabet
    ) throws -> String {
        guard length >= 1 else {
            throw DevIdentifierError.invalidConfiguration("NanoID length must be at least 1.")
        }
        // Duplicate characters would skew the distribution, so de-duplicate while preserving order.
        var seen = Set<Character>()
        let characters = alphabet.filter { seen.insert($0).inserted }
        let symbols = Array(characters)
        guard symbols.count >= 2 else {
            throw DevIdentifierError.invalidConfiguration("NanoID alphabet must contain at least 2 unique characters.")
        }
        guard symbols.count <= 256 else {
            throw DevIdentifierError.invalidConfiguration("NanoID alphabet must contain at most 256 unique characters.")
        }

        let indices = try uniformRandomIndices(count: length, upperBound: symbols.count)
        return String(indices.map { symbols[$0] })
    }

    // MARK: Passwords & API Keys

    nonisolated func generatePassword(
        options: PasswordGeneratorOptions = PasswordGeneratorOptions()
    ) throws -> GeneratedSecretResult {
        let length = PasswordGeneratorOptions.clampLength(options.length)

        var classes: [[Character]] = []
        if options.includeUppercase { classes.append(Self.uppercaseCharacters) }
        if options.includeLowercase { classes.append(Self.lowercaseCharacters) }
        if options.includeDigits { classes.append(Self.digitCharacters) }
        if options.includeSymbols { classes.append(Self.symbolCharacters) }
        if options.excludeAmbiguous {
            classes = classes.map { $0.filter { !Self.ambiguousCharacters.contains($0) } }
        }
        classes.removeAll { $0.isEmpty }

        guard !classes.isEmpty else {
            throw DevIdentifierError.invalidConfiguration("Enable at least one character set.")
        }

        let pool = classes.flatMap { $0 }
        var characters = [Character]()
        characters.reserveCapacity(length)

        // Guarantee at least one character from every enabled class.
        if length >= classes.count {
            for characterClass in classes {
                let index = try uniformRandomIndices(count: 1, upperBound: characterClass.count)[0]
                characters.append(characterClass[index])
            }
        }

        // Fill the remaining slots uniformly from the full pool.
        let fillIndices = try uniformRandomIndices(count: length - characters.count, upperBound: pool.count)
        characters.append(contentsOf: fillIndices.map { pool[$0] })

        // Fisher–Yates shuffle so the guaranteed characters are not positionally predictable.
        if characters.count > 1 {
            for upper in stride(from: characters.count - 1, to: 0, by: -1) {
                let swapIndex = try uniformRandomIndices(count: 1, upperBound: upper + 1)[0]
                characters.swapAt(upper, swapIndex)
            }
        }

        let entropyBits = Double(length) * log2(Double(pool.count))
        return GeneratedSecretResult(
            value: String(characters),
            entropyBits: entropyBits,
            strength: Self.strength(forEntropyBits: entropyBits)
        )
    }

    /// Generates `prefix` + `byteCount` CSPRNG bytes (Base64URL without padding, or lowercase hex).
    nonisolated func generateAPIKey(
        prefix: String = "pk_live_",
        byteCount: Int = 32,
        base64URL: Bool = true
    ) throws -> GeneratedSecretResult {
        guard (1...1_024).contains(byteCount) else {
            throw DevIdentifierError.invalidConfiguration("API key byte count must be between 1 and 1024.")
        }
        let bytes = try randomBytes(count: byteCount)
        let body: String
        if base64URL {
            body = Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        } else {
            body = Self.hexEncoded(bytes, uppercase: false)
        }

        let entropyBits = Double(byteCount * 8)
        return GeneratedSecretResult(
            value: prefix + body,
            entropyBits: entropyBits,
            strength: Self.strength(forEntropyBits: entropyBits)
        )
    }

    // MARK: - Private Helpers

    /// Produces `count` indices uniformly distributed in `0..<upperBound` (`upperBound` in `1...256`)
    /// using bitmask rejection sampling over CSPRNG bytes, as in the reference NanoID algorithm.
    nonisolated private func uniformRandomIndices(count: Int, upperBound: Int) throws -> [Int] {
        guard count > 0 else { return [] }
        guard (1...256).contains(upperBound) else {
            throw DevIdentifierError.invalidConfiguration("Random range must contain between 1 and 256 values.")
        }
        guard upperBound > 1 else { return [Int](repeating: 0, count: count) }

        // Smallest all-ones mask covering `upperBound - 1`, e.g. 64 → 0b111111.
        let maxValue = upperBound - 1
        let bitWidth = maxValue.bitWidth - maxValue.leadingZeroBitCount
        let mask = UInt8(truncatingIfNeeded: (1 << bitWidth) - 1)
        // Over-provision bytes per batch so most requests finish in a single CSPRNG call.
        let batchSize = max(1, Int((1.6 * Double(Int(mask) + 1) * Double(count) / Double(upperBound)).rounded(.up)))

        var indices = [Int]()
        indices.reserveCapacity(count)
        while indices.count < count {
            for byte in try randomBytes(count: batchSize) {
                let candidate = Int(byte & mask)
                guard candidate < upperBound else { continue } // reject to avoid modulo bias
                indices.append(candidate)
                if indices.count == count { break }
            }
        }
        return indices
    }

    nonisolated private static func strength(forEntropyBits bits: Double) -> PasswordStrength {
        switch bits {
        case ..<45: return .weak
        case ..<65: return .fair
        case ..<90: return .strong
        default: return .veryStrong
        }
    }

    nonisolated private static func unixMilliseconds(from date: Date) throws -> UInt64 {
        let milliseconds = (date.timeIntervalSince1970 * 1000).rounded(.down)
        guard milliseconds.isFinite, milliseconds >= 0, milliseconds <= Double(maxTimestampMilliseconds) else {
            throw DevIdentifierError.invalidConfiguration(
                "Date must fall between 1970-01-01 and the 48-bit millisecond limit (year 10889)."
            )
        }
        return UInt64(milliseconds)
    }

    /// Encodes 48-bit milliseconds (10 chars) + 80-bit randomness (16 chars) as Crockford Base32.
    nonisolated private static func encodeULID(milliseconds: UInt64, randomness: [UInt8]) -> String {
        var output = [UInt8]()
        output.reserveCapacity(26)

        for index in 0..<10 {
            let shift = UInt64((9 - index) * 5)
            output.append(crockfordAlphabet[Int((milliseconds >> shift) & 0x1F)])
        }

        var buffer: UInt32 = 0
        var bitCount = 0
        for byte in randomness {
            buffer = (buffer << 8) | UInt32(byte)
            bitCount += 8
            while bitCount >= 5 {
                bitCount -= 5
                output.append(crockfordAlphabet[Int((buffer >> UInt32(bitCount)) & 0x1F)])
            }
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Adds 1 to a big-endian byte array. Returns `false` on overflow.
    nonisolated private static func incrementBigEndian(_ bytes: inout [UInt8]) -> Bool {
        for index in bytes.indices.reversed() {
            if bytes[index] == 0xFF {
                bytes[index] = 0
            } else {
                bytes[index] += 1
                return true
            }
        }
        return false
    }

    nonisolated private static func crockfordValue(_ byte: UInt8) -> UInt8? {
        guard let index = crockfordAlphabet.firstIndex(of: byte) else { return nil }
        return UInt8(index)
    }

    nonisolated private static func hexNibble(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return byte - UInt8(ascii: "A") + 10
        default: return nil
        }
    }

    nonisolated private static func hexEncoded(_ bytes: [UInt8], uppercase: Bool) -> String {
        let digits = Array((uppercase ? "0123456789ABCDEF" : "0123456789abcdef").utf8)
        var output = [UInt8]()
        output.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            output.append(digits[Int(byte >> 4)])
            output.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Formats 16 bytes as `8-4-4-4-12` hex.
    nonisolated private static func formatUUID(_ bytes: [UInt8], uppercase: Bool) -> String {
        let hex = Array(hexEncoded(bytes, uppercase: uppercase).utf8)
        var output = [UInt8]()
        output.reserveCapacity(36)
        for (index, character) in hex.enumerated() {
            if index == 8 || index == 12 || index == 16 || index == 20 {
                output.append(UInt8(ascii: "-"))
            }
            output.append(character)
        }
        return String(decoding: output, as: UTF8.self)
    }
}
