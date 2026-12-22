//
//  DevSQLAndTextService.swift
//  PocketKit
//
//  Standalone, 100% offline, zero-dependency SQL & Text Studio engine:
//  - Literal- & comment-safe SQL tokenizer, multi-line formatter, and minifier
//  - 12-style Smart Case Converter with acronym-aware identifier word tokenizer
//  - Line transformer (sort, natural sort, deduplicate, line numbering) & rich text analytics
//

import Foundation

// MARK: - SQL Formatter Models

nonisolated enum SQLKeywordCase: String, CaseIterable, Identifiable, Sendable {
    case uppercase = "UPPERCASE"
    case lowercase = "lowercase"
    case preserve = "Preserve"

    var id: String { rawValue }
}

nonisolated struct SQLFormatOptions: Equatable, Sendable {
    var indentSpaces: Int
    var keywordCase: SQLKeywordCase
    var uppercaseFunctions: Bool

    init(
        indentSpaces: Int = 2,
        keywordCase: SQLKeywordCase = .uppercase,
        uppercaseFunctions: Bool = false
    ) {
        self.indentSpaces = indentSpaces
        self.keywordCase = keywordCase
        self.uppercaseFunctions = uppercaseFunctions
    }
}

// MARK: - Smart Case Converter Models

nonisolated enum TextCaseStyle: String, CaseIterable, Identifiable, Sendable {
    case camelCase = "camelCase"
    case pascalCase = "PascalCase"
    case snakeCase = "snake_case"
    case screamingSnakeCase = "SCREAMING_SNAKE_CASE"
    case kebabCase = "kebab-case"
    case trainCase = "Train-Case"
    case dotCase = "dot.case"
    case pathCase = "path/case"
    case titleCase = "Title Case"
    case sentenceCase = "Sentence case"
    case uppercase = "UPPERCASE"
    case lowercase = "lowercase"

    var id: String { rawValue }
}

// MARK: - Line Transformer & Analytics Models

nonisolated enum TextLineTransform: String, CaseIterable, Identifiable, Sendable {
    case sortAscending = "Sort A → Z"
    case sortDescending = "Sort Z → A"
    case sortCaseInsensitive = "Sort A → Z (Ignore Case)"
    case sortNatural = "Sort Naturally (1, 2, 10)"
    case sortByLength = "Sort by Length"
    case deduplicate = "Remove Duplicate Lines"
    case removeEmptyLines = "Remove Empty Lines"
    case trimWhitespace = "Trim Line Whitespace"
    case reverseLines = "Reverse Line Order"
    case numberLines = "Add Line Numbers"
    case stripLineNumbers = "Strip Leading Line Numbers"

    var id: String { rawValue }
}

nonisolated struct DevTextAnalytics: Equatable, Sendable {
    let characters: Int
    let charactersWithoutSpaces: Int
    let words: Int
    let lines: Int
    let nonEmptyLines: Int
    let uniqueLines: Int
    let utf8Bytes: Int
    let utf16Units: Int
    let estimatedReadingSeconds: Int

    init(
        characters: Int,
        charactersWithoutSpaces: Int,
        words: Int,
        lines: Int,
        nonEmptyLines: Int,
        uniqueLines: Int,
        utf8Bytes: Int,
        utf16Units: Int,
        estimatedReadingSeconds: Int
    ) {
        self.characters = characters
        self.charactersWithoutSpaces = charactersWithoutSpaces
        self.words = words
        self.lines = lines
        self.nonEmptyLines = nonEmptyLines
        self.uniqueLines = uniqueLines
        self.utf8Bytes = utf8Bytes
        self.utf16Units = utf16Units
        self.estimatedReadingSeconds = estimatedReadingSeconds
    }
}

// MARK: - SQL & Text Studio Service

