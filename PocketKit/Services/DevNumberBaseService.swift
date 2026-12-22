import Foundation

// MARK: - Models

enum NumberBase: Int, CaseIterable, Identifiable, Codable, Sendable {
    case binary = 2
    case octal = 8
    case decimal = 10
    case hexadecimal = 16

    nonisolated var id: Int { rawValue }

    nonisolated var label: String {
        switch self {
        case .binary:
            return "Binary (Base 2)"
        case .octal:
            return "Octal (Base 8)"
        case .decimal:
            return "Decimal (Base 10)"
        case .hexadecimal:
            return "Hexadecimal (Base 16)"
        }
    }

    nonisolated var shortLabel: String {
        switch self {
        case .binary:
            return "BIN"
        case .octal:
            return "OCT"
        case .decimal:
            return "DEC"
        case .hexadecimal:
            return "HEX"
        }
    }

    nonisolated var prefix: String {
        switch self {
        case .binary:
            return "0b"
        case .octal:
            return "0o"
        case .decimal:
            return ""
        case .hexadecimal:
            return "0x"
        }
    }
}

enum BitWidthMode: Int, CaseIterable, Identifiable, Codable, Sendable {
    case bits8 = 8
    case bits16 = 16
    case bits32 = 32
    case bits64 = 64

    nonisolated var id: Int { rawValue }

    nonisolated var label: String {
        switch self {
        case .bits8:
            return "8-bit"
        case .bits16:
            return "16-bit"
        case .bits32:
            return "32-bit"
        case .bits64:
            return "64-bit"
        }
    }

    nonisolated var mask: UInt64 {
        switch self {
        case .bits8:
            return 0xFF
        case .bits16:
            return 0xFFFF
        case .bits32:
            return 0xFFFF_FFFF
        case .bits64:
            return UInt64.max
        }
    }

    nonisolated var signBitMask: UInt64 {
        UInt64(1) << (rawValue - 1)
    }

    nonisolated var byteCount: Int {
        rawValue / 8
    }
}

enum BitwiseOperator: String, CaseIterable, Identifiable, Codable, Sendable {
    case and = "AND (&)"
    case or = "OR (|)"
    case xor = "XOR (^)"
    case not = "NOT (~)"
    case shiftLeft = "Shift Left (<<)"
    case logicalShiftRight = "Logical Right (>>>)"
    case arithmeticShiftRight = "Arithmetic Right (>>)"
    case rotateLeft = "Rotate Left (ROL)"
    case rotateRight = "Rotate Right (ROR)"

    nonisolated var id: String { rawValue }

    nonisolated var isUnary: Bool {
        self == .not
    }
}

struct NumberBaseConversionResult: Equatable, Sendable {
    let bitWidth: BitWidthMode
    let unsignedValue: UInt64
    let signedValue: Int64
    let binary: String
    let binaryPadded: String
    let binaryGrouped: String
    let octal: String
    let decimalUnsigned: String
    let decimalSigned: String
    let hexLower: String
    let hexUpper: String
    let hexPaddedUpper: String
    let bytesBigEndian: [UInt8]
    let asciiPreview: String
    let setBitCount: Int
    let bitsLSBFirst: [Bool]

    nonisolated init(
        bitWidth: BitWidthMode,
        unsignedValue: UInt64,
        signedValue: Int64,
        binary: String,
        binaryPadded: String,
        binaryGrouped: String,
        octal: String,
        decimalUnsigned: String,
        decimalSigned: String,
        hexLower: String,
        hexUpper: String,
        hexPaddedUpper: String,
        bytesBigEndian: [UInt8],
        asciiPreview: String,
        setBitCount: Int,
        bitsLSBFirst: [Bool]
    ) {
        self.bitWidth = bitWidth
        self.unsignedValue = unsignedValue
        self.signedValue = signedValue
        self.binary = binary
        self.binaryPadded = binaryPadded
        self.binaryGrouped = binaryGrouped
        self.octal = octal
        self.decimalUnsigned = decimalUnsigned
        self.decimalSigned = decimalSigned
        self.hexLower = hexLower
        self.hexUpper = hexUpper
        self.hexPaddedUpper = hexPaddedUpper
        self.bytesBigEndian = bytesBigEndian
        self.asciiPreview = asciiPreview
        self.setBitCount = setBitCount
        self.bitsLSBFirst = bitsLSBFirst
    }
}

