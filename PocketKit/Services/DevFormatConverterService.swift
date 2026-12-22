//
//  DevFormatConverterService.swift
//  PocketKit
//
//  Standalone, offline, zero-dependency bidirectional format converter
//  supporting JSON, YAML, CSV, XML, and Plist via the unified DevJSONValue AST.
//

import Foundation

// MARK: - Public Format & Configuration Types

nonisolated enum DevDataFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case json = "JSON"
    case yaml = "YAML"
    case csv = "CSV"
    case xml = "XML"
    case plist = "Plist"

    var id: String { rawValue }
}

nonisolated enum DevFormatConversionError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case parseFailed(format: DevDataFormat, reason: String)
    case unsupportedConversion(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Input is empty."
        case .parseFailed(let format, let reason):
            return "Failed to parse \(format.rawValue): \(reason)"
        case .unsupportedConversion(let reason):
            return "Unsupported conversion: \(reason)"
        }
    }
}

nonisolated struct DevFormatConverterOptions: Equatable, Sendable {
    var indentSpaces: Int
    var sortKeys: Bool
    var csvDelimiter: Character
    var csvIncludeHeader: Bool
    var xmlRootElementName: String
    var xmlArrayItemName: String

    init(
        indentSpaces: Int = 2,
        sortKeys: Bool = false,
        csvDelimiter: Character = ",",
        csvIncludeHeader: Bool = true,
        xmlRootElementName: String = "root",
        xmlArrayItemName: String = "item"
    ) {
        self.indentSpaces = indentSpaces
        self.sortKeys = sortKeys
        self.csvDelimiter = csvDelimiter
        self.csvIncludeHeader = csvIncludeHeader
        self.xmlRootElementName = xmlRootElementName
        self.xmlArrayItemName = xmlArrayItemName
    }
}

// MARK: - Bidirectional Format Converter Service