nonisolated final class DevSQLAndTextService: Sendable {
    nonisolated static let shared = DevSQLAndTextService()

    nonisolated init() {}

    // MARK: 1. SQL Formatter & Minifier

    nonisolated func formatSQL(
        _ input: String,
        options: SQLFormatOptions = SQLFormatOptions()
    ) -> String {
        let tokens = tokenizeSQL(input)
        guard !tokens.isEmpty else { return "" }

        let indentUnit = String(repeating: " ", count: max(1, options.indentSpaces))
        var out = ""
        out.reserveCapacity(input.count + 64)

        struct ParenFrame {
            var baseIndent: Int
            var clause: ClauseContext
            var isBlock: Bool
            var pendingBetweenAnd: Bool
        }

        enum ClauseContext {
            case none
            case select
            case set
            case values
            case insertInto
            case createTable
            case withClause
            case other
        }

        var frames: [ParenFrame] = [
            ParenFrame(baseIndent: 0, clause: .none, isBlock: false, pendingBetweenAnd: false)
        ]
        var caseIndentStack: [Int] = []

        func currentFrame() -> ParenFrame {
            frames[frames.count - 1]
        }

        func setClause(_ clause: ClauseContext) {
            frames[frames.count - 1].clause = clause
        }

        func setPendingBetweenAnd(_ flag: Bool) {
            frames[frames.count - 1].pendingBetweenAnd = flag
        }

        func indentString(_ level: Int) -> String {
            level > 0 ? String(repeating: indentUnit, count: level) : ""
        }

        func trimTrailingHorizontalSpaces() {
            while out.last == " " || out.last == "\t" {
                out.removeLast()
            }
        }

        func appendNewline(indent level: Int) {
            trimTrailingHorizontalSpaces()
            if !out.isEmpty && out.last != "\n" {
                out.append("\n")
            }
            out.append(indentString(level))
        }

        func ensureSpaceBeforeToken() {
            guard let last = out.last else { return }
            if last == "\n" {
                let frame = currentFrame()
                let level = (frame.clause == .select || frame.clause == .set) ? frame.baseIndent + 1 : frame.baseIndent
                out.append(indentString(level))
                return
            }
            if last != " " && last != "\t" && last != "(" && last != "." {
                out.append(" ")
            }
        }

        func nextSignificantToken(from startIndex: Int) -> SQLToken? {
            var k = startIndex
            while k < tokens.count {
                switch tokens[k] {
                case .lineComment, .blockComment:
                    k += 1
                default:
                    return tokens[k]
                }
            }
            return nil
        }

        var prevSignificant: SQLToken? = nil
        var i = 0

        while i < tokens.count {
            let token = tokens[i]

            switch token {
            case .lineComment(let text):
                if !out.isEmpty && out.last != "\n" {
                    out.append(" ")
                } else if out.last == "\n" {
                    let frame = currentFrame()
                    let level = (frame.clause == .select || frame.clause == .set) ? frame.baseIndent + 1 : frame.baseIndent
                    out.append(indentString(level))
                }
                out.append(text)
                out.append("\n")
                i += 1
                continue

            case .blockComment(let text):
                ensureSpaceBeforeToken()
                out.append(text)
                i += 1
                continue

            case .semicolon:
                trimTrailingHorizontalSpaces()
                out.append(";")
                // Reset statement-level state while keeping root frame.
                frames = [
                    ParenFrame(baseIndent: 0, clause: .none, isBlock: false, pendingBetweenAnd: false)
                ]
                caseIndentStack.removeAll()
                if i + 1 < tokens.count {
                    out.append("\n\n")
                }
                prevSignificant = token
                i += 1
                continue

            case .comma:
                trimTrailingHorizontalSpaces()
                out.append(",")
                let frame = currentFrame()
                switch frame.clause {
                case .select, .set, .values:
                    appendNewline(indent: frame.baseIndent + 1)
                case .createTable, .withClause:
                    appendNewline(indent: frame.baseIndent)
                case .none, .insertInto, .other:
                    out.append(" ")
                }
                prevSignificant = token
                i += 1
                continue

            case .dot:
                trimTrailingHorizontalSpaces()
                out.append(".")
                prevSignificant = token
                i += 1
                continue

            case .openParen:
                let frame = currentFrame()
                let nextSig = nextSignificantToken(from: i + 1)
                let startsSubquery: Bool
                if case .word(let w)? = nextSig {
                    let upper = w.uppercased()
                    startsSubquery = (upper == "SELECT" || upper == "WITH")
                } else {
                    startsSubquery = false
                }

                let isCreateTableBlock = (frame.clause == .createTable && !frame.isBlock)
                let isInsertColumnList = (frame.clause == .insertInto)

                // Function calls attach '(' directly with no preceding space.
                let isFunctionCall: Bool
                if startsSubquery || isCreateTableBlock || isInsertColumnList {
                    isFunctionCall = false
                } else if case .word(let prevWord)? = prevSignificant {
                    isFunctionCall = !Self.keywordsSpacedBeforeParen.contains(prevWord.uppercased())
                } else {
                    isFunctionCall = false
                }

                if isFunctionCall {
                    trimTrailingHorizontalSpaces()
                } else if let prev = prevSignificant, prev != .openParen {
                    ensureSpaceBeforeToken()
                }

                out.append("(")

                if startsSubquery {
                    let childIndent = frame.baseIndent + 1
                    frames.append(
                        ParenFrame(
                            baseIndent: childIndent,
                            clause: .none,
                            isBlock: true,
                            pendingBetweenAnd: false
                        )
                    )
                    appendNewline(indent: childIndent)
                } else if isCreateTableBlock {
                    let childIndent = frame.baseIndent + 1
                    frames.append(
                        ParenFrame(
                            baseIndent: childIndent,
                            clause: .createTable,
                            isBlock: true,
                            pendingBetweenAnd: false
                        )
                    )
                    appendNewline(indent: childIndent)
                } else {
                    frames.append(
                        ParenFrame(
                            baseIndent: frame.baseIndent,
                            clause: .other,
                            isBlock: false,
                            pendingBetweenAnd: false
                        )
                    )
                }

                prevSignificant = token
                i += 1
                continue

            case .closeParen:
                let closingFrame = frames.count > 1 ? frames.removeLast() : currentFrame()
                trimTrailingHorizontalSpaces()
                if closingFrame.isBlock {
                    appendNewline(indent: currentFrame().baseIndent)
                }
                out.append(")")
                prevSignificant = token
                i += 1
                continue

            case .singleQuoted(let literal),
                 .doubleQuoted(let literal),
                 .backtickQuoted(let literal),
                 .bracketQuoted(let literal),
                 .number(let literal):
                let attachTightlyToUnary = isPrecededByUnarySign(
                    out: out,
                    prevSignificant: prevSignificant
                )
                if !attachTightlyToUnary {
                    ensureSpaceBeforeToken()
                }
                out.append(literal)
                prevSignificant = token
                i += 1
                continue

            case .operatorToken(let op):
                if op == "::" {
                    trimTrailingHorizontalSpaces()
                    out.append(op)
                } else if (op == "-" || op == "+") && isUnaryOperatorContext(prevSignificant: prevSignificant) {
                    ensureSpaceBeforeToken()
                    out.append(op)
                } else if op == "*", let prev = prevSignificant, prev == .dot || prev == .openParen {
                    trimTrailingHorizontalSpaces()
                    out.append(op)
                } else {
                    ensureSpaceBeforeToken()
                    out.append(op)
                }
                prevSignificant = token
                i += 1
                continue

            case .word(let rawWord):
                // Column/member after '.' is always an identifier — never alter case or break line.
                if prevSignificant == .dot {
                    out.append(rawWord)
                    prevSignificant = token
                    i += 1
                    continue
                }

                let upper = rawWord.uppercased()

                // Check multi-word clauses first (3-word then 2-word).
                if let multi = matchMultiWordClause(tokens: tokens, startIndex: i) {
                    let formattedClause = multi.words
                        .map { applyKeywordCase($0, style: options.keywordCase) }
                        .joined(separator: " ")
                    let base = currentFrame().baseIndent

                    if !out.isEmpty && !isAtFreshBlockStart(out) {
                        appendNewline(indent: base)
                    } else if out.last == "\n" {
                        out.append(indentString(base))
                    }

                    out.append(formattedClause)

                    switch multi.canonical {
                    case "UNION ALL", "INTERSECT ALL", "EXCEPT ALL":
                        setClause(.other)
                        setPendingBetweenAnd(false)
                        appendNewline(indent: base)
                    case "CREATE TABLE":
                        setClause(.createTable)
                        setPendingBetweenAnd(false)
                    case "INSERT INTO":
                        setClause(.insertInto)
                        setPendingBetweenAnd(false)
                    default:
                        setClause(.other)
                        setPendingBetweenAnd(false)
                    }

                    prevSignificant = tokens[i + multi.count - 1]
                    i += multi.count
                    continue
                }

                // Function call: word immediately followed by '(' outside DDL/INSERT table name positions.
                let frame = currentFrame()
                let nextIsOpenParen = (i + 1 < tokens.count && tokens[i + 1] == .openParen)
                let isTableNameBeforeParen = (frame.clause == .createTable && !frame.isBlock) || frame.clause == .insertInto
                if nextIsOpenParen && !isTableNameBeforeParen && !Self.keywordsSpacedBeforeParen.contains(upper) {
                    let attachTightlyToUnary = isPrecededByUnarySign(
                        out: out,
                        prevSignificant: prevSignificant
                    )
                    if !attachTightlyToUnary {
                        ensureSpaceBeforeToken()
                    }
                    let formattedFn = options.uppercaseFunctions ? rawWord.uppercased() : rawWord
                    out.append(formattedFn)
                    prevSignificant = token
                    i += 1
                    continue
                }

                let base = frame.baseIndent

                // Handle CASE / WHEN / THEN / ELSE / END structured formatting.
                if upper == "CASE" {
                    ensureSpaceBeforeToken()
                    let caseIndent = currentLineIndentLevel(in: out, indentUnitCount: max(1, options.indentSpaces))
                    caseIndentStack.append(caseIndent)
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "WHEN" || upper == "ELSE" {
                    let caseBase = caseIndentStack.last ?? base
                    appendNewline(indent: caseBase + 1)
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "END" {
                    let caseBase = caseIndentStack.isEmpty ? base : caseIndentStack.removeLast()
                    appendNewline(indent: caseBase)
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "THEN" {
                    ensureSpaceBeforeToken()
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    prevSignificant = token
                    i += 1
                    continue
                }

                // Handle BETWEEN ... AND ... inline preservation.
                if upper == "BETWEEN" {
                    setPendingBetweenAnd(true)
                    ensureSpaceBeforeToken()
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    prevSignificant = token
                    i += 1
                    continue
                }

                // Indented condition continuations: ON, AND, OR.
                if upper == "ON" {
                    appendNewline(indent: base + 1)
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    setClause(.other)
                    setPendingBetweenAnd(false)
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "AND" || upper == "OR" {
                    if upper == "AND" && currentFrame().pendingBetweenAnd {
                        setPendingBetweenAnd(false)
                        ensureSpaceBeforeToken()
                        out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    } else if caseIndentStack.isEmpty {
                        appendNewline(indent: base + 1)
                        out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    } else {
                        // Inside CASE WHEN condition: keep AND/OR inline for compact expressions.
                        ensureSpaceBeforeToken()
                        out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    }
                    prevSignificant = token
                    i += 1
                    continue
                }

                // Single-word top-level clauses.
                if upper == "SELECT" {
                    if !out.isEmpty && !isAtFreshBlockStart(out) {
                        appendNewline(indent: base)
                    } else if out.last == "\n" {
                        out.append(indentString(base))
                    }
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    setClause(.select)
                    setPendingBetweenAnd(false)

                    // Keep SELECT DISTINCT / SELECT ALL on the SELECT header line.
                    if i + 1 < tokens.count, case .word(let mod) = tokens[i + 1] {
                        let modUpper = mod.uppercased()
                        if modUpper == "DISTINCT" || modUpper == "ALL" {
                            out.append(" ")
                            out.append(applyKeywordCase(mod, style: options.keywordCase))
                            prevSignificant = tokens[i + 1]
                            i += 2
                            appendNewline(indent: base + 1)
                            continue
                        }
                    }

                    appendNewline(indent: base + 1)
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "SET" {
                    if !out.isEmpty && !isAtFreshBlockStart(out) {
                        appendNewline(indent: base)
                    } else if out.last == "\n" {
                        out.append(indentString(base))
                    }
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    setClause(.set)
                    setPendingBetweenAnd(false)
                    appendNewline(indent: base + 1)
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "VALUES" {
                    if !out.isEmpty && !isAtFreshBlockStart(out) {
                        appendNewline(indent: base)
                    } else if out.last == "\n" {
                        out.append(indentString(base))
                    }
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    setClause(.values)
                    setPendingBetweenAnd(false)
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "WITH" {
                    if !out.isEmpty && !isAtFreshBlockStart(out) {
                        appendNewline(indent: base)
                    } else if out.last == "\n" {
                        out.append(indentString(base))
                    }
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    setClause(.withClause)
                    setPendingBetweenAnd(false)
                    prevSignificant = token
                    i += 1
                    continue
                }

                if upper == "UNION" || upper == "INTERSECT" || upper == "EXCEPT" {
                    if !out.isEmpty && !isAtFreshBlockStart(out) {
                        appendNewline(indent: base)
                    } else if out.last == "\n" {
                        out.append(indentString(base))
                    }
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    setClause(.other)
                    setPendingBetweenAnd(false)
                    appendNewline(indent: base)
                    prevSignificant = token
                    i += 1
                    continue
                }

                if Self.singleWordMajorClauses.contains(upper) {
                    if !out.isEmpty && !isAtFreshBlockStart(out) {
                        appendNewline(indent: base)
                    } else if out.last == "\n" {
                        out.append(indentString(base))
                    }
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                    setClause(.other)
                    setPendingBetweenAnd(false)
                    prevSignificant = token
                    i += 1
                    continue
                }

                // Regular SQL keyword or identifier.
                let attachTightlyToUnary = isPrecededByUnarySign(
                    out: out,
                    prevSignificant: prevSignificant
                )
                if !attachTightlyToUnary {
                    ensureSpaceBeforeToken()
                }

                if Self.allSQLKeywords.contains(upper) {
                    out.append(applyKeywordCase(rawWord, style: options.keywordCase))
                } else {
                    out.append(rawWord)
                }

                prevSignificant = token
                i += 1
            }
        }

        // Clean trailing whitespace on every line and at the end of output.
        let cleaned = out
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                var s = String(line)
                while s.last == " " || s.last == "\t" {
                    s.removeLast()
                }
                return s
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return cleaned
    }

    nonisolated func minifySQL(_ input: String) -> String {
        let rawTokens = tokenizeSQL(input)
        // Strip all comments outside literals.
        let tokens = rawTokens.filter { token in
            switch token {
            case .lineComment, .blockComment:
                return false
            default:
                return true
            }
        }
        guard !tokens.isEmpty else { return "" }

        var out = ""
        out.reserveCapacity(input.count)

        var prev: SQLToken? = nil
        var prevPrev: SQLToken? = nil

        for token in tokens {
            let needsSpace: Bool
            if let p = prev {
                needsSpace = shouldInsertMinifiedSpace(between: p, and: token, beforePrev: prevPrev)
            } else {
                needsSpace = false
            }

            if needsSpace {
                out.append(" ")
            }
            out.append(token.rawText)
            prevPrev = prev
            prev = token
        }

        return out
    }

    // MARK: 2. Smart Case Converter (12 Styles)

    nonisolated func tokenizeIdentifierWords(_ input: String) -> [String] {
        guard !input.isEmpty else { return [] }

        var words: [String] = []
        var chunk: [Character] = []

        func flushChunk() {
            guard !chunk.isEmpty else { return }
            defer { chunk.removeAll(keepingCapacity: true) }

            var start = 0
            let count = chunk.count
            for idx in 1..<count {
                let prev = chunk[idx - 1]
                let curr = chunk[idx]
                let next: Character? = (idx + 1 < count) ? chunk[idx + 1] : nil

                let splitLowerToUpper = prev.isLowercase && curr.isUppercase
                let splitAcronymToWord: Bool
                if prev.isUppercase && curr.isUppercase, let n = next, n.isLowercase {
                    splitAcronymToWord = true
                } else {
                    splitAcronymToWord = false
                }
                let splitLetterDigit = (prev.isLetter && curr.isNumber) || (prev.isNumber && curr.isLetter)

                if splitLowerToUpper || splitAcronymToWord || splitLetterDigit {
                    words.append(String(chunk[start..<idx]))
                    start = idx
                }
            }
            if start < count {
                words.append(String(chunk[start..<count]))
            }
        }

        for ch in input {
            if ch.isLetter || ch.isNumber {
                chunk.append(ch)
            } else {
                flushChunk()
            }
        }
        flushChunk()

        return words
    }

    nonisolated func convertCase(
        _ input: String,
        to style: TextCaseStyle,
        perLine: Bool = true
    ) -> String {
        guard !input.isEmpty else { return "" }

        if perLine {
            let normalized = normalizeNewlines(input)
            return normalized
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { convertSingleSegment(String($0), to: style) }
                .joined(separator: "\n")
        }

        return convertSingleSegment(input, to: style)
    }

    nonisolated func convertAllCases(_ input: String) -> [(style: TextCaseStyle, value: String)] {
        TextCaseStyle.allCases.map { style in
            (style: style, value: convertCase(input, to: style, perLine: true))
        }
    }

    // MARK: 3. Line & Text Transformer + Rich Text Analytics

    nonisolated func transformLines(
        _ input: String,
        operation: TextLineTransform
    ) -> String {
        guard !input.isEmpty else { return "" }

        let normalized = normalizeNewlines(input)
        let lines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        let transformed: [String]
        switch operation {
        case .sortAscending:
            transformed = lines.sorted { $0 < $1 }

        case .sortDescending:
            transformed = lines.sorted { $0 > $1 }

        case .sortCaseInsensitive:
            transformed = lines.sorted { lhs, rhs in
                let cmp = lhs.localizedCaseInsensitiveCompare(rhs)
                if cmp == .orderedSame {
                    return lhs < rhs
                }
                return cmp == .orderedAscending
            }

        case .sortNatural:
            transformed = lines.sorted { lhs, rhs in
                let cmp = lhs.compare(rhs, options: [.numeric, .caseInsensitive])
                if cmp == .orderedSame {
                    return lhs < rhs
                }
                return cmp == .orderedAscending
            }

        case .sortByLength:
            transformed = lines.sorted { lhs, rhs in
                if lhs.count != rhs.count {
                    return lhs.count < rhs.count
                }
                return lhs < rhs
            }

        case .deduplicate:
            var seen = Set<String>()
            seen.reserveCapacity(lines.count)
            var unique: [String] = []
            unique.reserveCapacity(lines.count)
            for line in lines where seen.insert(line).inserted {
                unique.append(line)
            }
            transformed = unique

        case .removeEmptyLines:
            transformed = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        case .trimWhitespace:
            transformed = lines.map { $0.trimmingCharacters(in: .whitespaces) }

        case .reverseLines:
            transformed = Array(lines.reversed())

        case .numberLines:
            transformed = lines.enumerated().map { index, line in
                "\(index + 1). \(line)"
            }

        case .stripLineNumbers:
            transformed = lines.map { stripLeadingLineNumber($0) }
        }

        return transformed.joined(separator: "\n")
    }

    nonisolated func joinLines(
        _ input: String,
        separator: String = ", ",
        skipEmpty: Bool = true
    ) -> String {
        guard !input.isEmpty else { return "" }
        let normalized = normalizeNewlines(input)
        let lines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        let filtered = skipEmpty
            ? lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            : lines
        return filtered.joined(separator: separator)
    }

    nonisolated func splitText(
        _ input: String,
        by delimiter: String,
        trimParts: Bool = true
    ) -> String {
        guard !input.isEmpty else { return "" }
        guard !delimiter.isEmpty else { return input }

        let parts = input.components(separatedBy: delimiter)
        let processed = trimParts
            ? parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            : parts
        return processed.joined(separator: "\n")
    }

    nonisolated func analyzeText(_ input: String) -> DevTextAnalytics {
        let characters = input.count
        let charactersWithoutSpaces = input.reduce(into: 0) { count, ch in
            if !ch.unicodeScalars.allSatisfy(\.properties.isWhitespace) {
                count += 1
            }
        }
        let words = input.split(whereSeparator: { $0.isWhitespace }).count

        let lineCount: Int
        let nonEmptyLineCount: Int
        let uniqueLineCount: Int
        if input.isEmpty {
            lineCount = 0
            nonEmptyLineCount = 0
            uniqueLineCount = 0
        } else {
            let normalized = normalizeNewlines(input)
            let splitLines = normalized
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            lineCount = splitLines.count
            nonEmptyLineCount = splitLines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
            uniqueLineCount = Set(splitLines).count
        }

        let utf8Bytes = input.utf8.count
        let utf16Units = input.utf16.count
        let estimatedReadingSeconds: Int
        if words == 0 {
            estimatedReadingSeconds = 0
        } else {
            estimatedReadingSeconds = max(1, Int((Double(words) / 200.0 * 60.0).rounded()))
        }

        return DevTextAnalytics(
            characters: characters,
            charactersWithoutSpaces: charactersWithoutSpaces,
            words: words,
            lines: lineCount,
            nonEmptyLines: nonEmptyLineCount,
            uniqueLines: uniqueLineCount,
            utf8Bytes: utf8Bytes,
            utf16Units: utf16Units,
            estimatedReadingSeconds: estimatedReadingSeconds
        )
    }

    // MARK: - Private SQL Tokenizer & Formatting Helpers

    private enum SQLToken: Equatable {
        case word(String)
        case number(String)
        case singleQuoted(String)
        case doubleQuoted(String)
        case backtickQuoted(String)
        case bracketQuoted(String)
        case lineComment(String)
        case blockComment(String)
        case openParen
        case closeParen
        case comma
        case semicolon
        case dot
        case operatorToken(String)

        var rawText: String {
            switch self {
            case .word(let s),
                 .number(let s),
                 .singleQuoted(let s),
                 .doubleQuoted(let s),
                 .backtickQuoted(let s),
                 .bracketQuoted(let s),
                 .lineComment(let s),
                 .blockComment(let s),
                 .operatorToken(let s):
                return s
            case .openParen: return "("
            case .closeParen: return ")"
            case .comma: return ","
            case .semicolon: return ";"
            case .dot: return "."
            }
        }
    }

    private func tokenizeSQL(_ input: String) -> [SQLToken] {
        let chars = Array(input)
        let count = chars.count
        var tokens: [SQLToken] = []
        tokens.reserveCapacity(max(16, count / 4))
        var i = 0

        while i < count {
            let ch = chars[i]

            if ch.isWhitespace {
                i += 1
                continue
            }

            // Single-line comment: -- ...
            if ch == "-" && i + 1 < count && chars[i + 1] == "-" {
                let start = i
                i += 2
                while i < count && chars[i] != "\n" && chars[i] != "\r" {
                    i += 1
                }
                tokens.append(.lineComment(String(chars[start..<i])))
                continue
            }

            // Block comment: /* ... */
            if ch == "/" && i + 1 < count && chars[i + 1] == "*" {
                let start = i
                i += 2
                var depth = 1
                while i < count && depth > 0 {
                    if chars[i] == "/" && i + 1 < count && chars[i + 1] == "*" {
                        depth += 1
                        i += 2
                    } else if chars[i] == "*" && i + 1 < count && chars[i + 1] == "/" {
                        depth -= 1
                        i += 2
                    } else {
                        i += 1
                    }
                }
                tokens.append(.blockComment(String(chars[start..<i])))
                continue
            }

            // Single-quoted string literal: '...' (with '' escape)
            if ch == "'" {
                let start = i
                i += 1
                while i < count {
                    if chars[i] == "'" {
                        if i + 1 < count && chars[i + 1] == "'" {
                            i += 2
                            continue
                        }
                        i += 1
                        break
                    }
                    i += 1
                }
                tokens.append(.singleQuoted(String(chars[start..<i])))
                continue
            }

            // Double-quoted identifier: "..." (with "" escape)
            if ch == "\"" {
                let start = i
                i += 1
                while i < count {
                    if chars[i] == "\"" {
                        if i + 1 < count && chars[i + 1] == "\"" {
                            i += 2
                            continue
                        }
                        i += 1
                        break
                    }
                    i += 1
                }
                tokens.append(.doubleQuoted(String(chars[start..<i])))
                continue
            }

            // Backtick-quoted identifier: `...` (with `` escape)
            if ch == "`" {
                let start = i
                i += 1
                while i < count {
                    if chars[i] == "`" {
                        if i + 1 < count && chars[i + 1] == "`" {
                            i += 2
                            continue
                        }
                        i += 1
                        break
                    }
                    i += 1
                }
                tokens.append(.backtickQuoted(String(chars[start..<i])))
                continue
            }

            // Bracket-quoted identifier: [...] (with ]] escape)
            if ch == "[" {
                let start = i
                i += 1
                while i < count {
                    if chars[i] == "]" {
                        if i + 1 < count && chars[i + 1] == "]" {
                            i += 2
                            continue
                        }
                        i += 1
                        break
                    }
                    i += 1
                }
                tokens.append(.bracketQuoted(String(chars[start..<i])))
                continue
            }

            // Punctuation tokens
            switch ch {
            case "(":
                tokens.append(.openParen)
                i += 1
                continue
            case ")":
                tokens.append(.closeParen)
                i += 1
                continue
            case ",":
                tokens.append(.comma)
                i += 1
                continue
            case ";":
                tokens.append(.semicolon)
                i += 1
                continue
            case ".":
                // Leading decimal number like .5
                if i + 1 < count && chars[i + 1].isASCII && chars[i + 1].isNumber {
                    let start = i
                    i += 1
                    while i < count && chars[i].isASCII && chars[i].isNumber {
                        i += 1
                    }
                    tokens.append(.number(String(chars[start..<i])))
                    continue
                }
                tokens.append(.dot)
                i += 1
                continue
            default:
                break
            }

            // Numeric literal (integer, decimal, hex, scientific)
            if ch.isASCII && ch.isNumber {
                let start = i
                i += 1
                if ch == "0" && i < count && (chars[i] == "x" || chars[i] == "X") {
                    i += 1
                    while i < count && chars[i].isHexDigit {
                        i += 1
                    }
                } else {
                    while i < count && chars[i].isASCII && chars[i].isNumber {
                        i += 1
                    }
                    if i + 1 < count && chars[i] == "." && chars[i + 1].isASCII && chars[i + 1].isNumber {
                        i += 1
                        while i < count && chars[i].isASCII && chars[i].isNumber {
                            i += 1
                        }
                    }
                    if i < count && (chars[i] == "e" || chars[i] == "E") {
                        var expIdx = i + 1
                        if expIdx < count && (chars[expIdx] == "+" || chars[expIdx] == "-") {
                            expIdx += 1
                        }
                        if expIdx < count && chars[expIdx].isASCII && chars[expIdx].isNumber {
                            i = expIdx + 1
                            while i < count && chars[i].isASCII && chars[i].isNumber {
                                i += 1
                            }
                        }
                    }
                }
                tokens.append(.number(String(chars[start..<i])))
                continue
            }

            // Word / keyword / identifier / parameter ($1, @param)
            if ch.isLetter || ch == "_" || ch == "@" || ch == "$" || ch == "#" {
                let start = i
                i += 1
                while i < count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_" || chars[i] == "$" || chars[i] == "#") {
                    i += 1
                }
                tokens.append(.word(String(chars[start..<i])))
                continue
            }

            // Multi-character operators
            if i + 2 < count {
                let three = String(chars[i..<(i + 3)])
                if three == "->>" || three == "#>>" {
                    tokens.append(.operatorToken(three))
                    i += 3
                    continue
                }
            }
            if i + 1 < count {
                let two = String(chars[i..<(i + 2)])
                if Self.twoCharOperators.contains(two) {
                    tokens.append(.operatorToken(two))
                    i += 2
                    continue
                }
            }

            // Single-character operator / symbol
            tokens.append(.operatorToken(String(ch)))
            i += 1
        }

        return tokens
    }

    private func matchMultiWordClause(
        tokens: [SQLToken],
        startIndex: Int
    ) -> (canonical: String, words: [String], count: Int)? {
        guard case .word(let w0) = tokens[startIndex] else { return nil }
        let u0 = w0.uppercased()

        if startIndex + 2 < tokens.count,
           case .word(let w1) = tokens[startIndex + 1],
           case .word(let w2) = tokens[startIndex + 2] {
            let three = "\(u0) \(w1.uppercased()) \(w2.uppercased())"
            if Self.threeWordClauses.contains(three) {
                return (three, [w0, w1, w2], 3)
            }
        }

        if startIndex + 1 < tokens.count,
           case .word(let w1) = tokens[startIndex + 1] {
            let two = "\(u0) \(w1.uppercased())"
            if Self.twoWordClauses.contains(two) {
                return (two, [w0, w1], 2)
            }
        }

        return nil
    }

    private func applyKeywordCase(_ word: String, style: SQLKeywordCase) -> String {
        switch style {
        case .uppercase:
            return word.uppercased()
        case .lowercase:
            return word.lowercased()
        case .preserve:
            return word
        }
    }

    private func isAtFreshBlockStart(_ out: String) -> Bool {
        if out.isEmpty { return true }
        var idx = out.endIndex
        while idx > out.startIndex {
            let prev = out.index(before: idx)
            let ch = out[prev]
            if ch == " " || ch == "\t" {
                idx = prev
                continue
            }
            return ch == "\n"
        }
        return true
    }

    private func currentLineIndentLevel(in out: String, indentUnitCount: Int) -> Int {
        guard let lastNewline = out.lastIndex(of: "\n") else {
            return 0
        }
        let lineStart = out.index(after: lastNewline)
        var leadingSpaces = 0
        var idx = lineStart
        while idx < out.endIndex && out[idx] == " " {
            leadingSpaces += 1
            idx = out.index(after: idx)
        }
        return leadingSpaces / max(1, indentUnitCount)
    }

    private func isUnaryOperatorContext(prevSignificant: SQLToken?) -> Bool {
        guard let prev = prevSignificant else { return true }
        switch prev {
        case .openParen, .comma, .semicolon, .operatorToken:
            return true
        case .word(let w):
            return Self.unaryPrecedingKeywords.contains(w.uppercased())
        default:
            return false
        }
    }

    private func isPrecededByUnarySign(out: String, prevSignificant: SQLToken?) -> Bool {
        guard case .operatorToken(let op)? = prevSignificant, op == "-" || op == "+" else {
            return false
        }
        // Unary sign was emitted right before this token if the character before the sign
        // was whitespace, '(', ',', or start of output.
        guard out.count >= 1, out.last == Character(op) else { return false }
        if out.count == 1 { return true }
        let beforeSign = out[out.index(out.endIndex, offsetBy: -2)]
        return beforeSign == " " || beforeSign == "\n" || beforeSign == "(" || beforeSign == ","
    }

    private func shouldInsertMinifiedSpace(
        between prev: SQLToken,
        and curr: SQLToken,
        beforePrev: SQLToken?
    ) -> Bool {
        // Never insert spaces around '.', ',', ';', after '(', or before ')'.
        switch prev {
        case .openParen, .comma, .semicolon, .dot:
            return false
        case .operatorToken(let op) where op == "::":
            return false
        case .operatorToken(let op) where (op == "-" || op == "+"):
            if isUnaryOperatorContext(prevSignificant: beforePrev) {
                switch curr {
                case .number, .word:
                    return false
                default:
                    break
                }
            }
        default:
            break
        }

        switch curr {
        case .closeParen, .comma, .semicolon, .dot:
            return false
        case .operatorToken(let op) where op == "::":
            return false
        case .openParen:
            // Attach '(' tightly to function names (non-clause identifiers).
            if case .word(let prevWord) = prev {
                return Self.keywordsSpacedBeforeParen.contains(prevWord.uppercased())
            }
            if case .closeParen = prev {
                return false
            }
            return true
        default:
            return true
        }
    }

    // MARK: - Private Case & Line Helpers

    private func convertSingleSegment(_ segment: String, to style: TextCaseStyle) -> String {
        switch style {
        case .uppercase:
            return segment.uppercased()
        case .lowercase:
            return segment.lowercased()
        default:
            break
        }

        let words = tokenizeIdentifierWords(segment)
        guard !words.isEmpty else { return "" }

        let lowerWords = words.map { $0.lowercased() }

        switch style {
        case .camelCase:
            let head = lowerWords[0]
            let tail = lowerWords.dropFirst().map(capitalizeFirstLetter)
            return ([head] + tail).joined()

        case .pascalCase:
            return lowerWords.map(capitalizeFirstLetter).joined()

        case .snakeCase:
            return lowerWords.joined(separator: "_")

        case .screamingSnakeCase:
            return words.map { $0.uppercased() }.joined(separator: "_")

        case .kebabCase:
            return lowerWords.joined(separator: "-")

        case .trainCase:
            return lowerWords.map(capitalizeFirstLetter).joined(separator: "-")

        case .dotCase:
            return lowerWords.joined(separator: ".")

        case .pathCase:
            return lowerWords.joined(separator: "/")

        case .titleCase:
            return lowerWords.map(capitalizeFirstLetter).joined(separator: " ")

        case .sentenceCase:
            let head = capitalizeFirstLetter(lowerWords[0])
            if lowerWords.count == 1 {
                return head
            }
            return head + " " + lowerWords.dropFirst().joined(separator: " ")

        case .uppercase:
            return segment.uppercased()

        case .lowercase:
            return segment.lowercased()
        }
    }

    private func capitalizeFirstLetter(_ word: String) -> String {
        guard let first = word.first else { return "" }
        return String(first).uppercased() + word.dropFirst().lowercased()
    }

    private func normalizeNewlines(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    /// Strips common leading line-number prefixes like `"1. "`, `"02) "`, `"3: "`,
    /// `"4 | "`, `"5 - "`, or `"6\t"` while leaving dates (`2026-12-22`) and decimals (`3.14`) untouched.
    private func stripLeadingLineNumber(_ line: String) -> String {
        let chars = Array(line)
        let count = chars.count
        var i = 0

        // Optional leading horizontal whitespace
        while i < count && (chars[i] == " " || chars[i] == "\t") {
            i += 1
        }

        // At least one ASCII digit
        let digitStart = i
        while i < count && chars[i].isASCII && chars[i].isNumber {
            i += 1
        }
        guard i > digitStart && i < count else {
            return line
        }

        // Optional spaces before separator (e.g. "12 | foo")
        let afterDigits = i
        var sepIdx = i
        while sepIdx < count && (chars[sepIdx] == " " || chars[sepIdx] == "\t") {
            sepIdx += 1
        }

        if sepIdx < count {
            let sep = chars[sepIdx]
            if sep == ")" || sep == ":" || sep == "|" {
                var contentIdx = sepIdx + 1
                while contentIdx < count && (chars[contentIdx] == " " || chars[contentIdx] == "\t") {
                    contentIdx += 1
                }
                return String(chars[contentIdx..<count])
            }
            if sep == "." {
                // Avoid stripping decimal numbers like "3.14".
                let nextIdx = sepIdx + 1
                if nextIdx == count || chars[nextIdx] == " " || chars[nextIdx] == "\t" {
                    var contentIdx = nextIdx
                    while contentIdx < count && (chars[contentIdx] == " " || chars[contentIdx] == "\t") {
                        contentIdx += 1
                    }
                    return String(chars[contentIdx..<count])
                }
                return line
            }
            if sep == "-" {
                // Avoid stripping ISO dates like "2026-12-22"; require whitespace after '-'.
                let nextIdx = sepIdx + 1
                if nextIdx < count && (chars[nextIdx] == " " || chars[nextIdx] == "\t") {
                    var contentIdx = nextIdx
                    while contentIdx < count && (chars[contentIdx] == " " || chars[contentIdx] == "\t") {
                        contentIdx += 1
                    }
                    return String(chars[contentIdx..<count])
                }
                return line
            }
        }

        // Bare number followed by whitespace (e.g. "1   Hello" or "12\tWorld")
        if sepIdx > afterDigits {
            return String(chars[sepIdx..<count])
        }

        return line
    }

    // MARK: - SQL Keyword Tables

    private static let threeWordClauses: Set<String> = [
        "LEFT OUTER JOIN",
        "RIGHT OUTER JOIN",
        "FULL OUTER JOIN"
    ]

    private static let twoWordClauses: Set<String> = [
        "INNER JOIN",
        "LEFT JOIN",
        "RIGHT JOIN",
        "FULL JOIN",
        "CROSS JOIN",
        "NATURAL JOIN",
        "GROUP BY",
        "ORDER BY",
        "INSERT INTO",
        "DELETE FROM",
        "CREATE TABLE",
        "ALTER TABLE",
        "UNION ALL",
        "INTERSECT ALL",
        "EXCEPT ALL"
    ]

    private static let singleWordMajorClauses: Set<String> = [
        "FROM",
        "WHERE",
        "JOIN",
        "HAVING",
        "LIMIT",
        "OFFSET",
        "UPDATE",
        "RETURNING"
    ]

    private static let keywordsSpacedBeforeParen: Set<String> = [
        "IN", "NOT", "EXISTS", "VALUES", "OVER", "USING", "FILTER",
        "WHERE", "AND", "OR", "ON", "AS", "SELECT", "FROM", "JOIN",
        "WHEN", "THEN", "ELSE", "SET", "HAVING", "CASE", "INTO",
        "TABLE", "ANY", "SOME", "ALL", "RETURN", "RETURNING"
    ]

    private static let unaryPrecedingKeywords: Set<String> = [
        "SELECT", "WHERE", "AND", "OR", "NOT", "ON", "HAVING",
        "SET", "VALUES", "WHEN", "THEN", "ELSE", "CASE", "IN",
        "BETWEEN", "LIMIT", "OFFSET", "RETURN", "RETURNING"
    ]

    private static let twoCharOperators: Set<String> = [
        "!=", "<>", "<=", ">=", "||", "::", "->", ":=", "&&", "<<", ">>", "+=", "-=", "*=", "/="
    ]

    private static let allSQLKeywords: Set<String> = [
        "ADD", "ALL", "ALTER", "ANALYZE", "AND", "ANY", "AS", "ASC",
        "AUTOINCREMENT", "AUTO_INCREMENT", "BEGIN", "BETWEEN", "BIGINT",
        "BLOB", "BOOL", "BOOLEAN", "BY", "CASCADE", "CASE", "CAST", "CHAR",
        "CHECK", "COLUMN", "COMMIT", "CONSTRAINT", "CREATE", "CROSS",
        "CURRENT_DATE", "CURRENT_TIME", "CURRENT_TIMESTAMP", "DATABASE",
        "DATE", "DATETIME", "DECIMAL", "DEFAULT", "DELETE", "DESC",
        "DISTINCT", "DOUBLE", "DROP", "ELSE", "END", "EXCEPT", "EXISTS",
        "EXPLAIN", "FALSE", "FETCH", "FILTER", "FIRST", "FLOAT", "FOREIGN",
        "FROM", "FULL", "GROUP", "HAVING", "IF", "ILIKE", "IN", "INDEX",
        "INNER", "INSERT", "INT", "INTEGER", "INTERSECT", "INTO", "IS",
        "JOIN", "JSON", "JSONB", "KEY", "LAST", "LEFT", "LIKE", "LIMIT",
        "NATURAL", "NEXT", "NOT", "NULL", "NULLS", "NUMERIC", "OFFSET",
        "ON", "ONLY", "OR", "ORDER", "OUTER", "OVER", "PARTITION", "PRIMARY",
        "REAL", "RECURSIVE", "REFERENCES", "RENAME", "REPLACE", "RESTRICT",
        "RETURN", "RETURNING", "RIGHT", "ROLLBACK", "ROW", "ROWS", "SCHEMA",
        "SELECT", "SET", "SMALLINT", "SOME", "TABLE", "TEMP", "TEMPORARY",
        "TEXT", "THEN", "TIMESTAMP", "TO", "TOP", "TRANSACTION", "TRIGGER",
        "TRUE", "UNION", "UNIQUE", "UPDATE", "USING", "UUID", "VALUES",
        "VARCHAR", "VIEW", "WHEN", "WHERE", "WINDOW", "WITH", "WITHIN"
    ]
}