enum DevNumberBaseError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case invalidFormat(String)
    case overflow(String)
    case invalidBitIndex(index: Int, bitWidth: Int)

    nonisolated var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Input is empty."
        case .invalidFormat(let message):
            return message
        case .overflow(let message):
            return message
        case .invalidBitIndex(let index, let bitWidth):
            return "Bit index \(index) is out of range for \(bitWidth)-bit width (0...\(bitWidth - 1))."
        }
    }
}

// MARK: - Service

final class DevNumberBaseService: Sendable {
    nonisolated static let shared = DevNumberBaseService()

    nonisolated init() {}

    nonisolated func format(_ rawValue: UInt64, bitWidth: BitWidthMode = .bits64) -> NumberBaseConversionResult {
        let unsignedValue = rawValue & bitWidth.mask
        let signedValue = Self.signedInterpretation(of: unsignedValue, bitWidth: bitWidth)

        let binary = String(unsignedValue, radix: 2)
        let binaryPadCount = max(0, bitWidth.rawValue - binary.count)
        let binaryPadded = String(repeating: "0", count: binaryPadCount) + binary

        var binaryGrouped = ""
        binaryGrouped.reserveCapacity(binaryPadded.count + max(0, (binaryPadded.count / 4) - 1))
        for (index, character) in binaryPadded.enumerated() {
            if index > 0 && index % 4 == 0 {
                binaryGrouped.append(" ")
            }
            binaryGrouped.append(character)
        }

        let octal = String(unsignedValue, radix: 8)
        let decimalUnsigned = String(unsignedValue)
        let decimalSigned = String(signedValue)
        let hexLower = String(unsignedValue, radix: 16, uppercase: false)
        let hexUpper = String(unsignedValue, radix: 16, uppercase: true)

        let targetHexDigits = bitWidth.byteCount * 2
        let hexPadCount = max(0, targetHexDigits - hexUpper.count)
        let hexPaddedUpper = String(repeating: "0", count: hexPadCount) + hexUpper

        let byteCount = bitWidth.byteCount
        var bytesBigEndian: [UInt8] = []
        bytesBigEndian.reserveCapacity(byteCount)
        for byteShift in stride(from: byteCount - 1, through: 0, by: -1) {
            bytesBigEndian.append(UInt8(truncatingIfNeeded: unsignedValue >> (byteShift * 8)))
        }

        let asciiPreview = String(bytesBigEndian.map { byte in
            (0x20...0x7E).contains(byte) ? Character(UnicodeScalar(byte)) : "."
        })

        var bitsLSBFirst: [Bool] = []
        bitsLSBFirst.reserveCapacity(bitWidth.rawValue)
        for bitIndex in 0..<bitWidth.rawValue {
            bitsLSBFirst.append(((unsignedValue >> bitIndex) & 1) == 1)
        }

        return NumberBaseConversionResult(
            bitWidth: bitWidth,
            unsignedValue: unsignedValue,
            signedValue: signedValue,
            binary: binary,
            binaryPadded: binaryPadded,
            binaryGrouped: binaryGrouped,
            octal: octal,
            decimalUnsigned: decimalUnsigned,
            decimalSigned: decimalSigned,
            hexLower: hexLower,
            hexUpper: hexUpper,
            hexPaddedUpper: hexPaddedUpper,
            bytesBigEndian: bytesBigEndian,
            asciiPreview: asciiPreview,
            setBitCount: unsignedValue.nonzeroBitCount,
            bitsLSBFirst: bitsLSBFirst
        )
    }

