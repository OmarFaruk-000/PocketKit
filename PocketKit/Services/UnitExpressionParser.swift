//
//  UnitExpressionParser.swift
//  PocketKit
//

import Foundation

enum ExpressionParseError: Error, Equatable, Sendable {
    case emptyInput
    case invalidSyntax(String)
    case unmatchedParenthesis
    case divisionByZero
    case nonFiniteResult
    case nestingTooDeep
}

struct UnitExpressionParser: Sendable {
    static let shared = UnitExpressionParser()
    private static let maxParenthesisDepth = 32
    private static let maxPowerDepth = 64

    init() {}

    // MARK: - Static API

    static func evaluate(_ input: String) throws -> Double {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ExpressionParseError.emptyInput
        }

        let tokens = try tokenize(trimmed)
        var parser = RecursiveDescentParser(tokens: tokens)
        let result = try parser.parse()

        guard result.isFinite else {
            throw ExpressionParseError.nonFiniteResult
        }

        return result == 0.0 ? 0.0 : result
    }

    static func parseValue(_ input: String) -> Double? {
        try? evaluate(input)
    }

    static func isExpression(_ input: String) -> Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }

        if parseFeetAndInches(trimmed) != nil {
            return true
        }

        guard let tokens = try? tokenize(trimmed) else {
            return false
        }

        if isPlainNumber(tokens) {
            return false
        }

        return (try? evaluate(trimmed)) != nil
    }

    static func parseFeetAndInches(_ input: String) -> Double? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        var scanner = CompoundFeetInchesScanner(source: trimmed)
        return scanner.parse()
    }

    static func canonicalFeetAndInchesQuoteString(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        var scanner = CompoundFeetInchesScanner(source: trimmed)
        guard let components = scanner.parseComponents() else {
            return nil
        }

        let posixLocale = Locale(identifier: "en_US_POSIX")
        let normalizedFeet = components.feet == 0.0 ? 0.0 : components.feet
        let feetText: String
        if normalizedFeet.truncatingRemainder(dividingBy: 1.0) == 0.0,
           normalizedFeet <= 9_007_199_254_740_992.0 {
            feetText = String(Int64(normalizedFeet))
        } else {
            let feetFormatter = NumberFormatter()
            feetFormatter.locale = posixLocale
            feetFormatter.numberStyle = .decimal
            feetFormatter.usesGroupingSeparator = false
            feetFormatter.decimalSeparator = "."
            feetFormatter.minimumFractionDigits = 0
            feetFormatter.maximumFractionDigits = 0
            feetText = feetFormatter.string(from: NSNumber(value: normalizedFeet))
                ?? String(format: "%.0f", locale: posixLocale, normalizedFeet)
        }

        let normalizedInches = components.inches == 0.0 ? 0.0 : components.inches
        let inchesText: String
        if normalizedInches.truncatingRemainder(dividingBy: 1.0) == 0.0,
           normalizedInches <= 9_007_199_254_740_992.0 {
            inchesText = String(Int64(normalizedInches))
        } else {
            let inchesFormatter = NumberFormatter()
            inchesFormatter.locale = posixLocale
            inchesFormatter.numberStyle = .decimal
            inchesFormatter.usesGroupingSeparator = false
            inchesFormatter.decimalSeparator = "."
            inchesFormatter.minimumFractionDigits = 0
            inchesFormatter.maximumFractionDigits = 12
            let rawInches = inchesFormatter.string(from: NSNumber(value: normalizedInches))
                ?? String(normalizedInches)
            inchesText = rawInches.hasSuffix(".0") ? String(rawInches.dropLast(2)) : rawInches
        }

        return "\(feetText)' \(inchesText)\""
    }

    // MARK: - Instance Forwarding API

    func evaluate(_ input: String) throws -> Double {
        try Self.evaluate(input)
    }

    func parseValue(_ input: String) -> Double? {
        Self.parseValue(input)
    }

    func isExpression(_ input: String) -> Bool {
        Self.isExpression(input)
    }

    func parseFeetAndInches(_ input: String) -> Double? {
        Self.parseFeetAndInches(input)
    }

    func canonicalFeetAndInchesQuoteString(_ input: String) -> String? {
        Self.canonicalFeetAndInchesQuoteString(input)
    }

    // MARK: - Tokenization

    private enum Token: Equatable, Sendable {
        case number(Double)
        case plus
        case minus
        case multiply
        case divide
        case power
        case leftParen
        case rightParen
    }

    private static func isPlainNumber(_ tokens: [Token]) -> Bool {
        switch tokens.count {
        case 1:
            if case .number = tokens[0] {
                return true
            }
            return false
        case 2:
            if (tokens[0] == .plus || tokens[0] == .minus), case .number = tokens[1] {
                return true
            }
            return false
        default:
            return false
        }
    }

    private static func tokenize(_ source: String) throws -> [Token] {
        var tokens: [Token] = []
        var index = source.startIndex
        let end = source.endIndex

        while index < end {
            let char = source[index]

            if char.isWhitespace {
                index = source.index(after: index)
                continue
            }

            switch char {
            case "+":
                tokens.append(.plus)
                index = source.index(after: index)
            case "-", "−":
                tokens.append(.minus)
                index = source.index(after: index)
            case "*", "×":
                tokens.append(.multiply)
                index = source.index(after: index)
            case "/", "÷":
                tokens.append(.divide)
                index = source.index(after: index)
            case "^":
                tokens.append(.power)
                index = source.index(after: index)
            case "(":
                tokens.append(.leftParen)
                index = source.index(after: index)
            case ")":
                tokens.append(.rightParen)
                index = source.index(after: index)
            default:
                if isASCIIDigit(char) || char == "." {
                    let value = try scanNumber(in: source, index: &index)
                    tokens.append(.number(value))
                } else {
                    throw ExpressionParseError.invalidSyntax("Unexpected character '\(char)'")
                }
            }
        }

        return tokens
    }

    private static func scanNumber(in source: String, index: inout String.Index) throws -> Double {
        let end = source.endIndex
        var cleaned = ""
        var hasDigits = false
        var hasDecimalPoint = false

        // Integer part (with optional internal grouping commas between digits)
        var lastWasComma = false
        var sawComma = false
        var currentGroupDigits = 0
        while index < end {
            let char = source[index]
            if isASCIIDigit(char) {
                cleaned.append(char)
                hasDigits = true
                lastWasComma = false
                currentGroupDigits += 1
                index = source.index(after: index)
            } else if char == "," {
                // Commas are only valid inside the integer part between digits.
                guard hasDigits, !lastWasComma else {
                    throw ExpressionParseError.invalidSyntax("Malformed comma in number")
                }
                if !sawComma {
                    guard currentGroupDigits >= 1 && currentGroupDigits <= 3 else {
                        throw ExpressionParseError.invalidSyntax("Malformed thousands grouping")
                    }
                    sawComma = true
                } else {
                    guard currentGroupDigits == 3 else {
                        throw ExpressionParseError.invalidSyntax("Malformed thousands grouping")
                    }
                }
                currentGroupDigits = 0
                lastWasComma = true
                index = source.index(after: index)
            } else {
                break
            }
        }

        if lastWasComma {
            throw ExpressionParseError.invalidSyntax("Trailing comma in number")
        }

        if sawComma && currentGroupDigits != 3 {
            throw ExpressionParseError.invalidSyntax("Malformed thousands grouping")
        }

        // Fractional part
        if index < end, source[index] == "." {
            hasDecimalPoint = true
            cleaned.append(".")
            index = source.index(after: index)

            while index < end, isASCIIDigit(source[index]) {
                cleaned.append(source[index])
                hasDigits = true
                index = source.index(after: index)
            }
        }

        guard hasDigits else {
            throw ExpressionParseError.invalidSyntax("Invalid decimal point")
        }

        // Reject a second decimal point immediately attached to the number (e.g. "1.2.3")
        if index < end, source[index] == "." {
            throw ExpressionParseError.invalidSyntax("Multiple decimal points in number")
        }

        // Reject a comma immediately attached to the fractional part (e.g. "1.2,3")
        if hasDecimalPoint, index < end, source[index] == "," {
            throw ExpressionParseError.invalidSyntax("Unexpected comma in fractional number")
        }

        // Optional scientific notation exponent (e.g. e3, E-2, e+5)
        if index < end, source[index] == "e" || source[index] == "E" {
            cleaned.append("e")
            index = source.index(after: index)

            if index < end, source[index] == "+" || source[index] == "-" || source[index] == "−" {
                let signChar: Character = (source[index] == "+") ? "+" : "-"
                cleaned.append(signChar)
                index = source.index(after: index)
            }

            var hasExponentDigits = false
            while index < end, isASCIIDigit(source[index]) {
                cleaned.append(source[index])
                hasExponentDigits = true
                index = source.index(after: index)
            }

            guard hasExponentDigits else {
                throw ExpressionParseError.invalidSyntax("Incomplete scientific notation exponent")
            }

            if index < end, source[index] == "." || source[index] == "," {
                throw ExpressionParseError.invalidSyntax("Invalid character in exponent")
            }
        }

        guard let value = Double(cleaned) else {
            throw ExpressionParseError.invalidSyntax("Invalid number '\(cleaned)'")
        }

        guard value.isFinite else {
            throw ExpressionParseError.nonFiniteResult
        }

        return value
    }

    private static func isASCIIDigit(_ char: Character) -> Bool {
        guard let scalar = char.unicodeScalars.first, char.unicodeScalars.count == 1 else {
            return false
        }
        return scalar.value >= 48 && scalar.value <= 57
    }

    // MARK: - Recursive-Descent Parser

    private struct RecursiveDescentParser {
        let tokens: [Token]
        var position: Int = 0
        var parenthesisDepth: Int = 0
        var powerDepth: Int = 0

        private var currentToken: Token? {
            position < tokens.count ? tokens[position] : nil
        }

        private mutating func advance() {
            position += 1
        }

        mutating func parse() throws -> Double {
            let value = try parseExpression()

            if let leftover = currentToken {
                if leftover == .rightParen {
                    throw ExpressionParseError.unmatchedParenthesis
                }
                throw ExpressionParseError.invalidSyntax("Unexpected trailing token")
            }

            return value
        }

        // expression := term ( ('+' | '-') term )*
        private mutating func parseExpression() throws -> Double {
            var value = try parseTerm()

            while let token = currentToken, token == .plus || token == .minus {
                advance()
                let rhs = try parseTerm()
                value = (token == .plus) ? (value + rhs) : (value - rhs)
                guard value.isFinite else {
                    throw ExpressionParseError.nonFiniteResult
                }
            }

            return value
        }

        // term := unary ( ('*' | '/') unary )*
        private mutating func parseTerm() throws -> Double {
            var value = try parseUnary()

            while let token = currentToken, token == .multiply || token == .divide {
                advance()
                let rhs = try parseUnary()

                if token == .divide {
                    guard rhs != 0.0 else {
                        throw ExpressionParseError.divisionByZero
                    }
                    value /= rhs
                } else {
                    value *= rhs
                }

                guard value.isFinite else {
                    throw ExpressionParseError.nonFiniteResult
                }
            }

            return value
        }

        // unary := ('+' | '-')* power
        private mutating func parseUnary() throws -> Double {
            var sign = 1.0
            var sawUnary = false

            while let token = currentToken, token == .plus || token == .minus {
                advance()
                sawUnary = true
                if token == .minus {
                    sign = -sign
                }
            }

            let value = try parsePower()
            let result = sawUnary ? (sign * value) : value
            guard result.isFinite else {
                throw ExpressionParseError.nonFiniteResult
            }
            return result
        }

        // power := primary ( '^' unary )?  (right-associative: 2^3^2 == 512)
        private mutating func parsePower() throws -> Double {
            let base = try parsePrimary()

            guard currentToken == .power else {
                return base
            }

            advance()
            powerDepth += 1
            defer { powerDepth -= 1 }

            guard powerDepth <= UnitExpressionParser.maxPowerDepth else {
                throw ExpressionParseError.nestingTooDeep
            }

            let exponent = try parseUnary()
            let result = pow(base, exponent)
            guard result.isFinite else {
                throw ExpressionParseError.nonFiniteResult
            }
            return result
        }

        // primary := NUMBER | '(' expression ')'
        private mutating func parsePrimary() throws -> Double {
            guard let token = currentToken else {
                throw ExpressionParseError.invalidSyntax("Unexpected end of expression")
            }

            switch token {
            case .number(let value):
                advance()
                return value

            case .leftParen:
                advance()
                parenthesisDepth += 1
                defer { parenthesisDepth -= 1 }

                guard parenthesisDepth <= UnitExpressionParser.maxParenthesisDepth else {
                    throw ExpressionParseError.nestingTooDeep
                }

                if currentToken == .rightParen {
                    throw ExpressionParseError.invalidSyntax("Empty parentheses")
                }

                let innerValue = try parseExpression()

                guard currentToken == .rightParen else {
                    throw ExpressionParseError.unmatchedParenthesis
                }
                advance()
                return innerValue

            case .rightParen:
                throw ExpressionParseError.unmatchedParenthesis

            case .plus, .minus, .multiply, .divide, .power:
                throw ExpressionParseError.invalidSyntax("Unexpected operator")
            }
        }
    }

    // MARK: - Feet & Inches Scanner

    private struct CompoundFeetInchesScanner {
        let source: String
        var index: String.Index

        init(source: String) {
            self.source = source
            self.index = source.startIndex
        }

        mutating func parse() -> Double? {
            guard let components = parseComponents() else {
                return nil
            }
            let totalFeet = components.feet + (components.inches / 12.0)
            return totalFeet.isFinite ? totalFeet : nil
        }

        mutating func parseComponents() -> (feet: Double, inches: Double)? {
            // Feet component: non-negative integer (optional grouping commas)
            guard let feet = scanUnsignedIntegerWithOptionalCommas() else {
                return nil
            }

            skipSpaces()

            // Feet unit marker: prime symbol (', ′, ’, ‘) or word (ft, foot, feet)
            guard consumeFeetMarker() else {
                return nil
            }

            skipSpaces()

            // Must have an inches component after the feet marker
            guard index < source.endIndex else {
                return nil
            }

            // Reject explicit signs (including negative inch components like "5' -2\"")
            if source[index] == "-" || source[index] == "−" || source[index] == "+" {
                return nil
            }

            guard let inches = scanUnsignedDecimal(), inches >= 0.0 else {
                return nil
            }

            skipSpaces()

            // Optional inches marker (", ″, ”, “, '', in, inch, inches)
            if index < source.endIndex {
                guard consumeInchesMarker() else {
                    return nil
                }
                skipSpaces()
            }

            // Must consume the entire trimmed input with no trailing characters
            guard index == source.endIndex else {
                return nil
            }

            let totalFeet = feet + (inches / 12.0)
            guard totalFeet.isFinite else {
                return nil
            }

            return (feet: feet, inches: inches)
        }

        private mutating func skipSpaces() {
            while index < source.endIndex, source[index] == " " || source[index] == "\t" {
                index = source.index(after: index)
            }
        }

        private mutating func scanUnsignedIntegerWithOptionalCommas() -> Double? {
            var digits = ""
            var hasDigits = false
            var lastWasComma = false
            var sawComma = false
            var currentGroupDigits = 0

            while index < source.endIndex {
                let char = source[index]
                if UnitExpressionParser.isASCIIDigit(char) {
                    digits.append(char)
                    hasDigits = true
                    lastWasComma = false
                    currentGroupDigits += 1
                    index = source.index(after: index)
                } else if char == "," {
                    guard hasDigits, !lastWasComma else {
                        return nil
                    }
                    if !sawComma {
                        guard currentGroupDigits >= 1 && currentGroupDigits <= 3 else {
                            return nil
                        }
                        sawComma = true
                    } else {
                        guard currentGroupDigits == 3 else {
                            return nil
                        }
                    }
                    currentGroupDigits = 0
                    lastWasComma = true
                    index = source.index(after: index)
                } else {
                    break
                }
            }

            guard hasDigits, !lastWasComma, (!sawComma || currentGroupDigits == 3),
                  let value = Double(digits), value.isFinite else {
                return nil
            }
            return value
        }

        private mutating func scanUnsignedDecimal() -> Double? {
            var raw = ""
            var hasDigits = false
            var hasDot = false

            while index < source.endIndex {
                let char = source[index]
                if UnitExpressionParser.isASCIIDigit(char) {
                    raw.append(char)
                    hasDigits = true
                    index = source.index(after: index)
                } else if char == "." {
                    guard !hasDot else {
                        return nil
                    }
                    hasDot = true
                    raw.append(char)
                    index = source.index(after: index)
                } else {
                    break
                }
            }

            guard hasDigits, let value = Double(raw), value.isFinite else {
                return nil
            }
            return value
        }

        private mutating func consumeFeetMarker() -> Bool {
            guard index < source.endIndex else {
                return false
            }

            let char = source[index]
            if char == "'" {
                let nextIndex = source.index(after: index)
                // Reject double single-quote ('') which denotes inches, not feet.
                if nextIndex < source.endIndex, source[nextIndex] == "'" {
                    return false
                }
                index = nextIndex
                return true
            }

            if char == "′" || char == "’" || char == "\u{2018}" {
                index = source.index(after: index)
                return true
            }

            return consumeCaseInsensitiveWord(from: ["feet", "foot", "ft"])
        }

        private mutating func consumeInchesMarker() -> Bool {
            guard index < source.endIndex else {
                return false
            }

            let char = source[index]
            if char == "\"" || char == "″" || char == "”" || char == "\u{201C}" {
                index = source.index(after: index)
                return true
            }

            if char == "'" {
                let nextIndex = source.index(after: index)
                if nextIndex < source.endIndex, source[nextIndex] == "'" {
                    index = source.index(after: nextIndex)
                    return true
                }
                return false
            }

            return consumeCaseInsensitiveWord(from: ["inches", "inch", "in"])
        }

        private mutating func consumeCaseInsensitiveWord(from candidates: [String]) -> Bool {
            let remaining = source[index...]
            for word in candidates {
                guard remaining.count >= word.count else { continue }
                let endIndex = source.index(index, offsetBy: word.count)
                if source[index..<endIndex].lowercased() == word {
                    // Ensure the unit keyword is not part of a longer alphabetic identifier.
                    if endIndex < source.endIndex, source[endIndex].isLetter {
                        continue
                    }
                    index = endIndex
                    return true
                }
            }
            return false
        }
    }
}