nonisolated final class DevFormatConverterService: Sendable {
    static let shared = DevFormatConverterService()

    private init() {}

    func convert(
        _ input: String,
        from source: DevDataFormat,
        to target: DevDataFormat,
        options: DevFormatConverterOptions = DevFormatConverterOptions()
    ) throws -> String {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DevFormatConversionError.emptyInput
        }
        let ast = try parse(input, format: source, options: options)
        return try serialize(ast, to: target, options: options)
    }

    func parse(
        _ input: String,
        format: DevDataFormat,
        options: DevFormatConverterOptions = DevFormatConverterOptions()
    ) throws -> DevJSONValue {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DevFormatConversionError.emptyInput
        }

        switch format {
        case .json:
            return try parseJSON(input)
        case .yaml:
            return try parseYAML(input)
        case .csv:
            return try parseCSV(input, options: options)
        case .xml:
            return try parseXML(input)
        case .plist:
            return try parsePlist(input)
        }
    }

    func serialize(
        _ value: DevJSONValue,
        to format: DevDataFormat,
        options: DevFormatConverterOptions = DevFormatConverterOptions()
    ) throws -> String {
        switch format {
        case .json:
            return serializeJSON(value, options: options)
        case .yaml:
            return serializeYAML(value, options: options)
        case .csv:
            return try serializeCSV(value, options: options)
        case .xml:
            return serializeXML(value, options: options)
        case .plist:
            return try serializePlist(value, options: options)
        }
    }

    // MARK: - 1. JSON

    private func parseJSON(_ input: String) throws -> DevJSONValue {
        do {
            return try DeveloperToolService.shared.parseJSONValue(input)
        } catch let syntaxError as JSONSyntaxError {
            throw DevFormatConversionError.parseFailed(format: .json, reason: syntaxError.description)
        } catch {
            throw DevFormatConversionError.parseFailed(format: .json, reason: error.localizedDescription)
        }
    }

    private func serializeJSON(_ value: DevJSONValue, options: DevFormatConverterOptions) -> String {
        let indentStyle: JSONIndentStyle = options.indentSpaces >= 4 ? .fourSpaces : .twoSpaces
        let jsonOptions = JSONFormatOptions(indent: indentStyle, sortKeys: options.sortKeys)
        return DeveloperToolService.shared.serializeJSONValue(value, options: jsonOptions)
    }

    // MARK: - 2. YAML

    private func parseYAML(_ input: String) throws -> DevJSONValue {
        var parser = YAMLParser(input: input)
        return try parser.parseDocument()
    }

    private func serializeYAML(_ value: DevJSONValue, options: DevFormatConverterOptions) -> String {
        let indentUnit = String(repeating: " ", count: max(1, options.indentSpaces))
        var lines: [String] = []
        writeYAMLNode(value, prefixIndent: "", indentUnit: indentUnit, sortKeys: options.sortKeys, into: &lines)
        return lines.joined(separator: "\n")
    }

    private func writeYAMLNode(
        _ value: DevJSONValue,
        prefixIndent: String,
        indentUnit: String,
        sortKeys: Bool,
        into lines: inout [String]
    ) {
        switch value {
        case .object(let pairs):
            if pairs.isEmpty {
                lines.append("\(prefixIndent){}")
                return
            }
            let ordered = sortKeys ? pairs.sorted { $0.key < $1.key } : pairs
            for pair in ordered {
                let keyStr = formatYAMLKey(pair.key)
                if isInlineYAMLValue(pair.value) {
                    lines.append("\(prefixIndent)\(keyStr): \(formatInlineYAMLValue(pair.value))")
                } else {
                    lines.append("\(prefixIndent)\(keyStr):")
                    writeYAMLNode(
                        pair.value,
                        prefixIndent: prefixIndent + indentUnit,
                        indentUnit: indentUnit,
                        sortKeys: sortKeys,
                        into: &lines
                    )
                }
            }

        case .array(let items):
            if items.isEmpty {
                lines.append("\(prefixIndent)[]")
                return
            }
            for item in items {
                if isInlineYAMLValue(item) {
                    lines.append("\(prefixIndent)- \(formatInlineYAMLValue(item))")
                } else if case .object(let pairs) = item, !pairs.isEmpty {
                    let ordered = sortKeys ? pairs.sorted { $0.key < $1.key } : pairs
                    let first = ordered[0]
                    let firstKey = formatYAMLKey(first.key)
                    let alignedIndent = prefixIndent + "  "
                    if isInlineYAMLValue(first.value) {
                        lines.append("\(prefixIndent)- \(firstKey): \(formatInlineYAMLValue(first.value))")
                    } else {
                        lines.append("\(prefixIndent)- \(firstKey):")
                        writeYAMLNode(
                            first.value,
                            prefixIndent: alignedIndent + indentUnit,
                            indentUnit: indentUnit,
                            sortKeys: sortKeys,
                            into: &lines
                        )
                    }
                    for pair in ordered.dropFirst() {
                        let keyStr = formatYAMLKey(pair.key)
                        if isInlineYAMLValue(pair.value) {
                            lines.append("\(alignedIndent)\(keyStr): \(formatInlineYAMLValue(pair.value))")
                        } else {
                            lines.append("\(alignedIndent)\(keyStr):")
                            writeYAMLNode(
                                pair.value,
                                prefixIndent: alignedIndent + indentUnit,
                                indentUnit: indentUnit,
                                sortKeys: sortKeys,
                                into: &lines
                            )
                        }
                    }
                } else {
                    lines.append("\(prefixIndent)-")
                    writeYAMLNode(
                        item,
                        prefixIndent: prefixIndent + indentUnit,
                        indentUnit: indentUnit,
                        sortKeys: sortKeys,
                        into: &lines
                    )
                }
            }

        default:
            lines.append("\(prefixIndent)\(formatInlineYAMLValue(value))")
        }
    }

    private func isInlineYAMLValue(_ value: DevJSONValue) -> Bool {
        switch value {
        case .object(let pairs): return pairs.isEmpty
        case .array(let items): return items.isEmpty
        case .string, .number, .bool, .null: return true
        }
    }

    private func formatInlineYAMLValue(_ value: DevJSONValue) -> String {
        switch value {
        case .object: return "{}"
        case .array: return "[]"
        case .string(let s): return formatYAMLString(s)
        case .number(let n): return n
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        }
    }

    private func formatYAMLKey(_ key: String) -> String {
        if needsYAMLQuoting(key, isKey: true) {
            return quoteYAMLString(key)
        }
        return key
    }

    private func formatYAMLString(_ value: String) -> String {
        if needsYAMLQuoting(value, isKey: false) {
            return quoteYAMLString(value)
        }
        return value
    }

    private func needsYAMLQuoting(_ value: String, isKey: Bool) -> Bool {
        if value.isEmpty { return true }
        if value.first?.isWhitespace == true || value.last?.isWhitespace == true { return true }

        let lower = value.lowercased()
        let reservedWords: Set<String> = [
            "true", "false", "null", "~", "yes", "no", "on", "off", "y", "n", ".nan", ".inf", "-.inf", "+.inf"
        ]
        if reservedWords.contains(lower) { return true }
        if Self.isStrictNumericLexeme(value) || Double(value) != nil { return true }

        let leadingIndicators: Set<Character> = [
            "-", "?", ":", ",", "[", "]", "{", "}", "#", "&", "*", "!", "|", ">", "'", "\"", "%", "@", "`"
        ]
        if let first = value.first, leadingIndicators.contains(first) {
            return true
        }

        if value.contains(": ") || value.contains(" #") || value.hasSuffix(":") {
            return true
        }
        if isKey && (value.contains(":") || value.contains("#")) {
            return true
        }

        for scalar in value.unicodeScalars {
            if scalar.value < 0x20 || scalar == "\"" || scalar == "\\" {
                return true
            }
        }
        return false
    }

    private func quoteYAMLString(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out.append("\\\"")
            case 0x5C: out.append("\\\\")
            case 0x0A: out.append("\\n")
            case 0x0D: out.append("\\r")
            case 0x09: out.append("\\t")
            case 0x08: out.append("\\b")
            case 0x0C: out.append("\\f")
            case 0x00..<0x20:
                let hex = String(scalar.value, radix: 16, uppercase: false)
                out.append("\\u" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out.append("\"")
        return out
    }

    // MARK: - 3. CSV (RFC 4180)

    private struct CSVCell {
        let raw: String
        let wasQuoted: Bool
    }

    private func parseCSV(_ input: String, options: DevFormatConverterOptions) throws -> DevJSONValue {
        let rows = try parseCSVRows(input, delimiter: options.csvDelimiter)
        guard !rows.isEmpty else {
            throw DevFormatConversionError.emptyInput
        }

        if !options.csvIncludeHeader {
            let resultRows: [DevJSONValue] = rows.map { row in
                .array(row.map { inferCSVCellValue($0) })
            }
            return .array(resultRows)
        }

        let headerRow = rows[0]
        var headers: [String] = headerRow.enumerated().map { index, cell in
            let trimmed = cell.raw.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? "column_\(index + 1)" : trimmed
        }

        var objects: [DevJSONValue] = []
        for dataRow in rows.dropFirst() {
            if dataRow.count > headers.count {
                for extra in headers.count..<dataRow.count {
                    headers.append("column_\(extra + 1)")
                }
            }
            var pairs: [(key: String, value: DevJSONValue)] = []
            for colIndex in 0..<headers.count {
                let cell = colIndex < dataRow.count ? dataRow[colIndex] : CSVCell(raw: "", wasQuoted: false)
                pairs.append((key: headers[colIndex], value: inferCSVCellValue(cell)))
            }
            objects.append(.object(pairs))
        }
        return .array(objects)
    }

    private func parseCSVRows(_ input: String, delimiter: Character) throws -> [[CSVCell]] {
        var working = input
        if working.unicodeScalars.first == "\u{FEFF}" {
            working.unicodeScalars.removeFirst()
        }

        let chars = Array(working)
        let count = chars.count
        var i = 0
        var rows: [[CSVCell]] = []
        var currentRow: [CSVCell] = []

        func isLineBreak(_ ch: Character) -> Bool {
            ch == "\n" || ch == "\r" || ch == "\r\n"
        }

        while i < count {
            if chars[i] == "\"" {
                // Quoted field
                i += 1
                var field = ""
                var closed = false
                while i < count {
                    let ch = chars[i]
                    if ch == "\"" {
                        if i + 1 < count && chars[i + 1] == "\"" {
                            field.append("\"")
                            i += 2
                        } else {
                            closed = true
                            i += 1
                            break
                        }
                    } else {
                        field.append(ch)
                        i += 1
                    }
                }
                guard closed else {
                    throw DevFormatConversionError.parseFailed(format: .csv, reason: "Unterminated quoted field")
                }
                currentRow.append(CSVCell(raw: field, wasQuoted: true))

                // Allow optional spaces before delimiter/newline
                while i < count && chars[i] == " " && delimiter != " " {
                    i += 1
                }
                if i < count {
                    if chars[i] == delimiter {
                        i += 1
                        if i == count {
                            currentRow.append(CSVCell(raw: "", wasQuoted: false))
                        }
                    } else if isLineBreak(chars[i]) {
                        i += 1
                        rows.append(currentRow)
                        currentRow = []
                    } else {
                        throw DevFormatConversionError.parseFailed(
                            format: .csv,
                            reason: "Unexpected character '\(chars[i])' after closing quote"
                        )
                    }
                }
            } else {
                // Unquoted field
                var field = ""
                while i < count && chars[i] != delimiter && !isLineBreak(chars[i]) {
                    field.append(chars[i])
                    i += 1
                }
                currentRow.append(CSVCell(raw: field, wasQuoted: false))
                if i < count {
                    if chars[i] == delimiter {
                        i += 1
                        if i == count {
                            currentRow.append(CSVCell(raw: "", wasQuoted: false))
                        }
                    } else if isLineBreak(chars[i]) {
                        i += 1
                        rows.append(currentRow)
                        currentRow = []
                    }
                }
            }
        }

        if !currentRow.isEmpty {
            rows.append(currentRow)
        }

        // Drop a trailing empty row caused by final newline
        while let last = rows.last, last.count == 1, !last[0].wasQuoted, last[0].raw.isEmpty {
            rows.removeLast()
        }

        return rows
    }

    private func inferCSVCellValue(_ cell: CSVCell) -> DevJSONValue {
        if cell.wasQuoted {
            return .string(cell.raw)
        }
        let trimmed = cell.raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return .string("")
        }
        if trimmed == "true" { return .bool(true) }
        if trimmed == "false" { return .bool(false) }
        if Self.isStrictNumericLexeme(trimmed) {
            return .number(trimmed)
        }
        return .string(cell.raw)
    }

    private func serializeCSV(_ value: DevJSONValue, options: DevFormatConverterOptions) throws -> String {
        let delimiter = options.csvDelimiter
        let delimiterStr = String(delimiter)

        switch value {
        case .object(let pairs):
            let ordered = options.sortKeys ? pairs.sorted { $0.key < $1.key } : pairs
            var lines: [String] = []
            if options.csvIncludeHeader {
                lines.append(ordered.map { escapeCSVField($0.key, delimiter: delimiter) }.joined(separator: delimiterStr))
            }
            lines.append(ordered.map { escapeCSVField(formatCSVCell($0.value), delimiter: delimiter) }.joined(separator: delimiterStr))
            return lines.joined(separator: "\n")

        case .array(let items):
            if items.isEmpty {
                return ""
            }
            if items.allSatisfy({ if case .object = $0 { return true } else { return false } }) {
                var headerOrder: [String] = []
                var seenHeaders: Set<String> = []
                for item in items {
                    if case .object(let pairs) = item {
                        for pair in pairs where !seenHeaders.contains(pair.key) {
                            seenHeaders.insert(pair.key)
                            headerOrder.append(pair.key)
                        }
                    }
                }
                if options.sortKeys {
                    headerOrder.sort()
                }
                var lines: [String] = []
                if options.csvIncludeHeader {
                    lines.append(headerOrder.map { escapeCSVField($0, delimiter: delimiter) }.joined(separator: delimiterStr))
                }
                for item in items {
                    if case .object(let pairs) = item {
                        var map: [String: DevJSONValue] = [:]
                        for pair in pairs {
                            map[pair.key] = pair.value
                        }
                        let rowCells = headerOrder.map { key -> String in
                            guard let cellVal = map[key] else { return "" }
                            return escapeCSVField(formatCSVCell(cellVal), delimiter: delimiter)
                        }
                        lines.append(rowCells.joined(separator: delimiterStr))
                    }
                }
                return lines.joined(separator: "\n")
            }

            if items.allSatisfy({ if case .array = $0 { return true } else { return false } }) {
                var lines: [String] = []
                for item in items {
                    if case .array(let cols) = item {
                        let row = cols.map { escapeCSVField(formatCSVCell($0), delimiter: delimiter) }
                        lines.append(row.joined(separator: delimiterStr))
                    }
                }
                return lines.joined(separator: "\n")
            }

            // Mixed or scalar array -> single column "value"
            var lines: [String] = []
            if options.csvIncludeHeader {
                lines.append("value")
            }
            for item in items {
                lines.append(escapeCSVField(formatCSVCell(item), delimiter: delimiter))
            }
            return lines.joined(separator: "\n")

        default:
            throw DevFormatConversionError.unsupportedConversion(
                "CSV serialization requires an object or an array of objects/rows."
            )
        }
    }

    private func formatCSVCell(_ value: DevJSONValue) -> String {
        switch value {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b ? "true" : "false"
        case .null: return ""
        case .object, .array:
            return DeveloperToolService.shared.serializeJSONValueCompact(value)
        }
    }

    private func escapeCSVField(_ field: String, delimiter: Character) -> String {
        let needsQuotes = field.contains(delimiter)
            || field.contains("\"")
            || field.contains("\n")
            || field.contains("\r")
        guard needsQuotes else { return field }
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    // MARK: - 4. XML

    private func parseXML(_ input: String) throws -> DevJSONValue {
        guard let data = input.data(using: .utf8) else {
            throw DevFormatConversionError.parseFailed(format: .xml, reason: "Invalid UTF-8 encoding")
        }
        let delegate = XMLTreeBuilderDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false

        let ok = parser.parse()
        if !ok {
            let reason = delegate.parseErrorMessage ?? parser.parserError?.localizedDescription ?? "Malformed XML"
            throw DevFormatConversionError.parseFailed(format: .xml, reason: reason)
        }
        guard let root = delegate.rootElement else {
            throw DevFormatConversionError.parseFailed(format: .xml, reason: "No root XML element found")
        }
        return .object([(key: root.name, value: root.value)])
    }

    private func serializeXML(_ value: DevJSONValue, options: DevFormatConverterOptions) -> String {
        let rootTag = sanitizeXMLElementName(options.xmlRootElementName, fallback: "root")
        let itemTag = sanitizeXMLElementName(options.xmlArrayItemName, fallback: "item")
        let indentUnit = String(repeating: " ", count: max(1, options.indentSpaces))

        var lines: [String] = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>"]

        // Avoid double-wrapping when input already has a single top-level key matching rootTag
        if case .object(let pairs) = value,
           pairs.count == 1,
           sanitizeXMLElementName(pairs[0].key, fallback: "root") == rootTag {
            writeXMLElement(
                name: rootTag,
                value: pairs[0].value,
                depth: 0,
                indentUnit: indentUnit,
                arrayItemName: itemTag,
                sortKeys: options.sortKeys,
                into: &lines
            )
        } else {
            writeXMLElement(
                name: rootTag,
                value: value,
                depth: 0,
                indentUnit: indentUnit,
                arrayItemName: itemTag,
                sortKeys: options.sortKeys,
                into: &lines
            )
        }

        return lines.joined(separator: "\n")
    }

    private func writeXMLElement(
        name rawName: String,
        value: DevJSONValue,
        depth: Int,
        indentUnit: String,
        arrayItemName: String,
        sortKeys: Bool,
        into lines: inout [String]
    ) {
        let tag = sanitizeXMLElementName(rawName, fallback: "element")
        let indent = String(repeating: indentUnit, count: depth)

        switch value {
        case .null:
            lines.append("\(indent)<\(tag)/>")

        case .bool(let flag):
            lines.append("\(indent)<\(tag)>\(flag ? "true" : "false")</\(tag)>")

        case .number(let lexeme):
            lines.append("\(indent)<\(tag)>\(escapeXMLText(lexeme))</\(tag)>")

        case .string(let text):
            if text.isEmpty {
                lines.append("\(indent)<\(tag)/>")
            } else {
                lines.append("\(indent)<\(tag)>\(escapeXMLText(text))</\(tag)>")
            }

        case .array(let items):
            if items.isEmpty {
                lines.append("\(indent)<\(tag)/>")
                return
            }
            lines.append("\(indent)<\(tag)>")
            for item in items {
                writeXMLElement(
                    name: arrayItemName,
                    value: item,
                    depth: depth + 1,
                    indentUnit: indentUnit,
                    arrayItemName: arrayItemName,
                    sortKeys: sortKeys,
                    into: &lines
                )
            }
            lines.append("\(indent)</\(tag)>")

        case .object(let pairs):
            var attributes: [(name: String, value: String)] = []
            var textContent: String? = nil
            var children: [(key: String, value: DevJSONValue)] = []

            for pair in pairs {
                if pair.key.hasPrefix("@"), pair.key.count > 1, let scalar = xmlScalarString(pair.value) {
                    let attrName = sanitizeXMLElementName(String(pair.key.dropFirst()), fallback: "attr")
                    attributes.append((name: attrName, value: scalar))
                } else if pair.key == "#text", let scalar = xmlScalarString(pair.value) {
                    textContent = scalar
                } else {
                    children.append(pair)
                }
            }

            if sortKeys {
                attributes.sort { $0.name < $1.name }
                children.sort { $0.key < $1.key }
            }

            let attrString = attributes.map { " \($0.name)=\"\(escapeXMLAttribute($0.value))\"" }.joined()

            if children.isEmpty {
                if let text = textContent, !text.isEmpty {
                    lines.append("\(indent)<\(tag)\(attrString)>\(escapeXMLText(text))</\(tag)>")
                } else {
                    lines.append("\(indent)<\(tag)\(attrString)/>")
                }
                return
            }

            lines.append("\(indent)<\(tag)\(attrString)>")
            if let text = textContent, !text.isEmpty {
                lines.append("\(indent)\(indentUnit)\(escapeXMLText(text))")
            }
            for child in children {
                if case .array(let childItems) = child.value {
                    if childItems.isEmpty {
                        let childTag = sanitizeXMLElementName(child.key, fallback: "element")
                        lines.append("\(indent)\(indentUnit)<\(childTag)/>")
                    } else {
                        for childItem in childItems {
                            writeXMLElement(
                                name: child.key,
                                value: childItem,
                                depth: depth + 1,
                                indentUnit: indentUnit,
                                arrayItemName: arrayItemName,
                                sortKeys: sortKeys,
                                into: &lines
                            )
                        }
                    }
                } else {
                    writeXMLElement(
                        name: child.key,
                        value: child.value,
                        depth: depth + 1,
                        indentUnit: indentUnit,
                        arrayItemName: arrayItemName,
                        sortKeys: sortKeys,
                        into: &lines
                    )
                }
            }
            lines.append("\(indent)</\(tag)>")
        }
    }

    private func xmlScalarString(_ value: DevJSONValue) -> String? {
        switch value {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b ? "true" : "false"
        case .null: return ""
        case .object, .array: return nil
        }
    }

    private func sanitizeXMLElementName(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        var out = ""
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            let validChar = (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
                || (v >= 0x30 && v <= 0x39)
                || v == 0x5F || v == 0x2D || v == 0x2E
            out.append(validChar ? Character(scalar) : "_")
        }
        guard let first = out.unicodeScalars.first else { return fallback }
        let fv = first.value
        let validStart = (fv >= 0x41 && fv <= 0x5A) || (fv >= 0x61 && fv <= 0x7A) || fv == 0x5F
        return validStart ? out : "_\(out)"
    }

    private func escapeXMLText(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for ch in value {
            switch ch {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            default: out.append(ch)
            }
        }
        return out
    }

    private func escapeXMLAttribute(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for ch in value {
            switch ch {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            case "\"": out.append("&quot;")
            case "'": out.append("&apos;")
            default: out.append(ch)
            }
        }
        return out
    }

    // MARK: - 5. Plist (PropertyListSerialization)

    private func parsePlist(_ input: String) throws -> DevJSONValue {
        guard let data = input.data(using: .utf8) else {
            throw DevFormatConversionError.parseFailed(format: .plist, reason: "Invalid UTF-8 encoding")
        }
        do {
            let plistObject = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            return convertPlistObjectToJSONValue(plistObject)
        } catch {
            throw DevFormatConversionError.parseFailed(format: .plist, reason: error.localizedDescription)
        }
    }

    /// Serializes a `DevJSONValue` to XML Property List format.
    /// Note: `PropertyListSerialization` does not support `NSNull`; `.null` values are safely
    /// serialized as empty strings (`""`) to prevent runtime rejection.
    private func serializePlist(_ value: DevJSONValue, options: DevFormatConverterOptions) throws -> String {
        let plistObject = convertJSONValueToPlistObject(value)
        guard PropertyListSerialization.propertyList(plistObject, isValidFor: .xml) else {
            throw DevFormatConversionError.unsupportedConversion(
                "Value cannot be represented as a valid XML Property List."
            )
        }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plistObject, format: .xml, options: 0)
            guard let xmlString = String(data: data, encoding: .utf8) else {
                throw DevFormatConversionError.unsupportedConversion("Failed to UTF-8 encode XML Property List.")
            }
            return xmlString
        } catch let conversionError as DevFormatConversionError {
            throw conversionError
        } catch {
            throw DevFormatConversionError.unsupportedConversion(error.localizedDescription)
        }
    }

    private func convertPlistObjectToJSONValue(_ object: Any) -> DevJSONValue {
        if object is NSNull {
            return .null
        }
        if let number = object as? NSNumber {
            // Distinguish CFBoolean accurately from numeric NSNumber so true/false never become 1/0.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            let objCType = String(cString: number.objCType)
            switch objCType {
            case "f", "d":
                let d = number.doubleValue
                if d.isFinite {
                    return .number(Self.formatCanonicalDouble(d))
                }
                return .string(String(d))
            case "Q":
                return .number(String(number.uint64Value))
            default:
                return .number(String(number.int64Value))
            }
        }
        if let string = object as? String {
            return .string(string)
        }
        if let date = object as? Date {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return .string(formatter.string(from: date))
        }
        if let data = object as? Data {
            return .string(data.base64EncodedString())
        }
        if let array = object as? [Any] {
            return .array(array.map { convertPlistObjectToJSONValue($0) })
        }
        if let dict = object as? [String: Any] {
            let sortedKeys = dict.keys.sorted()
            let pairs: [(key: String, value: DevJSONValue)] = sortedKeys.map { key in
                (key: key, value: convertPlistObjectToJSONValue(dict[key] as Any))
            }
            return .object(pairs)
        }
        if let nsDict = object as? NSDictionary {
            var keyed: [(key: String, value: Any)] = []
            for (k, v) in nsDict {
                keyed.append((key: String(describing: k), value: v))
            }
            keyed.sort { $0.key < $1.key }
            return .object(keyed.map { (key: $0.key, value: convertPlistObjectToJSONValue($0.value)) })
        }
        return .string(String(describing: object))
    }

    private func convertJSONValueToPlistObject(_ value: DevJSONValue) -> Any {
        switch value {
        case .object(let pairs):
            var dict: [String: Any] = [:]
            dict.reserveCapacity(pairs.count)
            for pair in pairs {
                dict[pair.key] = convertJSONValueToPlistObject(pair.value)
            }
            return dict

        case .array(let items):
            return items.map { convertJSONValueToPlistObject($0) }

        case .string(let str):
            return str

        case .number(let lexeme):
            if !lexeme.contains("."), !lexeme.contains("e"), !lexeme.contains("E"), let intVal = Int64(lexeme) {
                return NSNumber(value: intVal)
            }
            if let doubleVal = Double(lexeme), doubleVal.isFinite {
                return NSNumber(value: doubleVal)
            }
            return lexeme

        case .bool(let flag):
            return NSNumber(value: flag)

        case .null:
            // PropertyListSerialization rejects NSNull; emit safe empty string fallback.
            return ""
        }
    }

    // MARK: - Shared Helpers

    static func isStrictNumericLexeme(_ raw: String) -> Bool {
        let bytes = Array(raw.utf8)
        guard !bytes.isEmpty else { return false }
        var i = 0
        if bytes[i] == 0x2D { // '-'
            i += 1
            guard i < bytes.count else { return false }
        }
        let first = bytes[i]
        guard first >= 0x30 && first <= 0x39 else { return false }
        if first == 0x30 {
            i += 1
            if i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
                return false // Reject leading zeros (e.g. ZIP codes like 00123)
            }
        } else {
            while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
                i += 1
            }
        }
        if i < bytes.count && bytes[i] == 0x2E { // '.'
            i += 1
            guard i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 else { return false }
            while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
                i += 1
            }
        }
        if i < bytes.count && (bytes[i] == 0x65 || bytes[i] == 0x45) { // 'e' or 'E'
            i += 1
            if i < bytes.count && (bytes[i] == 0x2B || bytes[i] == 0x2D) {
                i += 1
            }
            guard i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 else { return false }
            while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
                i += 1
            }
        }
        return i == bytes.count
    }

    private static func formatCanonicalDouble(_ value: Double) -> String {
        let str = String(value)
        return str
    }
}

