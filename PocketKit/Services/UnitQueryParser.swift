//
//  UnitQueryParser.swift
//  PocketKit
//

import Foundation

struct UnitQueryMatch: Equatable, Sendable {
    let category: ConversionCategory
    let storageMode: DigitalStorageMode
    let value: Double
    let rawValueExpression: String
    let fromUnit: NamedDimension
    let toUnit: NamedDimension?
    let convertedValue: Double?
}

struct UnitSearchResult: Identifiable, Equatable, Sendable {
    var id: String { "\(category.rawValue)::\(storageMode.rawValue)::\(unit.id)" }
    let category: ConversionCategory
    let storageMode: DigitalStorageMode
    let unit: NamedDimension
    let score: Int
}

struct UnitQueryParser: Sendable {
    static let shared = UnitQueryParser()
    private static let catalog = UnitCatalog()

    init() {}

    // MARK: - Static Forwarding API

    static func parse(
        _ query: String,
        preferredStorageMode: DigitalStorageMode = .siDecimal,
        typographyBasePx: Double = 16.0
    ) -> UnitQueryMatch? {
        shared.parse(
            query,
            preferredStorageMode: preferredStorageMode,
            typographyBasePx: typographyBasePx
        )
    }

    static func searchUnits(
        matching query: String,
        preferredStorageMode: DigitalStorageMode = .siDecimal,
        limit: Int = 12
    ) -> [UnitSearchResult] {
        shared.searchUnits(
            matching: query,
            preferredStorageMode: preferredStorageMode,
            limit: limit
        )
    }

    // MARK: - Natural Query Parsing

