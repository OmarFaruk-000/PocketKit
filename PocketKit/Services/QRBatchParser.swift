//
//  QRBatchParser.swift
//  PocketKit
//

import Foundation

/// Pure, deterministic RFC-4180 CSV & line-by-line batch input parser with full
/// Unicode / Bengali (`বাংলা`) grapheme safety and case-insensitive macOS filename deduplication.
struct QRBatchParser: Sendable {
    /// Maximum UTF-8 byte capacity for a Version 40 (Low EC) binary QR symbol.
    nonisolated static let maxQRPayloadUTF8Bytes: Int = 2953

    /// Maximum extended grapheme cluster count (`Character`) for sanitized base filenames.
    nonisolated static let maxFilenameCharacters: Int = 60

    private nonisolated static let payloadHeaderNames: Set<String> = [
        "payload", "url", "text", "content", "data", "link", "qr",
        "website", "site", "uri", "value"
    ]

    private nonisolated static let filenameHeaderNames: Set<String> = [
        "filename", "file", "name", "slug", "id"
    ]

    private nonisolated static let captionHeaderNames: Set<String> = [
        "caption", "label", "title"
    ]

    private nonisolated static let forbiddenFilenameCharacters: Set<Character> = [
        "/", ":", "\\", "*", "?", "\"", "<", ">", "|", "\n", "\r", "\t", "\u{2028}", "\u{2029}"
    ]

    private nonisolated static let knownExportExtensions: Set<String> = [
        "png", "svg", "pdf"
    ]

    nonisolated init() {}

    // MARK: - Public Entry Point

    /// Parses raw user text or file contents as either RFC-4180 CSV (with or without headers)
    /// or line-by-line payloads, validating UTF-8 byte capacity and producing sanitized,
    /// case-insensitively deduplicated macOS base filenames.
    nonisolated static func parse(
        _ rawInput: String,
        maxPayloadUTF8Bytes: Int = QRBatchParser.maxQRPayloadUTF8Bytes,
        mode: QRBatchInputMode = .auto
    ) -> QRBatchParseResult {
        let effectiveMaxBytes = max(1, maxPayloadUTF8Bytes)
        let normalized = normalizeInput(rawInput)
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .empty
        }

        if mode == .lineByLine {
            return buildLineByLineResult(
                normalizedInput: normalized,
                maxPayloadUTF8Bytes: effectiveMaxBytes
            )
        }

        var csvRecords = tokenizeCSVRecords(normalized)
        while let last = csvRecords.last, last.isCompletelyBlankLine {
            csvRecords.removeLast()
        }

        guard !csvRecords.isEmpty else {
            return .empty
        }

        let headerMapping = detectHeaderMapping(in: csvRecords)
        let isCSVMode: Bool
        switch mode {
        case .csv:
            isCSVMode = true
        case .auto:
            isCSVMode = shouldUseCSVMode(records: csvRecords, headerMapping: headerMapping)
        case .lineByLine:
            isCSVMode = false
        }