// MARK: - Pure-Swift YAML Parser

nonisolated private struct YAMLParser {
    private struct Line {
        let indent: Int
        let content: String
        let rawContent: String
        let lineNumber: Int
    }

    private let rawLines: [String]
    private var lines: [Line] = []
    private var idx = 0

    init(input: String) {
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        self.rawLines = normalized.components(separatedBy: "\n")
    }

    mutating func parseDocument() throws -> DevJSONValue {
        try tokenizeLines()
        guard !lines.isEmpty else {
            throw DevFormatConversionError.emptyInput
        }
        let value = try parseBlockNode(minIndent: lines[0].indent)
        return value
    }

    private mutating func tokenizeLines() throws {
        lines = []
        for (zeroIdx, rawLine) in rawLines.enumerated() {
            let lineNum = zeroIdx + 1
            var indent = 0
            for ch in rawLine {
                if ch == " " {
                    indent += 1
                } else if ch == "\t" {
                    throw DevFormatConversionError.parseFailed(
                        format: .yaml,
                        reason: "Line \(lineNum): Tab characters are not allowed for YAML indentation"
                    )
                } else {
                    break
                }
            }
            let rawContent = String(rawLine.dropFirst(indent))
            let trimmed = rawContent.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }
            if indent == 0 && (trimmed == "---" || trimmed == "...") {
                continue
            }
            let stripped = stripInlineComment(rawContent).trimmingCharacters(in: .whitespaces)
            if stripped.isEmpty {
                continue
            }
            lines.append(Line(indent: indent, content: stripped, rawContent: rawContent, lineNumber: lineNum))
        }
    }

    private func stripInlineComment(_ text: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        let chars = Array(text)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inDouble {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inDouble = false
                }
                i += 1
                continue
            }
            if inSingle {
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        i += 2
                        continue
                    }
                    inSingle = false
                }
                i += 1
                continue
            }
            if ch == "\"" {
                inDouble = true
            } else if ch == "'" {
                inSingle = true
            } else if ch == "#" {
                if i == 0 || chars[i - 1].isWhitespace {
                    return String(chars[0..<i])
                }
            }
            i += 1
        }
        return text
    }

    private func isSequenceLine(_ content: String) -> Bool {
        content == "-" || content.hasPrefix("- ")
    }

    private mutating func parseBlockNode(minIndent: Int) throws -> DevJSONValue {
        guard idx < lines.count else { return .null }
        let current = lines[idx]

        if isSequenceLine(current.content) {
            return try parseSequence(expectedIndent: current.indent)
        }

        if splitMappingLine(current.content) != nil {
            return try parseMapping(expectedIndent: current.indent)
        }

        // Single scalar or flow collection
        idx += 1
        return try parseInlineValue(current.content, lineNumber: current.lineNumber)
    }

    private mutating func parseSequence(expectedIndent: Int) throws -> DevJSONValue {
        var items: [DevJSONValue] = []

        while idx < lines.count {
            let line = lines[idx]
            if line.indent < expectedIndent { break }
            if line.indent > expectedIndent {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(line.lineNumber): Unexpected indentation in sequence"
                )
            }
            guard isSequenceLine(line.content) else { break }

            if line.content == "-" {
                idx += 1
                if idx < lines.count && lines[idx].indent > expectedIndent {
                    let nested = try parseBlockNode(minIndent: lines[idx].indent)
                    items.append(nested)
                } else {
                    items.append(.null)
                }
                continue
            }

            // Content after "- "
            let afterDash = String(line.content.dropFirst(2))
            let extraSpaces = afterDash.prefix(while: { $0 == " " }).count
            let itemContent = String(afterDash.dropFirst(extraSpaces))
            let itemIndent = expectedIndent + 2 + extraSpaces

            if itemContent.isEmpty {
                idx += 1
                if idx < lines.count && lines[idx].indent > expectedIndent {
                    items.append(try parseBlockNode(minIndent: lines[idx].indent))
                } else {
                    items.append(.null)
                }
            } else if isSequenceLine(itemContent) {
                // Nested inline sequence "- - value"
                lines[idx] = Line(
                    indent: itemIndent,
                    content: itemContent,
                    rawContent: itemContent,
                    lineNumber: line.lineNumber
                )
                items.append(try parseSequence(expectedIndent: itemIndent))
            } else if splitMappingLine(itemContent) != nil {
                // Inline mapping entry inside sequence "- key: val"
                lines[idx] = Line(
                    indent: itemIndent,
                    content: itemContent,
                    rawContent: itemContent,
                    lineNumber: line.lineNumber
                )
                items.append(try parseMapping(expectedIndent: itemIndent))
            } else {
                idx += 1
                items.append(try parseInlineValue(itemContent, lineNumber: line.lineNumber))
            }
        }

        return .array(items)
    }

    private mutating func parseMapping(expectedIndent: Int) throws -> DevJSONValue {
        var pairs: [(key: String, value: DevJSONValue)] = []

        while idx < lines.count {
            let line = lines[idx]
            if line.indent < expectedIndent { break }
            if line.indent > expectedIndent {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(line.lineNumber): Unexpected indentation in mapping"
                )
            }
            if isSequenceLine(line.content) { break }

            guard let (rawKey, rawValue) = splitMappingLine(line.content) else {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(line.lineNumber): Expected 'key: value' mapping entry"
                )
            }

            let key = try unquoteKey(rawKey, lineNumber: line.lineNumber)
            let trimmedVal = rawValue.trimmingCharacters(in: .whitespaces)
            idx += 1

            if trimmedVal == "|" || trimmedVal == "|-" || trimmedVal == "|+"
                || trimmedVal == ">" || trimmedVal == ">-" || trimmedVal == ">+" {
                let folded = trimmedVal.hasPrefix(">")
                let text = collectBlockScalar(parentIndent: expectedIndent, folded: folded)
                pairs.append((key: key, value: .string(text)))
            } else if trimmedVal.isEmpty {
                if idx < lines.count {
                    let next = lines[idx]
                    if next.indent > expectedIndent || (next.indent == expectedIndent && isSequenceLine(next.content)) {
                        let nested = try parseBlockNode(minIndent: next.indent)
                        pairs.append((key: key, value: nested))
                    } else {
                        pairs.append((key: key, value: .null))
                    }
                } else {
                    pairs.append((key: key, value: .null))
                }
            } else {
                let val = try parseInlineValue(trimmedVal, lineNumber: line.lineNumber)
                pairs.append((key: key, value: val))
            }
        }

        return .object(pairs)
    }

    private mutating func collectBlockScalar(parentIndent: Int, folded: Bool) -> String {
        var collected: [String] = []
        var blockIndent: Int? = nil

        while idx < lines.count && lines[idx].indent > parentIndent {
            let line = lines[idx]
            if blockIndent == nil {
                blockIndent = line.indent
            }
            let extraSpaces = max(0, line.indent - (blockIndent ?? line.indent))
            let text = String(repeating: " ", count: extraSpaces) + line.rawContent
            collected.append(text)
            idx += 1
        }
        return folded ? collected.joined(separator: " ") : collected.joined(separator: "\n")
    }

    private func splitMappingLine(_ content: String) -> (key: String, value: String)? {
        let chars = Array(content)
        var inSingle = false
        var inDouble = false
        var escaped = false
        var flowDepth = 0
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inDouble {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
                i += 1
                continue
            }
            if inSingle {
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        i += 2
                        continue
                    }
                    inSingle = false
                }
                i += 1
                continue
            }
            switch ch {
            case "\"": inDouble = true
            case "'": inSingle = true
            case "[", "{": flowDepth += 1
            case "]", "}": flowDepth = max(0, flowDepth - 1)
            case ":" where flowDepth == 0:
                let atEnd = (i + 1 == chars.count)
                let followedBySpace = (!atEnd && (chars[i + 1] == " " || chars[i + 1] == "\t"))
                if atEnd || followedBySpace {
                    let keyPart = String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
                    let valPart = atEnd ? "" : String(chars[(i + 1)...])
                    if !keyPart.isEmpty {
                        return (keyPart, valPart)
                    }
                }
            default:
                break
            }
            i += 1
        }
        return nil
    }

    private func unquoteKey(_ rawKey: String, lineNumber: Int) throws -> String {
        if rawKey.hasPrefix("\"") {
            return try parseDoubleQuotedString(rawKey, lineNumber: lineNumber)
        }
        if rawKey.hasPrefix("'") {
            return try parseSingleQuotedString(rawKey, lineNumber: lineNumber)
        }
        return rawKey
    }

    private func parseInlineValue(_ raw: String, lineNumber: Int) throws -> DevJSONValue {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .null }

        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            var flow = YAMLFlowParser(chars: Array(trimmed), lineNumber: lineNumber)
            let value = try flow.parseValue()
            flow.skipWS()
            if !flow.isAtEnd {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(lineNumber): Trailing characters after flow collection"
                )
            }
            return value
        }

        if trimmed.hasPrefix("\"") {
            return .string(try parseDoubleQuotedString(trimmed, lineNumber: lineNumber))
        }
        if trimmed.hasPrefix("'") {
            return .string(try parseSingleQuotedString(trimmed, lineNumber: lineNumber))
        }

        return Self.parseUnquotedScalar(trimmed)
    }

    static func parseUnquotedScalar(_ token: String) -> DevJSONValue {
        switch token {
        case "null", "Null", "NULL", "~":
            return .null
        case "true", "True", "TRUE":
            return .bool(true)
        case "false", "False", "FALSE":
            return .bool(false)
        default:
            if DevFormatConverterService.isStrictNumericLexeme(token) {
                return .number(token)
            }
            return .string(token)
        }
    }

    private func parseDoubleQuotedString(_ raw: String, lineNumber: Int) throws -> String {
        guard raw.count >= 2 && raw.hasPrefix("\"") && raw.hasSuffix("\"") else {
            throw DevFormatConversionError.parseFailed(
                format: .yaml,
                reason: "Line \(lineNumber): Unterminated double-quoted string"
            )
        }
        let inner = Array(raw.dropFirst().dropLast())
        return try Self.unescapeDoubleQuoted(inner, lineNumber: lineNumber)
    }

    private func parseSingleQuotedString(_ raw: String, lineNumber: Int) throws -> String {
        guard raw.count >= 2 && raw.hasPrefix("'") && raw.hasSuffix("'") else {
            throw DevFormatConversionError.parseFailed(
                format: .yaml,
                reason: "Line \(lineNumber): Unterminated single-quoted string"
            )
        }
        let inner = String(raw.dropFirst().dropLast())
        return inner.replacingOccurrences(of: "''", with: "'")
    }

    static func unescapeDoubleQuoted(_ chars: [Character], lineNumber: Int) throws -> String {
        var out = ""
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\\" {
                guard i + 1 < chars.count else {
                    throw DevFormatConversionError.parseFailed(
                        format: .yaml,
                        reason: "Line \(lineNumber): Unterminated escape sequence"
                    )
                }
                let esc = chars[i + 1]
                i += 2
                switch esc {
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "/": out.append("/")
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "b": out.append("\u{08}")
                case "f": out.append("\u{0C}")
                case "u":
                    guard i + 4 <= chars.count else {
                        throw DevFormatConversionError.parseFailed(
                            format: .yaml,
                            reason: "Line \(lineNumber): Incomplete \\u escape"
                        )
                    }
                    let hexStr = String(chars[i..<(i + 4)])
                    i += 4
                    guard let code = UInt32(hexStr, radix: 16), let scalar = UnicodeScalar(code) else {
                        throw DevFormatConversionError.parseFailed(
                            format: .yaml,
                            reason: "Line \(lineNumber): Invalid \\u escape '\\u\(hexStr)'"
                        )
                    }
                    out.unicodeScalars.append(scalar)
                default:
                    out.append(esc)
                }
            } else {
                out.append(ch)
                i += 1
            }
        }
        return out
    }
}