    func parse(
        _ query: String,
        preferredStorageMode: DigitalStorageMode = .siDecimal,
        typographyBasePx: Double = 16.0
    ) -> UnitQueryMatch? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        // 1. First check unambiguous connectors (->, =>, →, =, to, into, as).
        //    If present, treat strictly as a two-sided conversion query (never silently drop the target).
        let unambiguousConnectors = Self.findUnambiguousConnectors(in: trimmed)
        if unambiguousConnectors.count > 1 {
            return nil
        }
        if let connector = unambiguousConnectors.first {
            let left = String(trimmed[..<connector.range.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(trimmed[connector.range.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return parseTwoSided(
                left: left,
                right: right,
                preferredStorageMode: preferredStorageMode,
                typographyBasePx: typographyBasePx
            )
        }

        // 2. Otherwise, check whitespace-bounded "in" tokens which can act as either a connector
        //    ("100 f in c", "100 cm in in", "5'11 in m") or the Inches unit ("12 in", "5 ft 11 in").
        let inConnectors = Self.findInWordConnectors(in: trimmed)
        for connector in inConnectors {
            let left = String(trimmed[..<connector.range.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(trimmed[connector.range.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = parseTwoSided(
                left: left,
                right: right,
                preferredStorageMode: preferredStorageMode,
                typographyBasePx: typographyBasePx
            ) {
                return match
            }
        }

        // 3. Fall back to single-sided query (value/expression + source unit, or compound feet & inches).
        return parseSingleSided(
            trimmed,
            preferredStorageMode: preferredStorageMode
        )
    }

    // MARK: - Cross-Category Unit Search

    func searchUnits(
        matching query: String,
        preferredStorageMode: DigitalStorageMode = .siDecimal,
        limit: Int = 12
    ) -> [UnitSearchResult] {
        guard limit > 0 else {
            return []
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }

        let normalizedCaseSensitive = Self.normalizeSearchQueryPreservingCase(trimmed)
        let normalizedLower = normalizedCaseSensitive.lowercased()

        var bestById: [String: (result: UnitSearchResult, categoryPriority: Int)] = [:]

        for entry in Self.catalog.entries {
            let effectiveStorageMode: DigitalStorageMode
            let isAlternateStorageUnit: Bool

            if entry.category == .digitalStorage {
                if let intrinsic = entry.intrinsicStorageMode {
                    effectiveStorageMode = intrinsic
                    isAlternateStorageUnit = (intrinsic != preferredStorageMode)
                } else {
                    effectiveStorageMode = preferredStorageMode
                    isAlternateStorageUnit = false
                }
            } else {
                effectiveStorageMode = preferredStorageMode
                isAlternateStorageUnit = false
            }

            guard let score = Self.searchScore(
                for: entry,
                queryCaseSensitive: normalizedCaseSensitive,
                queryLowercased: normalizedLower,
                isAlternateStorageUnit: isAlternateStorageUnit
            ) else {
                continue
            }

            let candidate = UnitSearchResult(
                category: entry.category,
                storageMode: effectiveStorageMode,
                unit: entry.unit,
                score: score
            )

            if let existing = bestById[candidate.id] {
                if candidate.score > existing.result.score {
                    bestById[candidate.id] = (candidate, entry.categoryPriority)
                }
            } else {
                bestById[candidate.id] = (candidate, entry.categoryPriority)
            }
        }

        let sorted = bestById.values.sorted { lhs, rhs in
            if lhs.result.score != rhs.result.score {
                return lhs.result.score > rhs.result.score
            }
            let nameOrder = lhs.result.unit.name.localizedCaseInsensitiveCompare(rhs.result.unit.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            if lhs.categoryPriority != rhs.categoryPriority {
                return lhs.categoryPriority < rhs.categoryPriority
            }
            return lhs.result.id < rhs.result.id
        }

        return sorted.prefix(limit).map(\.result)
    }

    // MARK: - Two-Sided & Single-Sided Query Resolution

    private func parseTwoSided(
        left: String,
        right: String,
        preferredStorageMode: DigitalStorageMode,
        typographyBasePx: Double
    ) -> UnitQueryMatch? {
        guard !left.isEmpty, !right.isEmpty else {
            return nil
        }

        guard let parsedLeft = parseLeftSide(left) else {
            return nil
        }

        let toCandidates = Self.catalog.matchUnitToken(right)
        guard !toCandidates.isEmpty else {
            return nil
        }

        guard let bestPair = Self.selectBestPair(
            from: parsedLeft.unitCandidates,
            to: toCandidates
        ) else {
            return nil
        }

        let converted = UnitConversionService.shared.convert(
            value: parsedLeft.value,
            from: bestPair.from.entry.unit,
            to: bestPair.to.entry.unit,
            typographyBasePx: typographyBasePx
        )
        guard converted.isFinite else {
            return nil
        }

        let storageMode = Self.resolveStorageMode(
            category: bestPair.from.entry.category,
            from: bestPair.from.entry,
            to: bestPair.to.entry,
            preferred: preferredStorageMode
        )

        return UnitQueryMatch(
            category: bestPair.from.entry.category,
            storageMode: storageMode,
            value: parsedLeft.value,
            rawValueExpression: parsedLeft.rawValueExpression,
            fromUnit: bestPair.from.entry.unit,
            toUnit: bestPair.to.entry.unit,
            convertedValue: converted
        )
    }

    private func parseSingleSided(
        _ input: String,
        preferredStorageMode: DigitalStorageMode
    ) -> UnitQueryMatch? {
        guard let parsedLeft = parseLeftSide(input) else {
            return nil
        }

        guard let bestSource = Self.selectBestSingle(from: parsedLeft.unitCandidates) else {
            return nil
        }

        let storageMode = Self.resolveStorageMode(
            category: bestSource.entry.category,
            from: bestSource.entry,
            to: nil,
            preferred: preferredStorageMode
        )

        return UnitQueryMatch(
            category: bestSource.entry.category,
            storageMode: storageMode,
            value: parsedLeft.value,
            rawValueExpression: parsedLeft.rawValueExpression,
            fromUnit: bestSource.entry.unit,
            toUnit: nil,
            convertedValue: nil
        )
    }

    private struct ParsedLeftSide: Sendable {
        let value: Double
        let rawValueExpression: String
        let unitCandidates: [UnitCandidate]
    }

    private func parseLeftSide(_ left: String) -> ParsedLeftSide? {
        // Check compound feet & inches first (e.g. "5' 11\"", "5'11", "5 ft 11 in").
        if let totalFeet = UnitExpressionParser.parseFeetAndInches(left),
           totalFeet.isFinite,
           let feetEntry = Self.catalog.lengthFeetEntry {
            return ParsedLeftSide(
                value: totalFeet,
                rawValueExpression: left,
                unitCandidates: [UnitCandidate(entry: feetEntry, tier: .exactSymbolCaseSensitive)]
            )
        }

        guard let split = Self.splitExpressionAndUnit(left) else {
            return nil
        }

        guard let evaluatedValue = try? UnitExpressionParser.evaluate(split.expression),
              evaluatedValue.isFinite else {
            return nil
        }

        let unitCandidates = Self.catalog.matchUnitToken(split.unit)
        guard !unitCandidates.isEmpty else {
            return nil
        }

        return ParsedLeftSide(
            value: evaluatedValue,
            rawValueExpression: split.expression,
            unitCandidates: unitCandidates
        )
    }

    private static func resolveStorageMode(
        category: ConversionCategory,
        from: IndexedUnit,
        to: IndexedUnit?,
        preferred: DigitalStorageMode
    ) -> DigitalStorageMode {
        guard category == .digitalStorage else {
            return preferred
        }
        return from.intrinsicStorageMode ?? to?.intrinsicStorageMode ?? preferred
    }

    // MARK: - Candidate Disambiguation

    private static func selectBestPair(
        from fromCandidates: [UnitCandidate],
        to toCandidates: [UnitCandidate]
    ) -> (from: UnitCandidate, to: UnitCandidate)? {
        var best: (from: UnitCandidate, to: UnitCandidate)?

        for fromCandidate in fromCandidates {
            for toCandidate in toCandidates {
                guard fromCandidate.entry.category == toCandidate.entry.category else {
                    continue
                }

                if let currentBest = best {
                    if isBetterPair((fromCandidate, toCandidate), than: currentBest) {
                        best = (fromCandidate, toCandidate)
                    }
                } else {
                    best = (fromCandidate, toCandidate)
                }
            }
        }

        return best
    }

    private static func isBetterPair(
        _ lhs: (from: UnitCandidate, to: UnitCandidate),
        than rhs: (from: UnitCandidate, to: UnitCandidate)
    ) -> Bool {
        let lhsSum = lhs.from.tier.rawValue + lhs.to.tier.rawValue
        let rhsSum = rhs.from.tier.rawValue + rhs.to.tier.rawValue
        if lhsSum != rhsSum {
            return lhsSum > rhsSum
        }

        let lhsMin = min(lhs.from.tier.rawValue, lhs.to.tier.rawValue)
        let rhsMin = min(rhs.from.tier.rawValue, rhs.to.tier.rawValue)
        if lhsMin != rhsMin {
            return lhsMin > rhsMin
        }

        if lhs.from.entry.categoryPriority != rhs.from.entry.categoryPriority {
            return lhs.from.entry.categoryPriority < rhs.from.entry.categoryPriority
        }

        if lhs.from.entry.unitIndex != rhs.from.entry.unitIndex {
            return lhs.from.entry.unitIndex < rhs.from.entry.unitIndex
        }

        return lhs.to.entry.unitIndex < rhs.to.entry.unitIndex
    }

    private static func selectBestSingle(from candidates: [UnitCandidate]) -> UnitCandidate? {
        candidates.min { lhs, rhs in
            if lhs.tier != rhs.tier {
                return lhs.tier.rawValue > rhs.tier.rawValue
            }
            if lhs.entry.categoryPriority != rhs.entry.categoryPriority {
                return lhs.entry.categoryPriority < rhs.entry.categoryPriority
            }
            return lhs.entry.unitIndex < rhs.entry.unitIndex
        }
    }

    // MARK: - Connector Detection

    private struct ConnectorSpan: Sendable {
        let range: Range<String.Index>
    }

    private static let unambiguousWordConnectors: Set<String> = ["to", "into", "as"]

    private static func findUnambiguousConnectors(in source: String) -> [ConnectorSpan] {
        var spans: [ConnectorSpan] = []
        var index = source.startIndex
        let end = source.endIndex

        while index < end {
            let char = source[index]

            if char == "-" {
                let next = source.index(after: index)
                if next < end, source[next] == ">" {
                    let afterArrow = source.index(after: next)
                    spans.append(ConnectorSpan(range: index..<afterArrow))
                    index = afterArrow
                    continue
                }
            } else if char == "=" {
                let next = source.index(after: index)
                if next < end, source[next] == ">" {
                    let afterArrow = source.index(after: next)
                    spans.append(ConnectorSpan(range: index..<afterArrow))
                    index = afterArrow
                    continue
                } else {
                    spans.append(ConnectorSpan(range: index..<next))
                    index = next
                    continue
                }
            } else if char == "→" {
                let next = source.index(after: index)
                spans.append(ConnectorSpan(range: index..<next))
                index = next
                continue
            }

            index = source.index(after: index)
        }

        // Also scan whitespace-bounded word connectors ("to", "into", "as").
        let wordSpans = findStandaloneWords(in: source, matching: unambiguousWordConnectors)
        spans.append(contentsOf: wordSpans)
        spans.sort { $0.range.lowerBound < $1.range.lowerBound }
        return spans
    }

    private static func findInWordConnectors(in source: String) -> [ConnectorSpan] {
        findStandaloneWords(in: source, matching: ["in"])
    }

    private static func findStandaloneWords(
        in source: String,
        matching targetWords: Set<String>
    ) -> [ConnectorSpan] {
        var spans: [ConnectorSpan] = []
        var index = source.startIndex
        let end = source.endIndex

        while index < end {
            if source[index].isWhitespace {
                index = source.index(after: index)
                continue
            }

            let wordStart = index
            while index < end, !source[index].isWhitespace {
                index = source.index(after: index)
            }
            let wordEnd = index

            // Word connectors must have whitespace on both sides inside the trimmed string.
            guard wordStart > source.startIndex, wordEnd < end else {
                continue
            }

            let lowerWord = source[wordStart..<wordEnd].lowercased()
            if targetWords.contains(lowerWord) {
                spans.append(ConnectorSpan(range: wordStart..<wordEnd))
            }
        }

        return spans
    }

    // MARK: - Expression / Unit Prefix Splitting

    private static func splitExpressionAndUnit(_ source: String) -> (expression: String, unit: String)? {
        var index = source.startIndex
        let end = source.endIndex
        var lastExpressionEnd: String.Index?

        while index < end {
            let char = source[index]

            if char.isWhitespace {
                index = source.index(after: index)
                continue
            }

            if isASCIIDigit(char) || char == "." {
                scanNumericToken(in: source, index: &index)
                lastExpressionEnd = index
                continue
            }

            switch char {
            case "+", "-", "−", "*", "×", "/", "÷", "^", "(", ")":
                index = source.index(after: index)
                lastExpressionEnd = index
            default:
                // First character outside valid math expression tokens begins the unit token.
                guard let exprEnd = lastExpressionEnd else {
                    return nil
                }
                let expression = String(source[..<exprEnd])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let unit = String(source[index...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !expression.isEmpty, !unit.isEmpty else {
                    return nil
                }
                return (expression, unit)
            }
        }

        return nil
    }

    private static func scanNumericToken(in source: String, index: inout String.Index) {
        let end = source.endIndex

        while index < end {
            let char = source[index]
            if isASCIIDigit(char) || char == "," || char == "." {
                index = source.index(after: index)
            } else {
                break
            }
        }

        // Only consume scientific notation (e/E) when followed by an optional sign and digit(s).
        // This keeps attached units like "1eV" intact while supporting "1e3m" and "1.5e-2kg".
        if index < end, source[index] == "e" || source[index] == "E" {
            var lookahead = source.index(after: index)
            if lookahead < end,
               source[lookahead] == "+" || source[lookahead] == "-" || source[lookahead] == "−" {
                lookahead = source.index(after: lookahead)
            }
            if lookahead < end, isASCIIDigit(source[lookahead]) {
                index = lookahead
                while index < end, isASCIIDigit(source[index]) {
                    index = source.index(after: index)
                }
            }
        }
    }

    private static func isASCIIDigit(_ char: Character) -> Bool {
        guard let scalar = char.unicodeScalars.first, char.unicodeScalars.count == 1 else {
            return false
        }
        return scalar.value >= 48 && scalar.value <= 57
    }

    // MARK: - Search Scoring

    private static func searchScore(
        for entry: IndexedUnit,
        queryCaseSensitive: String,
        queryLowercased: String,
        isAlternateStorageUnit: Bool
    ) -> Int? {
        var bestScore: Int?

        func record(_ score: Int) {
            if let existing = bestScore {
                if score > existing {
                    bestScore = score
                }
            } else {
                bestScore = score
            }
        }

        if entry.normalizedSymbol == queryCaseSensitive {
            record(1000)
        }

        if entry.exactCaseSensitiveAliases.contains(queryCaseSensitive) {
            record(950)
        }

        if entry.symbolLowercased == queryLowercased {
            record(900)
        }

        if entry.searchAliasesLowercased.contains(queryLowercased) {
            record(850)
        }

        if entry.symbolLowercased.hasPrefix(queryLowercased) {
            record(700)
        }

        if entry.searchAliasesLowercased.contains(where: { $0.hasPrefix(queryLowercased) }) {
            record(650)
        }

        if entry.nameLowercased.hasPrefix(queryLowercased) {
            record(600)
        }

        // For alternate Digital Storage mode units (IEC when preferred is SI, or SI when preferred is IEC),
        // only surface them on direct symbol/alias/name-prefix matches or explicit standard keywords
        // so generic queries like "byte" or "digital storage" stay focused on the preferred standard.
        if isAlternateStorageUnit {
            if let intrinsic = entry.intrinsicStorageMode {
                switch intrinsic {
                case .binaryIEC:
                    if queryLowercased == "iec" || queryLowercased == "binary" || queryLowercased.contains("ibi") {
                        record(250)
                    }
                case .siDecimal:
                    if queryLowercased == "si" || queryLowercased == "decimal" {
                        record(250)
                    }
                }
            }
            return bestScore
        }

        if entry.nameWordsLowercased.contains(where: { $0.hasPrefix(queryLowercased) }) {
            record(500)
        }

        if entry.symbolLowercased.contains(queryLowercased)
            || entry.searchAliasesLowercased.contains(where: { $0.contains(queryLowercased) }) {
            record(400)
        }

        if entry.nameLowercased.contains(queryLowercased) {
            record(350)
        }

        if entry.categoryNameLowercased.hasPrefix(queryLowercased) {
            record(250)
        } else if entry.categoryNameLowercased.contains(queryLowercased) {
            record(200)
        }

        return bestScore
    }

    // MARK: - Normalization Helpers

    private static func normalizeUnitTokenPreservingCase(_ raw: String) -> String {
        var result = normalizeCommonUnicodeAndSpaces(raw)

        // Normalize spaces around degree symbol (e.g. "° C" -> "°C").
        while result.contains("° ") {
            result = result.replacingOccurrences(of: "° ", with: "°")
        }

        // Normalize spaces around slash inside compound rate/pressure units (e.g. "MB / s" -> "MB/s").
        while result.contains(" /") {
            result = result.replacingOccurrences(of: " /", with: "/")
        }
        while result.contains("/ ") {
            result = result.replacingOccurrences(of: "/ ", with: "/")
        }

        // Normalize spaces around caret exponents (e.g. "m ^ 2" -> "m^2").
        while result.contains(" ^") {
            result = result.replacingOccurrences(of: " ^", with: "^")
        }
        while result.contains("^ ") {
            result = result.replacingOccurrences(of: "^ ", with: "^")
        }

        // Normalize caret exponents inside area/volume unit tokens (e.g. "m^2" -> "m2", "ft^3" -> "ft3").
        if result.hasSuffix("^2") || result.hasSuffix("^3") {
            let prefixEnd = result.index(result.endIndex, offsetBy: -2)
            if prefixEnd > result.startIndex {
                let charBeforeCaret = result[result.index(before: prefixEnd)]
                if charBeforeCaret.isLetter {
                    let exponentChar = result[result.index(before: result.endIndex)]
                    result = String(result[..<prefixEnd]) + String(exponentChar)
                }
            }
        }

        return result
    }

    private static func normalizeSearchQueryPreservingCase(_ raw: String) -> String {
        normalizeCommonUnicodeAndSpaces(raw)
    }

    private static func normalizeCommonUnicodeAndSpaces(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ""
        }

        var normalized = ""
        normalized.reserveCapacity(trimmed.count)
        var previousWasSpace = false

        for char in trimmed {
            if char.isWhitespace {
                if !previousWasSpace {
                    normalized.append(" ")
                    previousWasSpace = true
                }
                continue
            }

            previousWasSpace = false
            switch char {
            case "μ":
                // Greek small letter mu (U+03BC) -> micro sign (U+00B5)
                normalized.append("µ")
            case "º":
                // Masculine ordinal indicator (U+00BA) -> degree sign (U+00B0)
                normalized.append("°")
            default:
                normalized.append(char)
            }
        }

        return normalized
    }

    // MARK: - Prebuilt Immutable Unit Catalog

    private enum MatchTier: Int, Equatable, Sendable {
        case secondaryCaseInsensitive = 1
        case primaryCaseInsensitive = 2
        case exactAliasCaseSensitive = 3
        case exactSymbolCaseSensitive = 4
    }

    private struct UnitCandidate: Sendable {
        let entry: IndexedUnit
        let tier: MatchTier
    }

    private struct IndexedUnit: Sendable {
        let category: ConversionCategory
        let intrinsicStorageMode: DigitalStorageMode?
        let unit: NamedDimension
        let categoryPriority: Int
        let unitIndex: Int
        let normalizedSymbol: String
        let symbolLowercased: String
        let exactCaseSensitiveAliases: Set<String>
        let primaryAliasesLowercased: Set<String>
        let secondaryAliasesLowercased: Set<String>
        let searchAliasesLowercased: [String]
        let nameLowercased: String
        let nameWordsLowercased: [String]
        let categoryNameLowercased: String
    }

    private struct UnitCatalog: Sendable {
        let entries: [IndexedUnit]
        let lengthFeetEntry: IndexedUnit?

        private let byExactSymbol: [String: [IndexedUnit]]
        private let byExactAlias: [String: [IndexedUnit]]
        private let byPrimaryLowercased: [String: [IndexedUnit]]
        private let bySecondaryLowercased: [String: [IndexedUnit]]

        init() {
            var builtEntries: [IndexedUnit] = []
            var exactSymbolMap: [String: [IndexedUnit]] = [:]
            var exactAliasMap: [String: [IndexedUnit]] = [:]
            var primaryLowerMap: [String: [IndexedUnit]] = [:]
            var secondaryLowerMap: [String: [IndexedUnit]] = [:]
            var feetEntry: IndexedUnit?

            for (categoryPriority, category) in ConversionCategory.allCases.enumerated() {
                if category == .digitalStorage {
                    let siUnits = category.units(mode: .siDecimal)
                    for (unitIndex, unit) in siUnits.enumerated() {
                        let isNeutral = (unit.id == "storage.b" || unit.id == "storage.B")
                        let entry = Self.makeEntry(
                            category: category,
                            intrinsicStorageMode: isNeutral ? nil : .siDecimal,
                            unit: unit,
                            categoryPriority: categoryPriority,
                            unitIndex: unitIndex
                        )
                        builtEntries.append(entry)
                    }

                    let iecUnits = category.units(mode: .binaryIEC)
                    for (offset, unit) in iecUnits.enumerated() {
                        if unit.id == "storage.b" || unit.id == "storage.B" {
                            continue
                        }
                        let entry = Self.makeEntry(
                            category: category,
                            intrinsicStorageMode: .binaryIEC,
                            unit: unit,
                            categoryPriority: categoryPriority,
                            unitIndex: siUnits.count + offset
                        )
                        builtEntries.append(entry)
                    }
                } else {
                    let units = category.units()
                    for (unitIndex, unit) in units.enumerated() {
                        let entry = Self.makeEntry(
                            category: category,
                            intrinsicStorageMode: nil,
                            unit: unit,
                            categoryPriority: categoryPriority,
                            unitIndex: unitIndex
                        )
                        builtEntries.append(entry)
                        if unit.id == "length.ft" {
                            feetEntry = entry
                        }
                    }
                }
            }

            for entry in builtEntries {
                exactSymbolMap[entry.normalizedSymbol, default: []].append(entry)

                for alias in entry.exactCaseSensitiveAliases {
                    exactAliasMap[alias, default: []].append(entry)
                }

                for alias in entry.primaryAliasesLowercased {
                    primaryLowerMap[alias, default: []].append(entry)
                }

                for alias in entry.secondaryAliasesLowercased {
                    secondaryLowerMap[alias, default: []].append(entry)
                }
            }

            self.entries = builtEntries
            self.lengthFeetEntry = feetEntry
            self.byExactSymbol = exactSymbolMap
            self.byExactAlias = exactAliasMap
            self.byPrimaryLowercased = primaryLowerMap
            self.bySecondaryLowercased = secondaryLowerMap
        }

        func matchUnitToken(_ rawToken: String) -> [UnitCandidate] {
            let normalizedCaseSensitive = UnitQueryParser.normalizeUnitTokenPreservingCase(rawToken)
            guard !normalizedCaseSensitive.isEmpty else {
                return []
            }
            let normalizedLower = normalizedCaseSensitive.lowercased()

            var bestByKey: [String: UnitCandidate] = [:]

            func record(_ entries: [IndexedUnit]?, tier: MatchTier, applyConflictGuard: Bool) {
                guard let entries else { return }
                for entry in entries {
                    if applyConflictGuard,
                       Self.hasConflictingMixedCaseSymbol(
                           token: normalizedCaseSensitive,
                           candidate: entry
                       ) {
                        continue
                    }
                    let key = "\(entry.category.rawValue)::\(entry.unit.id)"
                    if let existing = bestByKey[key] {
                        if tier.rawValue > existing.tier.rawValue {
                            bestByKey[key] = UnitCandidate(entry: entry, tier: tier)
                        }
                    } else {
                        bestByKey[key] = UnitCandidate(entry: entry, tier: tier)
                    }
                }
            }

            record(byExactSymbol[normalizedCaseSensitive], tier: .exactSymbolCaseSensitive, applyConflictGuard: false)
            record(byExactAlias[normalizedCaseSensitive], tier: .exactAliasCaseSensitive, applyConflictGuard: false)
            record(byPrimaryLowercased[normalizedLower], tier: .primaryCaseInsensitive, applyConflictGuard: true)
            record(bySecondaryLowercased[normalizedLower], tier: .secondaryCaseInsensitive, applyConflictGuard: true)

            return Array(bestByKey.values)
        }

        private static let siMilliMegaPicoPetaUnitIDs: Set<String> = [
            "length.mm",
            "weight.mg",
            "storage.mb_si",
            "storage.pb_si",
            "storage.mib_iec",
            "storage.pib_iec",
            "area.mm2",
            "volume.ml",
            "time.ms",
            "rate.mbps",
            "rate.MBps",
            "pressure.mpa",
            "pressure.mbar",
            "energy.mj",
            "power.mw_milli",
            "power.mw_mega",
            "freq.mhz",
            "typo.mm"
        ]

        private static func hasConflictingMixedCaseSymbol(
            token: String,
            candidate: IndexedUnit
        ) -> Bool {
            let tokenLower = token.lowercased()
            let tokenIsMixedCase = isMixedCaseASCII(token)

            // Guard mixed-case compact "/sec" data-transfer aliases (e.g. "Mb/sec", "KB/sec", "TB/sec")
            // where lowercase "b/" denotes bits and uppercase "B/" denotes bytes.
            if tokenIsMixedCase,
               candidate.category == .dataTransfer,
               tokenLower.hasSuffix("/sec") {
                let isByteRateUnit = candidate.unit.id == "rate.Bps"
                    || candidate.unit.id == "rate.KBps"
                    || candidate.unit.id == "rate.MBps"
                    || candidate.unit.id == "rate.GBps"
                let isBitRateUnit = candidate.unit.id == "rate.bps"
                    || candidate.unit.id == "rate.kbps"
                    || candidate.unit.id == "rate.mbps"
                    || candidate.unit.id == "rate.gbps"
                    || candidate.unit.id == "rate.tbps"

                if isByteRateUnit && token.contains("b/") {
                    return true
                }
                if isBitRateUnit && token.contains("B/") {
                    return true
                }
            }

            guard tokenLower == candidate.symbolLowercased else {
                return false
            }

            let symbol = candidate.normalizedSymbol
            guard token.count == symbol.count else {
                return false
            }

            let symbolIsMixedCase = isMixedCaseASCII(symbol)

            // Guard mixed-case tokens (e.g. "Mb", "mHz", "mJ", "mPa", "Mw", "pB") as well as
            // uppercase SI-prefix inversion against 2-character mixed-case symbols (e.g. "ML" vs "mL", "MW" vs "mW").
            let isUppercasePrefixInversion = !tokenIsMixedCase
                && symbolIsMixedCase
                && token.count == 2
                && containsASCIIUppercase(token)

            guard tokenIsMixedCase || isUppercasePrefixInversion else {
                return false
            }

            // 1. Bit vs Byte conflict ('b' vs 'B') for digital storage & data transfer units.
            if tokenIsMixedCase,
               candidate.category == .digitalStorage || candidate.category == .dataTransfer {
                for (tokenChar, symbolChar) in zip(token, symbol) {
                    if (tokenChar == "b" && symbolChar == "B")
                        || (tokenChar == "B" && symbolChar == "b") {
                        return true
                    }
                }
            }

            // 2. Milli ('m') vs Mega ('M') or Pico ('p') vs Peta ('P') SI-prefix conflict.
            if siMilliMegaPicoPetaUnitIDs.contains(candidate.unit.id),
               let tokenFirst = token.first,
               let symbolFirst = symbol.first {
                if (tokenFirst == "m" && symbolFirst == "M")
                    || (tokenFirst == "M" && symbolFirst == "m")
                    || (tokenFirst == "p" && symbolFirst == "P")
                    || (tokenFirst == "P" && symbolFirst == "p") {
                    return true
                }
            }

            return false
        }

        private static func isMixedCaseASCII(_ text: String) -> Bool {
            var hasUpper = false
            var hasLower = false
            for scalar in text.unicodeScalars {
                if scalar.value >= 65 && scalar.value <= 90 {
                    hasUpper = true
                } else if scalar.value >= 97 && scalar.value <= 122 {
                    hasLower = true
                }
                if hasUpper && hasLower {
                    return true
                }
            }
            return false
        }

        private static func containsASCIIUppercase(_ text: String) -> Bool {
            text.unicodeScalars.contains { $0.value >= 65 && $0.value <= 90 }
        }

        private static func makeEntry(
            category: ConversionCategory,
            intrinsicStorageMode: DigitalStorageMode?,
            unit: NamedDimension,
            categoryPriority: Int,
            unitIndex: Int
        ) -> IndexedUnit {
            let normalizedSymbol = UnitQueryParser.normalizeUnitTokenPreservingCase(unit.symbol)
            let symbolLower = normalizedSymbol.lowercased()

            var exactAliases: Set<String> = []
            var primaryAliases: Set<String> = [symbolLower]
            var searchAliasesSet: Set<String> = [symbolLower]

            for alias in unit.aliases {
                let normalizedAlias = UnitQueryParser.normalizeUnitTokenPreservingCase(alias)
                guard !normalizedAlias.isEmpty else { continue }
                exactAliases.insert(normalizedAlias)
                let lowerAlias = normalizedAlias.lowercased()
                primaryAliases.insert(lowerAlias)
                searchAliasesSet.insert(lowerAlias)
            }

            for exactExtra in extraCaseSensitiveAliases(for: unit.id) {
                let normalizedExtra = UnitQueryParser.normalizeUnitTokenPreservingCase(exactExtra)
                guard !normalizedExtra.isEmpty else { continue }
                exactAliases.insert(normalizedExtra)
            }

            let extras = extraPrimaryAliases(for: unit.id)
            for extra in extras {
                let lowerExtra = UnitQueryParser.normalizeUnitTokenPreservingCase(extra).lowercased()
                primaryAliases.insert(lowerExtra)
                searchAliasesSet.insert(lowerExtra)
            }

            let secondaryAliases = Set(extraSecondaryAliases(for: unit.id).map { $0.lowercased() })

            let nameLower = UnitQueryParser.normalizeCommonUnicodeAndSpaces(unit.name).lowercased()
            let nameWords = nameLower
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            let categoryNameLower = category.rawValue.lowercased()

            return IndexedUnit(
                category: category,
                intrinsicStorageMode: intrinsicStorageMode,
                unit: unit,
                categoryPriority: categoryPriority,
                unitIndex: unitIndex,
                normalizedSymbol: normalizedSymbol,
                symbolLowercased: symbolLower,
                exactCaseSensitiveAliases: exactAliases,
                primaryAliasesLowercased: primaryAliases,
                secondaryAliasesLowercased: secondaryAliases,
                searchAliasesLowercased: searchAliasesSet.sorted(),
                nameLowercased: nameLower,
                nameWordsLowercased: nameWords,
                categoryNameLowercased: categoryNameLower
            )
        }

        private static func extraCaseSensitiveAliases(for unitId: String) -> [String] {
            switch unitId {
            case "rate.Bps":
                return ["Bps", "B/sec"]
            case "rate.bps":
                return ["b/sec"]
            case "rate.KBps":
                return ["KBps", "KB/sec"]
            case "rate.MBps":
                return ["MBps", "MB/sec"]
            case "rate.GBps":
                return ["GBps", "GB/sec"]
            case "rate.kbps":
                return ["Kb/s", "Kbit/s", "Kb/sec"]
            case "rate.mbps":
                return ["Mb/s", "Mbit/s", "Mb/sec"]
            case "rate.gbps":
                return ["Gb/s", "Gbit/s", "Gb/sec"]
            case "rate.tbps":
                return ["Tb/s", "Tbit/s", "Tb/sec"]
            default:
                return []
            }
        }

        private static func extraPrimaryAliases(for unitId: String) -> [String] {
            switch unitId {
            case "temp.c":
                return ["deg c", "degc", "degree c", "degrees c", "degrees celsius"]
            case "temp.f":
                return ["deg f", "degf", "degree f", "degrees f", "degrees fahrenheit"]
            case "temp.r":
                return ["deg r", "degr", "degree r", "degrees r", "degrees rankine"]
            case "area.mm2":
                return ["square millimetre", "square millimetres"]
            case "area.cm2":
                return ["square centimetre", "square centimetres"]
            case "area.m2":
                return ["square metre", "square metres"]
            case "area.km2":
                return ["square kilometre", "square kilometres"]
            case "volume.m3":
                return ["cu m", "cubic metre", "cubic metres"]
            case "speed.ms":
                return ["m/sec"]
            case "speed.kmh":
                return ["km/hr", "kmph"]
            case "speed.mph":
                return ["mi/hr"]
            case "speed.fts":
                return ["ft/sec"]
            case "rate.KBps":
                return ["kbyte/s", "kb/sec"]
            case "rate.MBps":
                return ["mbyte/s", "mb/sec"]
            case "rate.GBps":
                return ["gbyte/s", "gb/sec"]
            default:
                return []
            }
        }

        private static func extraSecondaryAliases(for unitId: String) -> [String] {
            switch unitId {
            case "time.min":
                // Lower priority than length.m ("m") so single-unit "5 m" defaults to Meters,
                // while pair-based resolution handles "5 m to s" and "90 m to hr" as Time.
                return ["m"]
            default:
                return []
            }
        }
    }
}