    nonisolated func parse(
        _ input: String,
        base: NumberBase? = nil,
        bitWidth: BitWidthMode = .bits64
    ) throws -> NumberBaseConversionResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DevNumberBaseError.emptyInput
        }

        var working = trimmed
        var isNegative = false
        if let first = working.first {
            if first == "-" {
                isNegative = true
                working.removeFirst()
            } else if first == "+" {
                working.removeFirst()
            }
        }

        // Strip visual separators (underscores and spaces)
        let compact = String(working.filter { $0 != "_" && $0 != " " && $0 != "\t" })
        guard !compact.isEmpty else {
            throw DevNumberBaseError.invalidFormat("Invalid number format: '\(input)'.")
        }

        let resolvedBase: NumberBase
        let digits: String

        if let explicitBase = base {
            resolvedBase = explicitBase
            digits = Self.stripMatchingPrefix(from: compact, for: explicitBase)
        } else {
            let detected = Self.detectPrefix(in: compact)
            resolvedBase = detected.base
            digits = detected.digits
        }

        guard !digits.isEmpty else {
            throw DevNumberBaseError.invalidFormat("Missing digits in '\(input)'.")
        }

        try Self.validateDigits(digits, for: resolvedBase, originalInput: input)

        guard let magnitude = UInt64(digits, radix: resolvedBase.rawValue) else {
            throw DevNumberBaseError.overflow("Value '\(input)' exceeds \(bitWidth.label) range.")
        }

        let unsignedValue: UInt64
        if isNegative {
            guard magnitude <= bitWidth.signBitMask else {
                throw DevNumberBaseError.overflow(
                    "Signed value '\(input)' is outside \(bitWidth.label) signed range."
                )
            }
            // Two's complement within active bit width (handles -0 and Int64.min safely)
            unsignedValue = (0 &- magnitude) & bitWidth.mask
        } else {
            guard magnitude <= bitWidth.mask else {
                throw DevNumberBaseError.overflow(
                    "Value '\(input)' exceeds \(bitWidth.label) unsigned maximum."
                )
            }
            unsignedValue = magnitude
        }

        return format(unsignedValue, bitWidth: bitWidth)
    }

    nonisolated func toggleBit(
        at bitIndex: Int,
        in value: UInt64,
        bitWidth: BitWidthMode = .bits64
    ) throws -> NumberBaseConversionResult {
        guard bitIndex >= 0 && bitIndex < bitWidth.rawValue else {
            throw DevNumberBaseError.invalidBitIndex(index: bitIndex, bitWidth: bitWidth.rawValue)
        }
        let updated = (value & bitWidth.mask) ^ (UInt64(1) << bitIndex)
        return format(updated, bitWidth: bitWidth)
    }

    nonisolated func setBit(
        at bitIndex: Int,
        to isOn: Bool,
        in value: UInt64,
        bitWidth: BitWidthMode = .bits64
    ) throws -> NumberBaseConversionResult {
        guard bitIndex >= 0 && bitIndex < bitWidth.rawValue else {
            throw DevNumberBaseError.invalidBitIndex(index: bitIndex, bitWidth: bitWidth.rawValue)
        }
        let masked = value & bitWidth.mask
        let bitMask = UInt64(1) << bitIndex
        let updated = isOn ? (masked | bitMask) : (masked & ~bitMask)
        return format(updated, bitWidth: bitWidth)
    }

    nonisolated func applyBitwise(
        _ op: BitwiseOperator,
        lhs: UInt64,
        rhs: UInt64 = 0,
        bitWidth: BitWidthMode = .bits64
    ) -> NumberBaseConversionResult {
        let mask = bitWidth.mask
        let width = UInt64(bitWidth.rawValue)
        let a = lhs & mask
        let b = rhs & mask
        let result: UInt64

        switch op {
        case .and:
            result = (a & b) & mask

        case .or:
            result = (a | b) & mask

        case .xor:
            result = (a ^ b) & mask

        case .not:
            result = (~a) & mask

        case .shiftLeft:
            if rhs >= width {
                result = 0
            } else {
                result = (a << rhs) & mask
            }

        case .logicalShiftRight:
            if rhs >= width {
                result = 0
            } else {
                result = (a >> rhs) & mask
            }

        case .arithmeticShiftRight:
            let isNegative = (a & bitWidth.signBitMask) != 0
            if rhs == 0 {
                result = a
            } else if rhs >= width {
                result = isNegative ? mask : 0
            } else {
                let shifted = a >> rhs
                if isNegative {
                    let signFillMask = mask & ~(mask >> rhs)
                    result = (shifted | signFillMask) & mask
                } else {
                    result = shifted
                }
            }

        case .rotateLeft:
            let shift = rhs % width
            if shift == 0 {
                result = a
            } else {
                result = ((a << shift) | (a >> (width - shift))) & mask
            }

        case .rotateRight:
            let shift = rhs % width
            if shift == 0 {
                result = a
            } else {
                result = ((a >> shift) | (a << (width - shift))) & mask
            }
        }

        return format(result, bitWidth: bitWidth)
    }

    nonisolated func textToASCIIBytes(
        _ text: String
    ) -> [(character: String, decimal: UInt8, hex: String, binary: String)] {
        text.utf8.map { byte in
            let charString = (0x20...0x7E).contains(byte) ? String(UnicodeScalar(byte)) : "."
            let rawHex = String(byte, radix: 16, uppercase: true)
            let hex = rawHex.count == 1 ? "0" + rawHex : rawHex
            let rawBin = String(byte, radix: 2)
            let binary = String(repeating: "0", count: max(0, 8 - rawBin.count)) + rawBin
            return (character: charString, decimal: byte, hex: hex, binary: binary)
        }
    }

    nonisolated func asciiBytesToText(_ input: String, base: NumberBase = .hexadecimal) throws -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DevNumberBaseError.emptyInput
        }

        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;"))
        let tokens = trimmed
            .components(separatedBy: separators)
            .filter { !$0.isEmpty }

        guard !tokens.isEmpty else {
            throw DevNumberBaseError.invalidFormat("No byte values found in input.")
        }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(tokens.count)

        for token in tokens {
            let compact = String(token.filter { $0 != "_" })
            let digits = Self.stripMatchingPrefix(from: compact, for: base)
            guard !digits.isEmpty else {
                throw DevNumberBaseError.invalidFormat("Invalid byte token '\(token)'.")
            }

            try Self.validateDigits(digits, for: base, originalInput: token)

            guard let value = UInt64(digits, radix: base.rawValue), value <= 255 else {
                throw DevNumberBaseError.overflow(
                    "Byte token '\(token)' exceeds valid byte range (0...255)."
                )
            }
            bytes.append(UInt8(value))
        }

        guard let decoded = String(bytes: bytes, encoding: .utf8) else {
            throw DevNumberBaseError.invalidFormat("Decoded bytes do not form valid UTF-8 text.")
        }

        return decoded
    }

    // MARK: - Private Helpers

    private nonisolated static func signedInterpretation(of value: UInt64, bitWidth: BitWidthMode) -> Int64 {
        switch bitWidth {
        case .bits8:
            return Int64(Int8(bitPattern: UInt8(truncatingIfNeeded: value)))
        case .bits16:
            return Int64(Int16(bitPattern: UInt16(truncatingIfNeeded: value)))
        case .bits32:
            return Int64(Int32(bitPattern: UInt32(truncatingIfNeeded: value)))
        case .bits64:
            return Int64(bitPattern: value)
        }
    }

    private nonisolated static func detectPrefix(in value: String) -> (base: NumberBase, digits: String) {
        let lower = value.lowercased()
        if lower.hasPrefix("0b") {
            return (.binary, String(value.dropFirst(2)))
        }
        if lower.hasPrefix("0o") {
            return (.octal, String(value.dropFirst(2)))
        }
        if lower.hasPrefix("0x") {
            return (.hexadecimal, String(value.dropFirst(2)))
        }
        return (.decimal, value)
    }

    private nonisolated static func stripMatchingPrefix(from value: String, for base: NumberBase) -> String {
        let lower = value.lowercased()
        switch base {
        case .binary where lower.hasPrefix("0b"):
            return String(value.dropFirst(2))
        case .octal where lower.hasPrefix("0o"):
            return String(value.dropFirst(2))
        case .hexadecimal where lower.hasPrefix("0x"):
            return String(value.dropFirst(2))
        default:
            return value
        }
    }

    private nonisolated static func validateDigits(
        _ digits: String,
        for base: NumberBase,
        originalInput: String
    ) throws {
        for character in digits {
            let isValid: Bool
            switch base {
            case .binary:
                isValid = character == "0" || character == "1"
            case .octal:
                isValid = character >= "0" && character <= "7"
            case .decimal:
                isValid = character >= "0" && character <= "9"
            case .hexadecimal:
                isValid = (character >= "0" && character <= "9")
                    || (character >= "a" && character <= "f")
                    || (character >= "A" && character <= "F")
            }

            if !isValid {
                throw DevNumberBaseError.invalidFormat(
                    "Invalid \(base.shortLabel) character '\(character)' in '\(originalInput)'."
                )
            }
        }
    }
}