        if isCSVMode {
            return buildCSVResult(
                records: csvRecords,
                headerMapping: headerMapping,
                maxPayloadUTF8Bytes: effectiveMaxBytes
            )
        } else {
            return buildLineByLineResult(
                normalizedInput: normalized,
                maxPayloadUTF8Bytes: effectiveMaxBytes
            )
        }
    }

    // MARK: - Grapheme-Safe Filename Sanitizer & Slug Generator

    /// Sanitizes an arbitrary user filename into a safe macOS APFS base filename (without extension),
    /// clamping strictly on Swift `Character` (grapheme cluster) boundaries so multi-scalar
    /// Bengali (`বাংলা`) and Unicode sequences are never split mid-grapheme.
    nonisolated static func sanitizeFilename(
        _ raw: String,
        maxCharacters: Int = QRBatchParser.maxFilenameCharacters
    ) -> String {
        var working = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return "" }

        // Strip a redundant trailing .png / .svg / .pdf extension if a non-dot stem precedes it
        working = stripKnownExportExtensionIfPresent(working)

        var replaced = ""
        replaced.reserveCapacity(working.count)

        for ch in working {
            if isForbiddenFilenameCharacter(ch) {
                replaced.append("-")
            } else if ch.isWhitespace {
                replaced.append(" ")
            } else {
                replaced.append(ch)
            }
        }

        let collapsed = collapseSpacesAndHyphens(in: replaced)
        let trimmed = trimDotsHyphensAndSpaces(collapsed)
        guard !trimmed.isEmpty else { return "" }

        let limit = max(1, maxCharacters)
        if trimmed.count <= limit {
            return trimmed
        }

        let clamped = String(trimmed.prefix(limit))
        return trimDotsHyphensAndSpaces(clamped)
    }

    /// Derives a clean, readable base filename slug from a QR payload when no explicit
    /// filename was supplied (or when explicit filename sanitization yields empty),
    /// falling back deterministically to `qr-001`, `qr-002`, etc.
    nonisolated static func deriveSlug(
        from payload: String,
        fallbackIndex: Int,
        maxCharacters: Int = QRBatchParser.maxFilenameCharacters
    ) -> String {
        var candidate = payload.trimmingCharacters(in: .whitespacesAndNewlines)

        let strippedPrefixes = ["https://", "http://", "mailto:", "tel:", "sms:"]
        for prefix in strippedPrefixes {
            if candidate.count > prefix.count,
               candidate.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame {
                candidate = String(candidate.dropFirst(prefix.count))
                break
            }
        }

        if candidate.count > 4,
           candidate.prefix(4).caseInsensitiveCompare("www.") == .orderedSame {
            candidate = String(candidate.dropFirst(4))
        }

        // Extract Wi-Fi SSID for cleaner naming when encoding `WIFI:...` strings
        if candidate.count >= 5,
           candidate.prefix(5).caseInsensitiveCompare("WIFI:") == .orderedSame,
           let ssidSlug = extractWiFiSSIDForSlug(from: candidate) {
            candidate = "wifi-\(ssidSlug)"
        }

        let urlSeparators: Set<Character> = ["/", "?", "&", "=", "#", ";", ",", "."]
        var slugified = ""
        slugified.reserveCapacity(min(candidate.count, maxCharacters * 2))

        for ch in candidate {
            if urlSeparators.contains(ch) || ch.isWhitespace {
                slugified.append("-")
            } else {
                slugified.append(ch)
            }
        }

        let sanitized = sanitizeFilename(slugified, maxCharacters: maxCharacters)
        if !sanitized.isEmpty {
            return sanitized
        }

        return String(format: "qr-%03d", locale: Locale(identifier: "en_US_POSIX"), max(1, fallbackIndex))
    }

    /// Resolves a list of base filenames using case-insensitive tracking (`lowercased()`)
    /// so APFS case-insensitive collisions (`Promo`, `promo`, `promo`) deterministically
    /// resolve to `Promo`, `promo-2`, `promo-3`.
    nonisolated static func deduplicateFilenames(_ baseNames: [String]) -> [String] {
        var deduplicator = FilenameDeduplicator()
        return baseNames.map { deduplicator.resolve($0) }
    }

    // MARK: - Internal UTF-8 BOM & Newline Normalization

    private nonisolated static func normalizeInput(_ raw: String) -> String {
        var scalars = raw.unicodeScalars
        if scalars.first == UnicodeScalar(0xFEFF) {
            scalars.removeFirst()
        }
        let withoutBOM = String(scalars)
        return withoutBOM
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    // MARK: - Internal RFC-4180 Tokenizer

    private struct CSVField: Sendable {
        let value: String
        let wasQuoted: Bool
        let hadLeadingWhitespace: Bool
    }

    private struct CSVRecord: Sendable {
        let startLineNumber: Int
        let rawText: String
        let fields: [CSVField]

        nonisolated var hasQuotedField: Bool {
            fields.contains { $0.wasQuoted }
        }

        nonisolated var isCompletelyBlankLine: Bool {
            !hasQuotedField
                && fields.count == 1
                && rawText.trimmingCharacters(in: CharacterSet(charactersIn: " \t")).isEmpty
        }
    }

    private nonisolated static func tokenizeCSVRecords(_ normalized: String) -> [CSVRecord] {
        var records: [CSVRecord] = []
        let chars = Array(normalized)
        let count = chars.count
        var index = 0
        var currentLine = 1

        while index < count {
            let recordStartLine = currentLine
            let recordStartOffset = index
            var fields: [CSVField] = []

            var parsingRecord = true
            while parsingRecord {
                // Buffer optional horizontal spaces before checking for an opening quote
                var leadingHorizontalSpaces = ""
                while index < count && (chars[index] == " " || chars[index] == "\t") {
                    leadingHorizontalSpaces.append(chars[index])
                    index += 1
                }

                if index < count && chars[index] == "\"" {
                    // RFC-4180 quoted field
                    index += 1 // consume opening quote
                    var fieldText = ""
                    var inQuotes = true

                    while index < count && inQuotes {
                        let ch = chars[index]
                        if ch == "\"" {
                            if index + 1 < count && chars[index + 1] == "\"" {
                                fieldText.append("\"")
                                index += 2
                            } else {
                                inQuotes = false
                                index += 1
                            }
                        } else {
                            if ch == "\n" {
                                currentLine += 1
                            }
                            fieldText.append(ch)
                            index += 1
                        }
                    }

                    // Consume optional horizontal whitespace after closing quote up to `,` or `\n`
                    while index < count && chars[index] != "," && chars[index] != "\n" {
                        let trailing = chars[index]
                        if trailing != " " && trailing != "\t" {
                            fieldText.append(trailing)
                        }
                        index += 1
                    }

                    fields.append(
                        CSVField(
                            value: fieldText,
                            wasQuoted: true,
                            hadLeadingWhitespace: false
                        )
                    )

                    if index < count && chars[index] == "," {
                        index += 1
                    } else if index < count && chars[index] == "\n" {
                        let rawSlice = String(chars[recordStartOffset..<index])
                        index += 1
                        currentLine += 1
                        records.append(
                            CSVRecord(
                                startLineNumber: recordStartLine,
                                rawText: rawSlice,
                                fields: fields
                            )
                        )
                        parsingRecord = false
                    } else {
                        let rawSlice = String(chars[recordStartOffset..<index])
                        records.append(
                            CSVRecord(
                                startLineNumber: recordStartLine,
                                rawText: rawSlice,
                                fields: fields
                            )
                        )
                        parsingRecord = false
                    }
                } else {
                    // Unquoted field
                    var fieldText = leadingHorizontalSpaces
                    while index < count && chars[index] != "," && chars[index] != "\n" {
                        fieldText.append(chars[index])
                        index += 1
                    }

                    let trimmedUnquoted = trimHorizontalSpaces(fieldText)
                    fields.append(
                        CSVField(
                            value: trimmedUnquoted,
                            wasQuoted: false,
                            hadLeadingWhitespace: !leadingHorizontalSpaces.isEmpty
                        )
                    )

                    if index < count && chars[index] == "," {
                        index += 1
                    } else if index < count && chars[index] == "\n" {
                        let rawSlice = String(chars[recordStartOffset..<index])
                        index += 1
                        currentLine += 1
                        records.append(
                            CSVRecord(
                                startLineNumber: recordStartLine,
                                rawText: rawSlice,
                                fields: fields
                            )
                        )
                        parsingRecord = false
                    } else {
                        let rawSlice = String(chars[recordStartOffset..<index])
                        records.append(
                            CSVRecord(
                                startLineNumber: recordStartLine,
                                rawText: rawSlice,
                                fields: fields
                            )
                        )
                        parsingRecord = false
                    }
                }
            }
        }

        return records
    }

    // MARK: - Internal Header & Mode Detection

    private struct CSVHeaderMapping: Sendable {
        let headerRecordIndex: Int
        let columnCount: Int
        let payloadColumn: Int
        let filenameColumn: Int?
        let captionColumn: Int?
    }

    private nonisolated static func detectHeaderMapping(in records: [CSVRecord]) -> CSVHeaderMapping? {
        guard let firstIndex = records.firstIndex(where: { !$0.isCompletelyBlankLine }) else {
            return nil
        }

        let firstRecord = records[firstIndex]
        let normalizedTokens = firstRecord.fields.map {
            $0.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }

        // Reject if any cell contains a URI scheme separator (`://`)
        guard !normalizedTokens.contains(where: { $0.contains("://") }) else {
            return nil
        }

        guard let payloadCol = normalizedTokens.firstIndex(where: { payloadHeaderNames.contains($0) }) else {
            return nil
        }

        let filenameCol = normalizedTokens.firstIndex(where: { filenameHeaderNames.contains($0) })
        let captionCol = normalizedTokens.firstIndex(where: { captionHeaderNames.contains($0) })

        let allKnownHeaders = payloadHeaderNames
            .union(filenameHeaderNames)
            .union(captionHeaderNames)
        let recognizedCount = normalizedTokens.filter { allKnownHeaders.contains($0) }.count

        let hasFollowingDataRow = (firstIndex + 1 < records.count)
            && records[(firstIndex + 1)...].contains { !$0.isCompletelyBlankLine }

        if firstRecord.fields.count == 1 {
            // Single-column header (`url`, `payload`, etc.) requires at least one non-blank data row below
            guard hasFollowingDataRow else { return nil }
        } else {
            // Multi-column header either matches 2+ known header names or sits above data rows
            let allPlausibleColumnNames = normalizedTokens.allSatisfy { token in
                token.count <= 32 && !token.contains("/") && !token.contains("@")
            }
            guard allPlausibleColumnNames && (recognizedCount >= 2 || hasFollowingDataRow) else {
                return nil
            }
        }

        return CSVHeaderMapping(
            headerRecordIndex: firstIndex,
            columnCount: firstRecord.fields.count,
            payloadColumn: payloadCol,
            filenameColumn: filenameCol,
            captionColumn: captionCol
        )
    }

    private nonisolated static func shouldUseCSVMode(
        records: [CSVRecord],
        headerMapping: CSVHeaderMapping?
    ) -> Bool {
        if headerMapping != nil {
            return true
        }

        let nonBlank = records.filter { !$0.isCompletelyBlankLine }
        guard !nonBlank.isEmpty else { return false }

        // Explicit RFC-4180 quotes unambiguously indicate CSV formatting
        if nonBlank.contains(where: { $0.hasQuotedField }) {
            return true
        }

        // Headerless unquoted CSV: every non-blank row must have 2+ comma-separated columns
        guard nonBlank.allSatisfy({ $0.fields.count >= 2 }) else {
            return false
        }

        // Column-count consistency: single-row unquoted CSV is restricted to 2...3 columns
        // (payload, filename[, caption]); multi-row input already guarantees >= 2 columns per row
        if nonBlank.count == 1, !(2...3).contains(nonBlank[0].fields.count) {
            return false
        }

        for record in nonBlank {
            let trimmedRaw = record.rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            let firstField = record.fields[0].value
            let secondField = record.fields[1]

            // Guard against trailing-comma plain text (`Hello,`) in 2-column unquoted input
            if record.fields.count == 2 && secondField.value.isEmpty {
                return false
            }

            // Guard against query-string commas split across unquoted headerless columns
            if firstField.contains("?") {
                return false
            }

            // Guard against unquoted `mailto:` multi-recipient lists (e.g. `mailto:a@b.com,c@d.com`)
            if trimmedRaw.count >= 7,
               trimmedRaw.prefix(7).caseInsensitiveCompare("mailto:") == .orderedSame,
               secondField.value.contains("@") {
                return false
            }

            // Guard against comma-bearing URI/payload schemes (`geo:`, `WIFI:`, `MECARD:`)
            if trimmedRaw.count >= 4,
               trimmedRaw.prefix(4).caseInsensitiveCompare("geo:") == .orderedSame {
                return false
            }
            if trimmedRaw.count >= 5,
               trimmedRaw.prefix(5).caseInsensitiveCompare("WIFI:") == .orderedSame {
                let firstEndsWithSemicolon = firstField.hasSuffix(";")
                let secondHasWiFiDelimiters = secondField.value.contains(";") || secondField.value.contains(":")
                guard firstEndsWithSemicolon && !secondHasWiFiDelimiters else {
                    return false
                }
            }
            if trimmedRaw.count >= 7,
               trimmedRaw.prefix(7).caseInsensitiveCompare("MECARD:") == .orderedSame {
                let firstEndsWithSemicolon = firstField.hasSuffix(";")
                let secondHasCardDelimiters = secondField.value.contains(";") || secondField.value.contains(":")
                guard firstEndsWithSemicolon && !secondHasCardDelimiters else {
                    return false
                }
            }

            // Require the 2nd column to look like a plausible filename/slug rather than prose or coordinates
            guard isPlausibleUnquotedFilenameColumn(secondField) else {
                return false
            }
        }

        return true
    }

    private nonisolated static func isPlausibleUnquotedFilenameColumn(_ field: CSVField) -> Bool {
        guard !field.hadLeadingWhitespace else { return false }
        if let first = field.value.first, first.isWhitespace {
            return false
        }
        guard field.value.count <= 64 else { return false }
        guard !isPurelyNumericOrCoordinate(field.value) else { return false }
        return true
    }

    private nonisolated static func isPurelyNumericOrCoordinate(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        var index = value.startIndex
        if value[index] == "-" {
            index = value.index(after: index)
            guard index < value.endIndex else { return false }
        }

        var integerDigits = 0
        while index < value.endIndex, value[index].isASCII, value[index].isNumber {
            integerDigits += 1
            index = value.index(after: index)
        }
        guard integerDigits > 0 else { return false }

        if index == value.endIndex {
            return true
        }

        guard value[index] == "." else { return false }
        index = value.index(after: index)

        var fractionalDigits = 0
        while index < value.endIndex, value[index].isASCII, value[index].isNumber {
            fractionalDigits += 1
            index = value.index(after: index)
        }
        return fractionalDigits > 0 && index == value.endIndex
    }

    // MARK: - Internal CSV & Line-by-Line Result Builders

    private nonisolated static func formattedByteCapacity(_ byteLimit: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: byteLimit)) ?? "\(byteLimit)"
    }

    private nonisolated static func buildCSVResult(
        records: [CSVRecord],
        headerMapping: CSVHeaderMapping?,
        maxPayloadUTF8Bytes: Int
    ) -> QRBatchParseResult {
        var items: [QRBatchItem] = []
        var skippedRows: [QRBatchSkippedRow] = []
        var deduplicator = FilenameDeduplicator()
        let formattedLimit = formattedByteCapacity(maxPayloadUTF8Bytes)

        let startIndex = headerMapping != nil ? (headerMapping!.headerRecordIndex + 1) : 0
        var maxObservedColumns = headerMapping?.columnCount ?? 1

        for recordIndex in startIndex..<records.count {
            let record = records[recordIndex]
            maxObservedColumns = max(maxObservedColumns, record.fields.count)

            if record.isCompletelyBlankLine {
                skippedRows.append(
                    QRBatchSkippedRow(
                        rowNumber: record.startLineNumber,
                        rawPreview: "(blank row)",
                        reason: "Empty QR payload"
                    )
                )
                continue
            }

            let payloadCol = headerMapping?.payloadColumn ?? 0
            let filenameCol: Int? = if let headerMapping {
                headerMapping.filenameColumn
            } else {
                record.fields.count > 1 ? 1 : nil
            }
            let captionCol: Int? = if let headerMapping {
                headerMapping.captionColumn
            } else {
                record.fields.count > 2 ? 2 : nil
            }

            let payload = payloadCol < record.fields.count ? record.fields[payloadCol].value : ""
            if payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                skippedRows.append(
                    QRBatchSkippedRow(
                        rowNumber: record.startLineNumber,
                        rawPreview: makeRawPreview(record.rawText),
                        reason: "Empty QR payload"
                    )
                )
                continue
            }

            if payload.utf8.count > maxPayloadUTF8Bytes {
                skippedRows.append(
                    QRBatchSkippedRow(
                        rowNumber: record.startLineNumber,
                        rawPreview: makeRawPreview(payload),
                        reason: "Payload exceeds QR maximum capacity (\(formattedLimit) UTF-8 bytes)"
                    )
                )
                continue
            }

            let rawFilename: String? = if let filenameCol, filenameCol < record.fields.count {
                record.fields[filenameCol].value
            } else {
                nil
            }

            let rawCaption: String? = if let captionCol, captionCol < record.fields.count {
                record.fields[captionCol].value
            } else {
                nil
            }

            let resolvedBaseName: String
            if let rawFilename {
                let sanitized = sanitizeFilename(rawFilename)
                if !sanitized.isEmpty {
                    resolvedBaseName = sanitized
                } else {
                    resolvedBaseName = deriveSlug(from: payload, fallbackIndex: items.count + 1)
                }
            } else {
                resolvedBaseName = deriveSlug(from: payload, fallbackIndex: items.count + 1)
            }

            let uniqueFilename = deduplicator.resolve(resolvedBaseName)
            let normalizedCaption = normalizeCaption(rawCaption)

            items.append(
                QRBatchItem(
                    rowNumber: record.startLineNumber,
                    payload: payload,
                    sanitizedFilename: uniqueFilename,
                    caption: normalizedCaption
                )
            )
        }

        let formatLabel = "CSV (\(maxObservedColumns) column\(maxObservedColumns == 1 ? "" : "s"))"
        return QRBatchParseResult(
            items: items,
            skippedRows: skippedRows,
            detectedFormatDescription: formatLabel
        )
    }

    private nonisolated static func buildLineByLineResult(
        normalizedInput: String,
        maxPayloadUTF8Bytes: Int
    ) -> QRBatchParseResult {
        var rawLines = normalizedInput.components(separatedBy: "\n")
        while let last = rawLines.last,
              last.trimmingCharacters(in: CharacterSet(charactersIn: " \t")).isEmpty {
            rawLines.removeLast()
        }

        var items: [QRBatchItem] = []
        var skippedRows: [QRBatchSkippedRow] = []
        var deduplicator = FilenameDeduplicator()
        let formattedLimit = formattedByteCapacity(maxPayloadUTF8Bytes)

        for (zeroBasedIndex, rawLine) in rawLines.enumerated() {
            let rowNumber = zeroBasedIndex + 1
            let payload = trimHorizontalSpaces(rawLine)

            if payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                skippedRows.append(
                    QRBatchSkippedRow(
                        rowNumber: rowNumber,
                        rawPreview: "(blank row)",
                        reason: "Empty QR payload"
                    )
                )
                continue
            }

            if payload.utf8.count > maxPayloadUTF8Bytes {
                skippedRows.append(
                    QRBatchSkippedRow(
                        rowNumber: rowNumber,
                        rawPreview: makeRawPreview(payload),
                        reason: "Payload exceeds QR maximum capacity (\(formattedLimit) UTF-8 bytes)"
                    )
                )
                continue
            }

            let baseSlug = deriveSlug(from: payload, fallbackIndex: items.count + 1)
            let uniqueFilename = deduplicator.resolve(baseSlug)

            items.append(
                QRBatchItem(
                    rowNumber: rowNumber,
                    payload: payload,
                    sanitizedFilename: uniqueFilename,
                    caption: nil
                )
            )
        }

        return QRBatchParseResult(
            items: items,
            skippedRows: skippedRows,
            detectedFormatDescription: "Line-by-Line"
        )
    }

    // MARK: - Internal Case-Insensitive Deduplicator & String Helpers

    private struct FilenameDeduplicator: Sendable {
        private var usedLowercasedNames: Set<String> = []
        private var nextSuffixByLowerBase: [String: Int] = [:]

        nonisolated mutating func resolve(_ baseName: String) -> String {
            let safeBase = baseName.isEmpty ? "qr-item" : baseName
            let lowerBase = safeBase.lowercased()

            if !usedLowercasedNames.contains(lowerBase) {
                usedLowercasedNames.insert(lowerBase)
                nextSuffixByLowerBase[lowerBase] = 2
                return safeBase
            }

            var suffix = nextSuffixByLowerBase[lowerBase] ?? 2
            while true {
                let candidate = "\(safeBase)-\(suffix)"
                let lowerCandidate = candidate.lowercased()
                suffix += 1
                if !usedLowercasedNames.contains(lowerCandidate) {
                    usedLowercasedNames.insert(lowerCandidate)
                    nextSuffixByLowerBase[lowerBase] = suffix
                    return candidate
                }
            }
        }
    }

    private nonisolated static func isForbiddenFilenameCharacter(_ ch: Character) -> Bool {
        if forbiddenFilenameCharacters.contains(ch) {
            return true
        }
        for scalar in ch.unicodeScalars {
            // Strip C0/C1 control codes while strictly preserving Unicode / Bengali ZWJ & ZWNJ (U+200C/U+200D)
            if scalar.value < 0x20 || (scalar.value >= 0x7F && scalar.value <= 0x9F) {
                return true
            }
        }
        return false
    }

    private nonisolated static func stripKnownExportExtensionIfPresent(_ name: String) -> String {
        guard let dotIndex = name.lastIndex(of: "."), dotIndex > name.startIndex else {
            return name
        }
        let stem = String(name[..<dotIndex])
        let trimmedStem = trimDotsHyphensAndSpaces(stem)
        guard !trimmedStem.isEmpty else {
            return name
        }
        let ext = String(name[name.index(after: dotIndex)...]).lowercased()
        if knownExportExtensions.contains(ext) {
            return stem
        }
        return name
    }

    private nonisolated static func collapseSpacesAndHyphens(in input: String) -> String {
        var output: [Character] = []
        output.reserveCapacity(input.count)

        for ch in input {
            if ch == "-" {
                // Replace any preceding space with a single hyphen and collapse `--`
                while output.last == " " {
                    output.removeLast()
                }
                if output.last != "-" {
                    output.append("-")
                }
            } else if ch == " " {
                // Ignore spaces immediately following a hyphen and collapse `  `
                if output.last != " " && output.last != "-" {
                    output.append(" ")
                }
            } else {
                output.append(ch)
            }
        }

        return String(output)
    }

    private nonisolated static func trimDotsHyphensAndSpaces(_ input: String) -> String {
        let shouldTrim: (Character) -> Bool = { ch in
            ch == "." || ch == "-" || ch.isWhitespace
        }

        var start = input.startIndex
        while start < input.endIndex && shouldTrim(input[start]) {
            start = input.index(after: start)
        }

        var end = input.endIndex
        while end > start {
            let prev = input.index(before: end)
            if shouldTrim(input[prev]) {
                end = prev
            } else {
                break
            }
        }

        return String(input[start..<end])
    }

    private nonisolated static func trimHorizontalSpaces(_ input: String) -> String {
        var start = input.startIndex
        while start < input.endIndex && (input[start] == " " || input[start] == "\t") {
            start = input.index(after: start)
        }

        var end = input.endIndex
        while end > start {
            let prev = input.index(before: end)
            if input[prev] == " " || input[prev] == "\t" {
                end = prev
            } else {
                break
            }
        }

        return String(input[start..<end])
    }

    private nonisolated static func normalizeCaption(_ rawCaption: String?) -> String? {
        guard let rawCaption else { return nil }
        let singleLine = rawCaption
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return singleLine.isEmpty ? nil : singleLine
    }

    private nonisolated static func makeRawPreview(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else { return "(blank row)" }
        if singleLine.count <= 48 {
            return singleLine
        }
        return "\(singleLine.prefix(45))…"
    }

    private nonisolated static func extractWiFiSSIDForSlug(from wifiString: String) -> String? {
        let body = String(wifiString.dropFirst(5))
        var index = body.startIndex

        while index < body.endIndex {
            if body[index] == ";" {
                index = body.index(after: index)
                continue
            }

            let keyStart = index
            var colonIndex: String.Index?
            while index < body.endIndex {
                let ch = body[index]
                if ch == ":" {
                    colonIndex = index
                    index = body.index(after: index)
                    break
                } else if ch == ";" {
                    index = body.index(after: index)
                    break
                }
                index = body.index(after: index)
            }

            guard let foundColon = colonIndex else { continue }
            let key = String(body[keyStart..<foundColon])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()

            var value = ""
            while index < body.endIndex {
                let ch = body[index]
                if ch == ";" {
                    index = body.index(after: index)
                    break
                }
                if ch == "\\" {
                    let next = body.index(after: index)
                    if next < body.endIndex {
                        let escaped = body[next]
                        if escaped == "\\" || escaped == ";" || escaped == ":" || escaped == "," || escaped == "\"" {
                            value.append(escaped)
                            index = body.index(after: next)
                            continue
                        }
                    }
                }
                value.append(ch)
                index = body.index(after: index)
            }

            if key == "S" {
                let ssid = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ssid.isEmpty {
                    return ssid
                }
            }
        }

        return nil
    }
}