nonisolated private struct YAMLFlowParser {
    let chars: [Character]
    let lineNumber: Int
    var pos = 0

    var isAtEnd: Bool { pos >= chars.count }

    private func peek() -> Character? {
        pos < chars.count ? chars[pos] : nil
    }

    private mutating func advance() {
        if pos < chars.count { pos += 1 }
    }

    mutating func skipWS() {
        while let ch = peek(), ch.isWhitespace { advance() }
    }

    mutating func parseValue() throws -> DevJSONValue {
        skipWS()
        guard let ch = peek() else {
            throw DevFormatConversionError.parseFailed(
                format: .yaml,
                reason: "Line \(lineNumber): Unexpected end of flow value"
            )
        }
        switch ch {
        case "[": return try parseFlowArray()
        case "{": return try parseFlowObject()
        case "\"": return .string(try parseDoubleQuoted())
        case "'": return .string(try parseSingleQuoted())
        default:
            let start = pos
            while let c = peek(), c != ",", c != "]", c != "}" {
                advance()
            }
            let raw = String(chars[start..<pos]).trimmingCharacters(in: .whitespaces)
            return YAMLParser.parseUnquotedScalar(raw)
        }
    }

    private mutating func parseFlowArray() throws -> DevJSONValue {
        advance() // '['
        skipWS()
        var items: [DevJSONValue] = []
        if peek() == "]" {
            advance()
            return .array(items)
        }
        while true {
            items.append(try parseValue())
            skipWS()
            guard let sep = peek() else {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(lineNumber): Unclosed flow sequence '['"
                )
            }
            if sep == "," {
                advance()
                skipWS()
                if peek() == "]" {
                    advance()
                    return .array(items)
                }
            } else if sep == "]" {
                advance()
                return .array(items)
            } else {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(lineNumber): Expected ',' or ']' in flow sequence"
                )
            }
        }
    }

    private mutating func parseFlowObject() throws -> DevJSONValue {
        advance() // '{'
        skipWS()
        var pairs: [(key: String, value: DevJSONValue)] = []
        if peek() == "}" {
            advance()
            return .object(pairs)
        }
        while true {
            skipWS()
            let key: String
            if peek() == "\"" {
                key = try parseDoubleQuoted()
            } else if peek() == "'" {
                key = try parseSingleQuoted()
            } else {
                let start = pos
                while let c = peek(), c != ":", c != "}", c != "," {
                    advance()
                }
                key = String(chars[start..<pos]).trimmingCharacters(in: .whitespaces)
            }
            skipWS()
            guard peek() == ":" else {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(lineNumber): Expected ':' in flow mapping"
                )
            }
            advance()
            let val = try parseValue()
            pairs.append((key: key, value: val))
            skipWS()
            guard let sep = peek() else {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(lineNumber): Unclosed flow mapping '{'"
                )
            }
            if sep == "," {
                advance()
                skipWS()
                if peek() == "}" {
                    advance()
                    return .object(pairs)
                }
            } else if sep == "}" {
                advance()
                return .object(pairs)
            } else {
                throw DevFormatConversionError.parseFailed(
                    format: .yaml,
                    reason: "Line \(lineNumber): Expected ',' or '}' in flow mapping"
                )
            }
        }
    }

    private mutating func parseDoubleQuoted() throws -> String {
        advance() // '"'
        var buf: [Character] = []
        while let ch = peek() {
            advance()
            if ch == "\\" {
                buf.append(ch)
                if let next = peek() {
                    buf.append(next)
                    advance()
                }
            } else if ch == "\"" {
                return try YAMLParser.unescapeDoubleQuoted(buf, lineNumber: lineNumber)
            } else {
                buf.append(ch)
            }
        }
        throw DevFormatConversionError.parseFailed(
            format: .yaml,
            reason: "Line \(lineNumber): Unterminated double-quoted string in flow collection"
        )
    }

    private mutating func parseSingleQuoted() throws -> String {
        advance() // '\''
        var out = ""
        while let ch = peek() {
            advance()
            if ch == "'" {
                if peek() == "'" {
                    out.append("'")
                    advance()
                } else {
                    return out
                }
            } else {
                out.append(ch)
            }
        }
        throw DevFormatConversionError.parseFailed(
            format: .yaml,
            reason: "Line \(lineNumber): Unterminated single-quoted string in flow collection"
        )
    }
}

// MARK: - Sendable-Safe XMLParser Delegate

nonisolated private final class XMLTreeBuilderDelegate: NSObject, XMLParserDelegate {
    private struct Frame {
        let name: String
        let attributes: [(key: String, value: String)]
        var children: [(key: String, value: DevJSONValue)] = []
        var textBuffer = ""
        var hasCDATA = false
    }

    private var stack: [Frame] = []
    var rootElement: (name: String, value: DevJSONValue)?
    var parseErrorMessage: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let sortedAttrs = attributeDict.keys.sorted().map { (key: $0, value: attributeDict[$0] ?? "") }
        stack.append(Frame(name: elementName, attributes: sortedAttrs))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].textBuffer.append(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard !stack.isEmpty else { return }
        if let decoded = String(data: CDATABlock, encoding: .utf8) {
            stack[stack.count - 1].textBuffer.append(decoded)
            stack[stack.count - 1].hasCDATA = true
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard let frame = stack.popLast() else { return }
        let value = buildJSONValue(from: frame)
        if stack.isEmpty {
            rootElement = (name: frame.name, value: value)
        } else {
            stack[stack.count - 1].children.append((key: frame.name, value: value))
        }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        parseErrorMessage = "Line \(parser.lineNumber), Column \(parser.columnNumber): \(parseError.localizedDescription)"
    }

    private func buildJSONValue(from frame: Frame) -> DevJSONValue {
        let text = frame.hasCDATA
            ? frame.textBuffer
            : frame.textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        if frame.attributes.isEmpty && frame.children.isEmpty {
            if text.isEmpty {
                return .string("")
            }
            return inferXMLTextValue(text, preserveString: frame.hasCDATA)
        }

        var pairs: [(key: String, value: DevJSONValue)] = []

        for attr in frame.attributes {
            pairs.append((key: "@\(attr.key)", value: .string(attr.value)))
        }

        // Preserve first-appearance order while collapsing repeated sibling tags into JSON arrays
        var childOrder: [String] = []
        var groupedChildren: [String: [DevJSONValue]] = [:]
        for child in frame.children {
            if groupedChildren[child.key] == nil {
                childOrder.append(child.key)
                groupedChildren[child.key] = [child.value]
            } else {
                groupedChildren[child.key]?.append(child.value)
            }
        }

        for key in childOrder {
            if let values = groupedChildren[key] {
                if values.count == 1 {
                    pairs.append((key: key, value: values[0]))
                } else {
                    pairs.append((key: key, value: .array(values)))
                }
            }
        }

        if !text.isEmpty {
            pairs.append((key: "#text", value: inferXMLTextValue(text, preserveString: frame.hasCDATA)))
        }

        return .object(pairs)
    }

    private func inferXMLTextValue(_ text: String, preserveString: Bool) -> DevJSONValue {
        if preserveString {
            return .string(text)
        }
        if text == "true" { return .bool(true) }
        if text == "false" { return .bool(false) }
        if DevFormatConverterService.isStrictNumericLexeme(text) {
            return .number(text)
        }
        return .string(text)
    }
}
