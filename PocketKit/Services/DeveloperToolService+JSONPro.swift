//
//  DeveloperToolService+JSONPro.swift
//  PocketKit
//
//  Standalone, offline, zero-dependency JSON Studio Pro engine:
//  - Order-preserving RFC 8259 AST parser & deterministic formatter
//  - Tolerant offline JSON repair
//  - Collapsible JSON tree builder
//  - Offline JSONPath query evaluator
//  - JSON -> Swift Codable & TypeScript model generator
//

import Foundation

// MARK: - Formatting Options & Ordered AST

nonisolated enum JSONIndentStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case twoSpaces = "2 Spaces"
    case fourSpaces = "4 Spaces"
    case tab = "Tab"

    var id: String { rawValue }

    var indentString: String {
        switch self {
        case .twoSpaces: return "  "
        case .fourSpaces: return "    "
        case .tab: return "\t"
        }
    }
}

nonisolated struct JSONFormatOptions: Equatable, Sendable {
    var indent: JSONIndentStyle
    var sortKeys: Bool
    var escapeSlashes: Bool

    init(
        indent: JSONIndentStyle = .twoSpaces,
        sortKeys: Bool = false,
        escapeSlashes: Bool = false
    ) {
        self.indent = indent
        self.sortKeys = sortKeys
        self.escapeSlashes = escapeSlashes
    }
}

nonisolated indirect enum DevJSONValue: Equatable, Sendable {
    case object([(key: String, value: DevJSONValue)])
    case array([DevJSONValue])
    case string(String)
    case number(String)
    case bool(Bool)
    case null

    static func == (lhs: DevJSONValue, rhs: DevJSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.object(let leftPairs), .object(let rightPairs)):
            guard leftPairs.count == rightPairs.count else { return false }
            for (l, r) in zip(leftPairs, rightPairs) {
                if l.key != r.key || l.value != r.value {
                    return false
                }
            }
            return true
        case (.array(let l), .array(let r)):
            return l == r
        case (.string(let l), .string(let r)):
            return l == r
        case (.number(let l), .number(let r)):
            return l == r
        case (.bool(let l), .bool(let r)):
            return l == r
        case (.null, .null):
            return true
        default:
            return false
        }
    }

    var doubleValue: Double? {
        guard case .number(let lexeme) = self else { return nil }
        return Double(lexeme)
    }
}

// MARK: - Repair, Tree, JSONPath, and Codegen Models

nonisolated struct JSONRepairResult: Equatable, Sendable {
    let repairedJSON: String
    let appliedFixes: [String]
    let isValid: Bool

    init(repairedJSON: String, appliedFixes: [String], isValid: Bool) {
        self.repairedJSON = repairedJSON
        self.appliedFixes = appliedFixes
        self.isValid = isValid
    }
}

nonisolated enum DevJSONNodeKind: String, Sendable {
    case object
    case array
    case string
    case number
    case bool
    case null
}

nonisolated struct DevJSONTreeNode: Identifiable, Equatable, Sendable {
    let id: String
    let key: String?
    let kind: DevJSONNodeKind
    let valuePreview: String
    let childCount: Int
    let children: [DevJSONTreeNode]

    init(
        id: String,
        key: String?,
        kind: DevJSONNodeKind,
        valuePreview: String,
        childCount: Int,
        children: [DevJSONTreeNode]
    ) {
        self.id = id
        self.key = key
        self.kind = kind
        self.valuePreview = valuePreview
        self.childCount = childCount
        self.children = children
    }
}

nonisolated struct JSONPathMatch: Identifiable, Equatable, Sendable {
    let id: String
    let path: String
    let value: DevJSONValue
    let formattedValue: String

    init(id: String, path: String, value: DevJSONValue, formattedValue: String) {
        self.id = id
        self.path = path
        self.value = value
        self.formattedValue = formattedValue
    }
}

nonisolated enum JSONPathError: Error, LocalizedError, Equatable, Sendable {
    case invalidSyntax(String)

    var errorDescription: String? {
        switch self {
        case .invalidSyntax(let message):
            return "Invalid JSONPath syntax: \(message)"
        }
    }
}

nonisolated enum JSONCodegenLanguage: String, CaseIterable, Identifiable, Sendable {
    case swiftCodable = "Swift Codable"
    case typeScript = "TypeScript"

    var id: String { rawValue }
}

nonisolated struct JSONCodegenOptions: Equatable, Sendable {
    var language: JSONCodegenLanguage
    var rootName: String
    var makeSwiftSendable: Bool
    var useSwiftLet: Bool
    var allOptional: Bool

    init(
        language: JSONCodegenLanguage = .swiftCodable,
        rootName: String = "RootModel",
        makeSwiftSendable: Bool = true,
        useSwiftLet: Bool = true,
        allOptional: Bool = false
    ) {
        self.language = language
        self.rootName = rootName
        self.makeSwiftSendable = makeSwiftSendable
        self.useSwiftLet = useSwiftLet
        self.allOptional = allOptional
    }
}

// MARK: - DeveloperToolService JSON Pro Extension

extension DeveloperToolService {

    // MARK: 1. Strict RFC 8259 Recursive-Descent Parser & Deterministic Serializer

    nonisolated func parseJSONValue(_ input: String) throws -> DevJSONValue {
        var parser = StrictJSONParser(bytes: Array(input.utf8))
        return try parser.parseDocument()
    }

    nonisolated func serializeJSONValue(
        _ value: DevJSONValue,
        options: JSONFormatOptions = JSONFormatOptions()
    ) -> String {
        var output = ""
        output.reserveCapacity(256)
        writeJSONValue(value, depth: 0, options: options, compact: false, into: &output)
        return output
    }

    nonisolated func serializeJSONValueCompact(
        _ value: DevJSONValue,
        sortKeys: Bool = false,
        escapeSlashes: Bool = false
    ) -> String {
        var output = ""
        output.reserveCapacity(128)
        let options = JSONFormatOptions(indent: .twoSpaces, sortKeys: sortKeys, escapeSlashes: escapeSlashes)
        writeJSONValue(value, depth: 0, options: options, compact: true, into: &output)
        return output
    }

    nonisolated func formatJSON(_ input: String, options: JSONFormatOptions) throws -> String {
        let value = try parseJSONValue(input)
        return serializeJSONValue(value, options: options)
    }

    nonisolated private func writeJSONValue(
        _ value: DevJSONValue,
        depth: Int,
        options: JSONFormatOptions,
        compact: Bool,
        into out: inout String
    ) {
        switch value {
        case .object(let pairs):
            if pairs.isEmpty {
                out.append("{}")
                return
            }
            let orderedPairs: [(key: String, value: DevJSONValue)]
            if options.sortKeys {
                orderedPairs = pairs.sorted { $0.key < $1.key }
            } else {
                orderedPairs = pairs
            }
            out.append("{")
            if !compact {
                out.append("\n")
            }
            let childIndent = compact ? "" : String(repeating: options.indent.indentString, count: depth + 1)
            for (index, pair) in orderedPairs.enumerated() {
                if !compact {
                    out.append(childIndent)
                }
                writeEscapedJSONString(pair.key, escapeSlashes: options.escapeSlashes, into: &out)
                out.append(compact ? ":" : ": ")
                writeJSONValue(pair.value, depth: depth + 1, options: options, compact: compact, into: &out)
                if index < orderedPairs.count - 1 {
                    out.append(",")
                }
                if !compact {
                    out.append("\n")
                }
            }
            if !compact {
                out.append(String(repeating: options.indent.indentString, count: depth))
            }
            out.append("}")

        case .array(let items):
            if items.isEmpty {
                out.append("[]")
                return
            }
            out.append("[")
            if !compact {
                out.append("\n")
            }
            let childIndent = compact ? "" : String(repeating: options.indent.indentString, count: depth + 1)
            for (index, item) in items.enumerated() {
                if !compact {
                    out.append(childIndent)
                }
                writeJSONValue(item, depth: depth + 1, options: options, compact: compact, into: &out)
                if index < items.count - 1 {
                    out.append(",")
                }
                if !compact {
                    out.append("\n")
                }
            }
            if !compact {
                out.append(String(repeating: options.indent.indentString, count: depth))
            }
            out.append("]")

        case .string(let str):
            writeEscapedJSONString(str, escapeSlashes: options.escapeSlashes, into: &out)

        case .number(let lexeme):
            out.append(lexeme)

        case .bool(let flag):
            out.append(flag ? "true" : "false")

        case .null:
            out.append("null")
        }
    }

    nonisolated private func writeEscapedJSONString(_ value: String, escapeSlashes: Bool, into out: inout String) {
        out.append("\"")
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out.append("\\\"")
            case 0x5C: out.append("\\\\")
            case 0x2F: out.append(escapeSlashes ? "\\/" : "/")
            case 0x08: out.append("\\b")
            case 0x0C: out.append("\\f")
            case 0x0A: out.append("\\n")
            case 0x0D: out.append("\\r")
            case 0x09: out.append("\\t")
            case 0x00..<0x20:
                let hex = String(scalar.value, radix: 16, uppercase: false)
                let padded = String(repeating: "0", count: max(0, 4 - hex.count)) + hex
                out.append("\\u\(padded)")
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out.append("\"")
    }

    // MARK: 2. Tolerant Offline JSON Repair

    nonisolated func repairJSON(
        _ input: String,
        options: JSONFormatOptions = JSONFormatOptions()
    ) throws -> JSONRepairResult {
        var appliedFixes: [String] = []
        var working = input

        // 1. Strip UTF-8 BOM
        if working.unicodeScalars.first == "\u{FEFF}" {
            working.unicodeScalars.removeFirst()
            appliedFixes.append("Stripped UTF-8 BOM")
        }

        // Pass 1: Strip comments, normalize smart quotes, convert single-quoted strings,
        // quote unquoted identifier keys, and normalize Python/JS literals outside strings.
        let pass1 = repairJSONPass1(working)
        if pass1.removedComments { appliedFixes.append("Removed comments") }
        if pass1.normalizedSmartQuotes { appliedFixes.append("Normalized smart quotes") }
        if pass1.convertedSingleQuotes { appliedFixes.append("Converted single-quoted strings") }
        if pass1.quotedUnquotedKeys { appliedFixes.append("Quoted unquoted keys") }
        if pass1.normalizedLiterals { appliedFixes.append("Normalized Python/JS literals") }

        // Pass 2: Remove trailing commas before '}' or ']' outside strings.
        let pass2 = removeTrailingCommas(pass1.output)
        if pass2.removedTrailingCommas {
            appliedFixes.append("Removed trailing commas")
        }

        // Validate & format through the strict RFC 8259 parser.
        let parsed = try parseJSONValue(pass2.output)
        let formatted = serializeJSONValue(parsed, options: options)
        return JSONRepairResult(
            repairedJSON: formatted,
            appliedFixes: appliedFixes,
            isValid: true
        )
    }

    nonisolated private struct RepairPass1Result {
        var output: String
        var removedComments = false
        var normalizedSmartQuotes = false
        var convertedSingleQuotes = false
        var quotedUnquotedKeys = false
        var normalizedLiterals = false
    }

    nonisolated private func repairJSONPass1(_ input: String) -> RepairPass1Result {
        let scalars = Array(input.unicodeScalars)
        let count = scalars.count
        var i = 0
        var out = String.UnicodeScalarView()
        out.reserveCapacity(count + 32)

        var result = RepairPass1Result(output: "")
        var lastSignificant: UnicodeScalar? = nil

        @inline(__always)
        func isWS(_ s: UnicodeScalar) -> Bool {
            s == " " || s == "\t" || s == "\n" || s == "\r"
        }

        @inline(__always)
        func isIdentStart(_ s: UnicodeScalar) -> Bool {
            let v = s.value
            return (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) || v == 0x5F || v == 0x24
        }

        @inline(__always)
        func isIdentContinue(_ s: UnicodeScalar, allowHyphen: Bool) -> Bool {
            let v = s.value
            if (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) || (v >= 0x30 && v <= 0x39) || v == 0x5F || v == 0x24 {
                return true
            }
            return allowHyphen && v == 0x2D
        }

        func skipWhitespaceAndComments(from start: Int) -> Int {
            var k = start
            while k < count {
                if isWS(scalars[k]) {
                    k += 1
                } else if scalars[k] == "/", k + 1 < count, scalars[k + 1] == "/" {
                    k += 2
                    while k < count, scalars[k] != "\n", scalars[k] != "\r" { k += 1 }
                } else if scalars[k] == "/", k + 1 < count, scalars[k + 1] == "*" {
                    k += 2
                    while k + 1 < count, !(scalars[k] == "*" && scalars[k + 1] == "/") { k += 1 }
                    k = min(count, k + 2)
                } else {
                    break
                }
            }
            return k
        }

        while i < count {
            let s = scalars[i]

            // Single-line comment // ...
            if s == "/", i + 1 < count, scalars[i + 1] == "/" {
                result.removedComments = true
                i += 2
                while i < count, scalars[i] != "\n", scalars[i] != "\r" {
                    i += 1
                }
                continue
            }

            // Multi-line comment /* ... */
            if s == "/", i + 1 < count, scalars[i + 1] == "*" {
                result.removedComments = true
                i += 2
                var emittedSpace = false
                while i < count {
                    if scalars[i] == "*", i + 1 < count, scalars[i + 1] == "/" {
                        i += 2
                        break
                    }
                    if scalars[i] == "\n" {
                        out.append("\n")
                        emittedSpace = true
                    }
                    i += 1
                }
                if !emittedSpace {
                    out.append(" ")
                }
                continue
            }

            // Standard double-quoted string — preserve contents untouched
            if s == "\"" {
                out.append("\"")
                i += 1
                while i < count {
                    let ch = scalars[i]
                    out.append(ch)
                    i += 1
                    if ch == "\\" {
                        if i < count {
                            out.append(scalars[i])
                            i += 1
                        }
                    } else if ch == "\"" {
                        break
                    }
                }
                lastSignificant = "\""
                continue
            }

            // Smart double-quoted string (“...”)
            if s == "\u{201C}" || s == "\u{201D}" {
                result.normalizedSmartQuotes = true
                out.append("\"")
                i += 1
                var closed = false
                while i < count {
                    let ch = scalars[i]
                    if ch == "\\" {
                        out.append(ch)
                        i += 1
                        if i < count {
                            out.append(scalars[i])
                            i += 1
                        }
                        continue
                    }
                    if ch == "\u{201D}" || ch == "\u{201C}" || ch == "\"" {
                        closed = true
                        i += 1
                        break
                    }
                    appendEscapedScalarIfNeeded(ch, into: &out)
                    i += 1
                }
                if closed {
                    out.append("\"")
                }
                lastSignificant = "\""
                continue
            }

            // Single-quoted or smart single-quoted string ('...' or ‘...’)
            if s == "'" || s == "\u{2018}" || s == "\u{2019}" {
                let isSmart = (s == "\u{2018}" || s == "\u{2019}")
                if isSmart {
                    result.normalizedSmartQuotes = true
                }
                result.convertedSingleQuotes = true
                out.append("\"")
                i += 1
                var closed = false
                while i < count {
                    let ch = scalars[i]
                    if ch == "\\" {
                        if i + 1 < count {
                            let next = scalars[i + 1]
                            if next == "'" || next == "\u{2018}" || next == "\u{2019}" {
                                // \' is not valid in JSON double-quoted strings; emit bare single quote
                                out.append("'")
                                i += 2
                                continue
                            }
                            out.append("\\")
                            out.append(next)
                            i += 2
                            continue
                        } else {
                            out.append("\\")
                            i += 1
                            continue
                        }
                    }
                    let closesString = isSmart
                        ? (ch == "\u{2019}" || ch == "\u{2018}" || ch == "'")
                        : (ch == "'")
                    if closesString {
                        closed = true
                        i += 1
                        break
                    }
                    if ch == "\"" {
                        out.append("\\")
                        out.append("\"")
                    } else {
                        appendEscapedScalarIfNeeded(ch, into: &out)
                    }
                    i += 1
                }
                if closed {
                    out.append("\"")
                }
                lastSignificant = "\""
                continue
            }

            // Unquoted object keys & Python/JS literals
            if isIdentStart(s) {
                let inObjectKeyPosition = (lastSignificant == "{" || lastSignificant == ",")
                if inObjectKeyPosition {
                    var keyEnd = i + 1
                    while keyEnd < count && isIdentContinue(scalars[keyEnd], allowHyphen: true) {
                        keyEnd += 1
                    }
                    let afterWS = skipWhitespaceAndComments(from: keyEnd)
                    if afterWS < count && scalars[afterWS] == ":" {
                        result.quotedUnquotedKeys = true
                        out.append("\"")
                        for k in i..<keyEnd {
                            out.append(scalars[k])
                        }
                        out.append("\"")
                        i = keyEnd
                        lastSignificant = "\""
                        continue
                    }
                }

                var wordEnd = i + 1
                while wordEnd < count && isIdentContinue(scalars[wordEnd], allowHyphen: false) {
                    wordEnd += 1
                }
                let word = String(String.UnicodeScalarView(scalars[i..<wordEnd]))
                switch word {
                case "True":
                    result.normalizedLiterals = true
                    out.append(contentsOf: "true".unicodeScalars)
                    lastSignificant = "e"
                case "False":
                    result.normalizedLiterals = true
                    out.append(contentsOf: "false".unicodeScalars)
                    lastSignificant = "e"
                case "None", "undefined":
                    result.normalizedLiterals = true
                    out.append(contentsOf: "null".unicodeScalars)
                    lastSignificant = "l"
                default:
                    out.append(contentsOf: word.unicodeScalars)
                    lastSignificant = scalars[wordEnd - 1]
                }
                i = wordEnd
                continue
            }

            out.append(s)
            if !isWS(s) {
                lastSignificant = s
            }
            i += 1
        }

        result.output = String(out)
        return result
    }

    nonisolated private func appendEscapedScalarIfNeeded(_ scalar: UnicodeScalar, into out: inout String.UnicodeScalarView) {
        switch scalar.value {
        case 0x0A:
            out.append("\\"); out.append("n")
        case 0x0D:
            out.append("\\"); out.append("r")
        case 0x09:
            out.append("\\"); out.append("t")
        case 0x08:
            out.append("\\"); out.append("b")
        case 0x0C:
            out.append("\\"); out.append("f")
        case 0x00..<0x20:
            let hex = String(scalar.value, radix: 16, uppercase: false)
            let padded = String(repeating: "0", count: max(0, 4 - hex.count)) + hex
            out.append(contentsOf: "\\u\(padded)".unicodeScalars)
        default:
            out.append(scalar)
        }
    }

    nonisolated private func removeTrailingCommas(_ input: String) -> (output: String, removedTrailingCommas: Bool) {
        let scalars = Array(input.unicodeScalars)
        let count = scalars.count
        var i = 0
        var out = String.UnicodeScalarView()
        out.reserveCapacity(count)
        var removed = false

        while i < count {
            let s = scalars[i]
            if s == "\"" {
                out.append(s)
                i += 1
                while i < count {
                    let ch = scalars[i]
                    out.append(ch)
                    i += 1
                    if ch == "\\" {
                        if i < count {
                            out.append(scalars[i])
                            i += 1
                        }
                    } else if ch == "\"" {
                        break
                    }
                }
                continue
            }

            if s == "," {
                var k = i + 1
                while k < count && (scalars[k] == " " || scalars[k] == "\t" || scalars[k] == "\n" || scalars[k] == "\r") {
                    k += 1
                }
                if k < count && (scalars[k] == "}" || scalars[k] == "]") {
                    removed = true
                    i += 1
                    continue
                }
            }

            out.append(s)
            i += 1
        }

        return (String(out), removed)
    }

    // MARK: 3. Collapsible JSON Tree Model

    nonisolated func buildJSONTree(from input: String) throws -> DevJSONTreeNode {
        let rootValue = try parseJSONValue(input)
        return buildTreeNode(value: rootValue, path: "$", key: nil)
    }

    nonisolated private func buildTreeNode(
        value: DevJSONValue,
        path: String,
        key: String?
    ) -> DevJSONTreeNode {
        switch value {
        case .object(let pairs):
            let children = pairs.map { pair in
                let childPath = Self.formatJSONPathChild(parent: path, key: pair.key)
                return buildTreeNode(value: pair.value, path: childPath, key: pair.key)
            }
            let preview = pairs.count == 1 ? "{1 key}" : "{\(pairs.count) keys}"
            return DevJSONTreeNode(
                id: path,
                key: key,
                kind: .object,
                valuePreview: preview,
                childCount: pairs.count,
                children: children
            )

        case .array(let items):
            let children = items.enumerated().map { index, item in
                let childPath = "\(path)[\(index)]"
                return buildTreeNode(value: item, path: childPath, key: "[\(index)]")
            }
            let preview = items.count == 1 ? "[1 item]" : "[\(items.count) items]"
            return DevJSONTreeNode(
                id: path,
                key: key,
                kind: .array,
                valuePreview: preview,
                childCount: items.count,
                children: children
            )

        case .string(let str):
            let singleLine = str
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\t", with: "\\t")
            let preview: String
            if singleLine.count > 120 {
                preview = "\"\(singleLine.prefix(120))…\""
            } else {
                preview = "\"\(singleLine)\""
            }
            return DevJSONTreeNode(
                id: path,
                key: key,
                kind: .string,
                valuePreview: preview,
                childCount: 0,
                children: []
            )

        case .number(let lexeme):
            return DevJSONTreeNode(
                id: path,
                key: key,
                kind: .number,
                valuePreview: lexeme,
                childCount: 0,
                children: []
            )

        case .bool(let flag):
            return DevJSONTreeNode(
                id: path,
                key: key,
                kind: .bool,
                valuePreview: flag ? "true" : "false",
                childCount: 0,
                children: []
            )

        case .null:
            return DevJSONTreeNode(
                id: path,
                key: key,
                kind: .null,
                valuePreview: "null",
                childCount: 0,
                children: []
            )
        }
    }

    nonisolated private static func formatJSONPathChild(parent: String, key: String) -> String {
        if isSimpleJSONPathIdentifier(key) {
            return "\(parent).\(key)"
        }
        let escaped = key
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\(parent)[\"\(escaped)\"]"
    }

    nonisolated private static func isSimpleJSONPathIdentifier(_ key: String) -> Bool {
        guard let first = key.unicodeScalars.first else { return false }
        let fv = first.value
        let validStart = (fv >= 0x41 && fv <= 0x5A) || (fv >= 0x61 && fv <= 0x7A) || fv == 0x5F || fv == 0x24
        guard validStart else { return false }
        for scalar in key.unicodeScalars.dropFirst() {
            let v = scalar.value
            let validCont = (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) || (v >= 0x30 && v <= 0x39) || v == 0x5F || v == 0x24
            if !validCont { return false }
        }
        return true
    }

    // MARK: 4. Offline JSONPath Evaluator

    nonisolated func queryJSONPath(_ expression: String, in input: String) throws -> [JSONPathMatch] {
        let segments = try JSONPathParser.parse(expression)
        let rootValue = try parseJSONValue(input)

        var current: [(path: String, value: DevJSONValue)] = [("$", rootValue)]
        for segment in segments {
            current = applyJSONPathSegment(segment, to: current)
            if current.isEmpty { break }
        }

        let formatOptions = JSONFormatOptions()
        return current.map { candidate in
            JSONPathMatch(
                id: candidate.path,
                path: candidate.path,
                value: candidate.value,
                formattedValue: serializeJSONValue(candidate.value, options: formatOptions)
            )
        }
    }

    nonisolated private func applyJSONPathSegment(
        _ segment: JSONPathSegment,
        to nodes: [(path: String, value: DevJSONValue)]
    ) -> [(path: String, value: DevJSONValue)] {
        var next: [(path: String, value: DevJSONValue)] = []

        switch segment {
        case .child(let key):
            for node in nodes {
                if case .object(let pairs) = node.value {
                    for pair in pairs where pair.key == key {
                        next.append((Self.formatJSONPathChild(parent: node.path, key: pair.key), pair.value))
                    }
                }
            }

        case .unionKeys(let keys):
            for node in nodes {
                if case .object(let pairs) = node.value {
                    for key in keys {
                        for pair in pairs where pair.key == key {
                            next.append((Self.formatJSONPathChild(parent: node.path, key: pair.key), pair.value))
                        }
                    }
                }
            }

        case .index(let rawIndex):
            for node in nodes {
                if case .array(let items) = node.value {
                    let resolved = rawIndex < 0 ? items.count + rawIndex : rawIndex
                    if resolved >= 0 && resolved < items.count {
                        next.append(("\(node.path)[\(resolved)]", items[resolved]))
                    }
                }
            }

        case .unionIndices(let indices):
            for node in nodes {
                if case .array(let items) = node.value {
                    for rawIndex in indices {
                        let resolved = rawIndex < 0 ? items.count + rawIndex : rawIndex
                        if resolved >= 0 && resolved < items.count {
                            next.append(("\(node.path)[\(resolved)]", items[resolved]))
                        }
                    }
                }
            }

        case .slice(let start, let end, let step):
            for node in nodes {
                if case .array(let items) = node.value {
                    let count = items.count
                    if step > 0 {
                        let rawStart = start ?? 0
                        let rawEnd = end ?? count
                        let normStart = rawStart < 0 ? max(0, count + rawStart) : min(count, rawStart)
                        let normEnd = rawEnd < 0 ? max(0, count + rawEnd) : min(count, rawEnd)
                        var idx = normStart
                        while idx < normEnd {
                            next.append(("\(node.path)[\(idx)]", items[idx]))
                            idx += step
                        }
                    } else if step < 0 {
                        let rawStart = start ?? (count - 1)
                        let rawEnd = end ?? (-count - 1)
                        let normStart = rawStart < 0 ? max(-1, count + rawStart) : min(count - 1, rawStart)
                        let normEnd = rawEnd < 0 ? max(-1, count + rawEnd) : min(count - 1, rawEnd)
                        var idx = normStart
                        while idx > normEnd {
                            if idx >= 0 && idx < count {
                                next.append(("\(node.path)[\(idx)]", items[idx]))
                            }
                            idx += step
                        }
                    }
                }
            }

        case .wildcard:
            for node in nodes {
                switch node.value {
                case .object(let pairs):
                    for pair in pairs {
                        next.append((Self.formatJSONPathChild(parent: node.path, key: pair.key), pair.value))
                    }
                case .array(let items):
                    for (index, item) in items.enumerated() {
                        next.append(("\(node.path)[\(index)]", item))
                    }
                default:
                    break
                }
            }

        case .recursiveChild(let key):
            for node in nodes {
                collectRecursiveChild(key: key, path: node.path, value: node.value, into: &next)
            }

        case .recursiveWildcard:
            for node in nodes {
                collectRecursiveWildcard(path: node.path, value: node.value, into: &next)
            }

        case .recursiveSegment(let inner):
            for node in nodes {
                var allNodes: [(path: String, value: DevJSONValue)] = []
                collectAllSubtreeNodes(path: node.path, value: node.value, into: &allNodes)
                next.append(contentsOf: applyJSONPathSegment(inner, to: allNodes))
            }

        case .filter(let predicate):
            for node in nodes {
                switch node.value {
                case .array(let items):
                    for (index, item) in items.enumerated() {
                        if evaluateFilter(predicate, on: item) {
                            next.append(("\(node.path)[\(index)]", item))
                        }
                    }
                case .object(let pairs):
                    for pair in pairs {
                        if evaluateFilter(predicate, on: pair.value) {
                            next.append((Self.formatJSONPathChild(parent: node.path, key: pair.key), pair.value))
                        }
                    }
                default:
                    break
                }
            }
        }

        return next
    }

    nonisolated private func collectRecursiveChild(
        key: String,
        path: String,
        value: DevJSONValue,
        into results: inout [(path: String, value: DevJSONValue)]
    ) {
        switch value {
        case .object(let pairs):
            for pair in pairs where pair.key == key {
                results.append((Self.formatJSONPathChild(parent: path, key: pair.key), pair.value))
            }
            for pair in pairs {
                let childPath = Self.formatJSONPathChild(parent: path, key: pair.key)
                collectRecursiveChild(key: key, path: childPath, value: pair.value, into: &results)
            }
        case .array(let items):
            for (index, item) in items.enumerated() {
                collectRecursiveChild(key: key, path: "\(path)[\(index)]", value: item, into: &results)
            }
        default:
            break
        }
    }

    nonisolated private func collectRecursiveWildcard(
        path: String,
        value: DevJSONValue,
        into results: inout [(path: String, value: DevJSONValue)]
    ) {
        switch value {
        case .object(let pairs):
            for pair in pairs {
                let childPath = Self.formatJSONPathChild(parent: path, key: pair.key)
                results.append((childPath, pair.value))
                collectRecursiveWildcard(path: childPath, value: pair.value, into: &results)
            }
        case .array(let items):
            for (index, item) in items.enumerated() {
                let childPath = "\(path)[\(index)]"
                results.append((childPath, item))
                collectRecursiveWildcard(path: childPath, value: item, into: &results)
            }
        default:
            break
        }
    }

    nonisolated private func collectAllSubtreeNodes(
        path: String,
        value: DevJSONValue,
        into results: inout [(path: String, value: DevJSONValue)]
    ) {
        results.append((path, value))
        switch value {
        case .object(let pairs):
            for pair in pairs {
                let childPath = Self.formatJSONPathChild(parent: path, key: pair.key)
                collectAllSubtreeNodes(path: childPath, value: pair.value, into: &results)
            }
        case .array(let items):
            for (index, item) in items.enumerated() {
                collectAllSubtreeNodes(path: "\(path)[\(index)]", value: item, into: &results)
            }
        default:
            break
        }
    }

    nonisolated private func resolveRelativePath(_ keys: [String], on value: DevJSONValue) -> DevJSONValue? {
        var current = value
        for key in keys {
            guard case .object(let pairs) = current,
                  let match = pairs.first(where: { $0.key == key }) else {
                return nil
            }
            current = match.value
        }
        return current
    }

    nonisolated private func evaluateFilter(_ predicate: JSONPathFilter, on value: DevJSONValue) -> Bool {
        switch predicate {
        case .exists(let pathKeys):
            return resolveRelativePath(pathKeys, on: value) != nil

        case .compare(let pathKeys, let op, let rhs):
            guard let lhs = resolveRelativePath(pathKeys, on: value) else {
                return false
            }
            return compareJSONValues(lhs, op, rhs)
        }
    }

    nonisolated private func compareJSONValues(
        _ lhs: DevJSONValue,
        _ op: JSONPathCompareOp,
        _ rhs: DevJSONValue
    ) -> Bool {
        switch op {
        case .equal:
            return areJSONValuesEqualForFilter(lhs, rhs)
        case .notEqual:
            return !areJSONValuesEqualForFilter(lhs, rhs)
        case .greaterThan:
            if let l = lhs.doubleValue, let r = rhs.doubleValue { return l > r }
            if case .string(let l) = lhs, case .string(let r) = rhs { return l > r }
            return false
        case .greaterOrEqual:
            if let l = lhs.doubleValue, let r = rhs.doubleValue { return l >= r }
            if case .string(let l) = lhs, case .string(let r) = rhs { return l >= r }
            return false
        case .lessThan:
            if let l = lhs.doubleValue, let r = rhs.doubleValue { return l < r }
            if case .string(let l) = lhs, case .string(let r) = rhs { return l < r }
            return false
        case .lessOrEqual:
            if let l = lhs.doubleValue, let r = rhs.doubleValue { return l <= r }
            if case .string(let l) = lhs, case .string(let r) = rhs { return l <= r }
            return false
        }
    }

    nonisolated private func areJSONValuesEqualForFilter(_ lhs: DevJSONValue, _ rhs: DevJSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.number, .number):
            if lhs == rhs { return true }
            if let l = lhs.doubleValue, let r = rhs.doubleValue { return l == r }
            return false
        default:
            return lhs == rhs
        }
    }

    // MARK: 5. JSON -> Swift Codable & TypeScript Codegen

    nonisolated func generateModels(
        from input: String,
        options: JSONCodegenOptions = JSONCodegenOptions()
    ) throws -> String {
        let rootValue = try parseJSONValue(input)
        var generator = JSONModelGenerator(options: options)
        return generator.generate(from: rootValue)
    }
}

// MARK: - Strict RFC 8259 Parser Implementation

nonisolated private struct StrictJSONParser {
    private static let maxDepth = 512

    let bytes: [UInt8]
    var pos = 0
    var line = 1
    var col = 1

    @inline(__always)
    private static func isWS(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09
    }

    @inline(__always)
    private func peek() -> UInt8? {
        pos < bytes.count ? bytes[pos] : nil
    }

    @inline(__always)
    private mutating func advance() {
        guard pos < bytes.count else { return }
        let b = bytes[pos]
        pos += 1
        if b == 0x0A {
            line += 1
            col = 1
        } else if (b & 0xC0) != 0x80 {
            col += 1
        }
    }

    private mutating func skipWS() {
        while let b = peek(), Self.isWS(b) {
            advance()
        }
    }

    private func error(_ reason: String) -> JSONSyntaxError {
        JSONSyntaxError(line: line, column: col, reason: reason)
    }

    mutating func parseDocument() throws -> DevJSONValue {
        skipWS()
        guard peek() != nil else {
            throw error("Empty JSON input")
        }
        let value = try parseValue(depth: 0)
        skipWS()
        if peek() != nil {
            throw error("Trailing characters after top-level JSON value")
        }
        return value
    }

    private mutating func parseValue(depth: Int) throws -> DevJSONValue {
        if depth > Self.maxDepth {
            throw error("Maximum nesting depth exceeded")
        }
        skipWS()
        guard let b = peek() else {
            throw error("Unexpected end of input")
        }
        switch b {
        case 0x7B: // '{'
            return try parseObject(depth: depth + 1)
        case 0x5B: // '['
            return try parseArray(depth: depth + 1)
        case 0x22: // '"'
            return .string(try parseString())
        case 0x74: // 't'
            try expectLiteral([0x74, 0x72, 0x75, 0x65])
            return .bool(true)
        case 0x66: // 'f'
            try expectLiteral([0x66, 0x61, 0x6C, 0x73, 0x65])
            return .bool(false)
        case 0x6E: // 'n'
            try expectLiteral([0x6E, 0x75, 0x6C, 0x6C])
            return .null
        case 0x2D, 0x30...0x39:
            return .number(try parseNumber())
        default:
            throw error("Unexpected character at start of JSON value")
        }
    }

    private mutating func parseObject(depth: Int) throws -> DevJSONValue {
        advance() // '{'
        skipWS()
        var pairs: [(key: String, value: DevJSONValue)] = []
        if peek() == 0x7D { // '}'
            advance()
            return .object(pairs)
        }
        while true {
            skipWS()
            guard let b = peek() else {
                throw error("Unexpected end of input in object")
            }
            guard b == 0x22 else {
                throw error("Expected object key string")
            }
            let key = try parseString()
            skipWS()
            guard peek() == 0x3A else {
                throw error("Expected ':' after object key")
            }
            advance()
            let val = try parseValue(depth: depth)
            pairs.append((key: key, value: val))
            skipWS()
            guard let sep = peek() else {
                throw error("Unexpected end of input in object")
            }
            if sep == 0x2C { // ','
                advance()
                continue
            } else if sep == 0x7D { // '}'
                advance()
                return .object(pairs)
            } else {
                throw error("Expected ',' or '}' in object")
            }
        }
    }

    private mutating func parseArray(depth: Int) throws -> DevJSONValue {
        advance() // '['
        skipWS()
        var items: [DevJSONValue] = []
        if peek() == 0x5D { // ']'
            advance()
            return .array(items)
        }
        while true {
            let val = try parseValue(depth: depth)
            items.append(val)
            skipWS()
            guard let sep = peek() else {
                throw error("Unexpected end of input in array")
            }
            if sep == 0x2C { // ','
                advance()
                continue
            } else if sep == 0x5D { // ']'
                advance()
                return .array(items)
            } else {
                throw error("Expected ',' or ']' in array")
            }
        }
    }

    private mutating func parseString() throws -> String {
        advance() // opening '"'
        var out: [UInt8] = []
        while true {
            guard let b = peek() else {
                throw error("Unterminated string")
            }
            if b == 0x22 { // closing '"'
                advance()
                guard let decoded = String(bytes: out, encoding: .utf8) else {
                    throw error("Invalid UTF-8 sequence in string")
                }
                return decoded
            }
            if b == 0x5C { // '\'
                advance()
                guard let esc = peek() else {
                    throw error("Unterminated string escape")
                }
                switch esc {
                case 0x22: out.append(0x22); advance()
                case 0x5C: out.append(0x5C); advance()
                case 0x2F: out.append(0x2F); advance()
                case 0x62: out.append(0x08); advance()
                case 0x66: out.append(0x0C); advance()
                case 0x6E: out.append(0x0A); advance()
                case 0x72: out.append(0x0D); advance()
                case 0x74: out.append(0x09); advance()
                case 0x75: // \uXXXX
                    advance()
                    let codeUnit = try parseHex4()
                    if (0xD800...0xDBFF).contains(codeUnit) {
                        // High surrogate must be followed by \uYYYY low surrogate
                        guard peek() == 0x5C else {
                            throw error("Unpaired UTF-16 high surrogate escape")
                        }
                        advance()
                        guard peek() == 0x75 else {
                            throw error("Expected \\u low surrogate after high surrogate")
                        }
                        advance()
                        let lowUnit = try parseHex4()
                        guard (0xDC00...0xDFFF).contains(lowUnit) else {
                            throw error("Invalid UTF-16 low surrogate escape")
                        }
                        let scalarValue = 0x10000 + ((codeUnit - 0xD800) << 10) + (lowUnit - 0xDC00)
                        guard let scalar = UnicodeScalar(scalarValue) else {
                            throw error("Invalid Unicode scalar from surrogate pair")
                        }
                        out.append(contentsOf: String(scalar).utf8)
                    } else if (0xDC00...0xDFFF).contains(codeUnit) {
                        throw error("Unpaired UTF-16 low surrogate escape")
                    } else {
                        guard let scalar = UnicodeScalar(codeUnit) else {
                            throw error("Invalid Unicode escape")
                        }
                        out.append(contentsOf: String(scalar).utf8)
                    }
                default:
                    throw error("Invalid escape sequence")
                }
                continue
            }
            if b < 0x20 {
                throw error("Unescaped control character in string")
            }
            out.append(b)
            advance()
        }
    }

    private mutating func parseHex4() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let b = peek() else {
                throw error("Incomplete \\u escape")
            }
            let digit: UInt32
            switch b {
            case 0x30...0x39: digit = UInt32(b - 0x30)
            case 0x41...0x46: digit = UInt32(b - 0x41) + 10
            case 0x61...0x66: digit = UInt32(b - 0x61) + 10
            default:
                throw error("Invalid hex digit in \\u escape")
            }
            value = (value << 4) | digit
            advance()
        }
        return value
    }

    private mutating func parseNumber() throws -> String {
        let start = pos
        if peek() == 0x2D { // '-'
            advance()
        }
        guard let first = peek(), first >= 0x30, first <= 0x39 else {
            throw error("Invalid number")
        }
        if first == 0x30 {
            advance()
            if let next = peek(), next >= 0x30, next <= 0x39 {
                throw error("Leading zero in number")
            }
        } else {
            while let b = peek(), b >= 0x30, b <= 0x39 {
                advance()
            }
        }
        if peek() == 0x2E { // '.'
            advance()
            guard let frac = peek(), frac >= 0x30, frac <= 0x39 else {
                throw error("Expected digit after decimal point")
            }
            while let b = peek(), b >= 0x30, b <= 0x39 {
                advance()
            }
        }
        if let exp = peek(), exp == 0x65 || exp == 0x45 { // 'e' or 'E'
            advance()
            if let sign = peek(), sign == 0x2B || sign == 0x2D {
                advance()
            }
            guard let d = peek(), d >= 0x30, d <= 0x39 else {
                throw error("Expected exponent digits")
            }
            while let b = peek(), b >= 0x30, b <= 0x39 {
                advance()
            }
        } else if let trailing = peek(), (trailing >= 0x41 && trailing <= 0x5A) || (trailing >= 0x61 && trailing <= 0x7A) {
            throw error("Unexpected character in number")
        }
        return String(decoding: bytes[start..<pos], as: UTF8.self)
    }

    private mutating func expectLiteral(_ expected: [UInt8]) throws {
        for byte in expected {
            guard let b = peek() else {
                throw error("Incomplete literal")
            }
            guard b == byte else {
                throw error("Invalid literal")
            }
            advance()
        }
    }
}

// MARK: - JSONPath AST & Parser

nonisolated private enum JSONPathCompareOp: Sendable {
    case equal
    case notEqual
    case greaterThan
    case greaterOrEqual
    case lessThan
    case lessOrEqual
}

nonisolated private enum JSONPathFilter: Sendable {
    case exists([String])
    case compare([String], JSONPathCompareOp, DevJSONValue)
}

nonisolated private indirect enum JSONPathSegment: Sendable {
    case child(String)
    case unionKeys([String])
    case index(Int)
    case unionIndices([Int])
    case slice(start: Int?, end: Int?, step: Int)
    case wildcard
    case recursiveChild(String)
    case recursiveWildcard
    case recursiveSegment(JSONPathSegment)
    case filter(JSONPathFilter)
}

nonisolated private struct JSONPathParser {
    let chars: [Character]
    var pos = 0

    static func parse(_ expression: String) throws -> [JSONPathSegment] {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw JSONPathError.invalidSyntax("Expression cannot be empty")
        }
        var parser = JSONPathParser(chars: Array(trimmed))
        return try parser.parseAll()
    }

    private func peek(offset: Int = 0) -> Character? {
        let idx = pos + offset
        return idx < chars.count ? chars[idx] : nil
    }

    private mutating func advance() {
        if pos < chars.count { pos += 1 }
    }

    private mutating func skipWS() {
        while let ch = peek(), ch.isWhitespace { advance() }
    }

    private mutating func parseAll() throws -> [JSONPathSegment] {
        guard peek() == "$" else {
            throw JSONPathError.invalidSyntax("Expression must start with '$'")
        }
        advance()

        var segments: [JSONPathSegment] = []
        while let ch = peek() {
            if ch == "." {
                if peek(offset: 1) == "." {
                    advance()
                    advance()
                    guard let after = peek() else {
                        throw JSONPathError.invalidSyntax("Unexpected trailing '..'")
                    }
                    if after == "*" {
                        advance()
                        segments.append(.recursiveWildcard)
                    } else if after == "[" {
                        let bracket = try parseBracketSegment()
                        segments.append(.recursiveSegment(bracket))
                    } else if after == "." {
                        throw JSONPathError.invalidSyntax("Unexpected '...'")
                    } else {
                        let name = try parseDotIdentifier()
                        segments.append(.recursiveChild(name))
                    }
                } else {
                    advance()
                    guard let after = peek() else {
                        throw JSONPathError.invalidSyntax("Unexpected trailing '.'")
                    }
                    if after == "*" {
                        advance()
                        segments.append(.wildcard)
                    } else if after == "[" || after == "." {
                        throw JSONPathError.invalidSyntax("Unexpected '\(after)' after '.'")
                    } else {
                        let name = try parseDotIdentifier()
                        segments.append(.child(name))
                    }
                }
            } else if ch == "[" {
                segments.append(try parseBracketSegment())
            } else {
                throw JSONPathError.invalidSyntax("Unexpected character '\(ch)' at position \(pos)")
            }
        }

        return segments
    }

    private mutating func parseDotIdentifier() throws -> String {
        let start = pos
        while let ch = peek(), ch != ".", ch != "[", ch != "]", ch != "*", !ch.isWhitespace {
            advance()
        }
        guard pos > start else {
            throw JSONPathError.invalidSyntax("Expected property name at position \(pos)")
        }
        return String(chars[start..<pos])
    }

    private mutating func parseBracketSegment() throws -> JSONPathSegment {
        advance() // '['
        skipWS()
        guard let ch = peek() else {
            throw JSONPathError.invalidSyntax("Unclosed '['")
        }

        // Wildcard [*]
        if ch == "*" {
            advance()
            skipWS()
            guard peek() == "]" else {
                throw JSONPathError.invalidSyntax("Expected ']' after '*'")
            }
            advance()
            return .wildcard
        }

        // Filter [?(...)]
        if ch == "?" {
            advance()
            let filter = try parseFilterPredicate()
            skipWS()
            guard peek() == "]" else {
                throw JSONPathError.invalidSyntax("Expected ']' after filter predicate")
            }
            advance()
            return .filter(filter)
        }

        // Quoted key or union of quoted keys ['a'] or ['a','b']
        if ch == "'" || ch == "\"" {
            var keys: [String] = []
            while true {
                skipWS()
                guard let q = peek(), q == "'" || q == "\"" else {
                    throw JSONPathError.invalidSyntax("Expected quoted key inside brackets")
                }
                keys.append(try parseQuotedString(quote: q))
                skipWS()
                if peek() == "," {
                    advance()
                    continue
                } else if peek() == "]" {
                    advance()
                    break
                } else {
                    throw JSONPathError.invalidSyntax("Expected ',' or ']' in bracket key selector")
                }
            }
            return keys.count == 1 ? .child(keys[0]) : .unionKeys(keys)
        }

        // Array index, union of indices, or slice [start:end(:step)]
        let startIdx = pos
        while let c = peek(), c != "]" {
            advance()
        }
        guard peek() == "]" else {
            throw JSONPathError.invalidSyntax("Unclosed '['")
        }
        let rawContent = String(chars[startIdx..<pos]).trimmingCharacters(in: .whitespacesAndNewlines)
        advance() // ']'

        guard !rawContent.isEmpty else {
            throw JSONPathError.invalidSyntax("Empty bracket selector '[]'")
        }

        if rawContent.contains(":") {
            let parts = rawContent.split(separator: ":", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count == 2 || parts.count == 3 else {
                throw JSONPathError.invalidSyntax("Invalid slice syntax '[\(rawContent)]'")
            }
            let startVal: Int? = parts[0].isEmpty ? nil : Int(parts[0])
            if !parts[0].isEmpty && startVal == nil {
                throw JSONPathError.invalidSyntax("Invalid slice start '\(parts[0])'")
            }
            let endVal: Int? = parts[1].isEmpty ? nil : Int(parts[1])
            if !parts[1].isEmpty && endVal == nil {
                throw JSONPathError.invalidSyntax("Invalid slice end '\(parts[1])'")
            }
            var stepVal = 1
            if parts.count == 3 && !parts[2].isEmpty {
                guard let parsedStep = Int(parts[2]), parsedStep != 0 else {
                    throw JSONPathError.invalidSyntax("Invalid slice step '\(parts[2])'")
                }
                stepVal = parsedStep
            }
            return .slice(start: startVal, end: endVal, step: stepVal)
        }

        if rawContent.contains(",") {
            let parts = rawContent.split(separator: ",", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            var indices: [Int] = []
            for part in parts {
                guard let idx = Int(part) else {
                    throw JSONPathError.invalidSyntax("Invalid array index '\(part)'")
                }
                indices.append(idx)
            }
            return .unionIndices(indices)
        }

        guard let singleIndex = Int(rawContent) else {
            throw JSONPathError.invalidSyntax("Invalid bracket selector '[\(rawContent)]'")
        }
        return .index(singleIndex)
    }

    private mutating func parseQuotedString(quote: Character) throws -> String {
        advance() // opening quote
        var out = ""
        while let ch = peek() {
            advance()
            if ch == "\\" {
                guard let escaped = peek() else {
                    throw JSONPathError.invalidSyntax("Unterminated escape in string")
                }
                advance()
                switch escaped {
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "\\": out.append("\\")
                case "'": out.append("'")
                case "\"": out.append("\"")
                default: out.append(escaped)
                }
            } else if ch == quote {
                return out
            } else {
                out.append(ch)
            }
        }
        throw JSONPathError.invalidSyntax("Unterminated quoted string")
    }

    private mutating func parseFilterPredicate() throws -> JSONPathFilter {
        skipWS()
        let hasOuterParens: Bool
        if peek() == "(" {
            hasOuterParens = true
            advance()
            skipWS()
        } else {
            hasOuterParens = false
        }

        guard peek() == "@" else {
            throw JSONPathError.invalidSyntax("Filter predicate must reference '@'")
        }
        advance()

        var pathKeys: [String] = []
        while let ch = peek() {
            if ch == "." {
                advance()
                let start = pos
                while let c = peek(), c != ".", c != "[", c != "]", c != ")", c != "=", c != "!", c != "<", c != ">", !c.isWhitespace {
                    advance()
                }
                guard pos > start else {
                    throw JSONPathError.invalidSyntax("Expected property name in filter predicate")
                }
                pathKeys.append(String(chars[start..<pos]))
            } else if ch == "[" {
                advance()
                skipWS()
                guard let q = peek(), q == "'" || q == "\"" else {
                    throw JSONPathError.invalidSyntax("Expected quoted key in filter predicate")
                }
                let key = try parseQuotedString(quote: q)
                skipWS()
                guard peek() == "]" else {
                    throw JSONPathError.invalidSyntax("Expected ']' in filter predicate")
                }
                advance()
                pathKeys.append(key)
            } else {
                break
            }
        }

        guard !pathKeys.isEmpty else {
            throw JSONPathError.invalidSyntax("Filter predicate must specify a property path on '@'")
        }

        skipWS()

        // Existence check: [?(@.key)]
        if (hasOuterParens && peek() == ")") || (!hasOuterParens && peek() == "]") {
            if hasOuterParens { advance() }
            return .exists(pathKeys)
        }

        // Comparison operator
        let op: JSONPathCompareOp
        if peek() == "=", peek(offset: 1) == "=" {
            advance(); advance(); op = .equal
        } else if peek() == "!", peek(offset: 1) == "=" {
            advance(); advance(); op = .notEqual
        } else if peek() == ">", peek(offset: 1) == "=" {
            advance(); advance(); op = .greaterOrEqual
        } else if peek() == "<", peek(offset: 1) == "=" {
            advance(); advance(); op = .lessOrEqual
        } else if peek() == ">" {
            advance(); op = .greaterThan
        } else if peek() == "<" {
            advance(); op = .lessThan
        } else {
            throw JSONPathError.invalidSyntax("Expected comparison operator in filter predicate")
        }

        skipWS()
        let rhs = try parseFilterLiteral()
        skipWS()

        if hasOuterParens {
            guard peek() == ")" else {
                throw JSONPathError.invalidSyntax("Expected ')' to close filter predicate")
            }
            advance()
        }

        return .compare(pathKeys, op, rhs)
    }

    private mutating func parseFilterLiteral() throws -> DevJSONValue {
        guard let ch = peek() else {
            throw JSONPathError.invalidSyntax("Expected literal value in filter predicate")
        }

        if ch == "'" || ch == "\"" {
            return .string(try parseQuotedString(quote: ch))
        }

        let start = pos
        while let c = peek(), c != ")", c != "]", !c.isWhitespace {
            advance()
        }
        let token = String(chars[start..<pos])
        guard !token.isEmpty else {
            throw JSONPathError.invalidSyntax("Expected literal value in filter predicate")
        }

        switch token {
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "null": return .null
        default:
            if Double(token) != nil {
                return .number(token)
            }
            throw JSONPathError.invalidSyntax("Invalid literal '\(token)' in filter predicate")
        }
    }
}

// MARK: - JSON -> Swift Codable & TypeScript Model Generator

nonisolated private struct JSONModelGenerator {
    private indirect enum InferredType: Equatable {
        case string
        case int
        case double
        case bool
        case null
        case unknown
        case nullable(InferredType)
        case array(InferredType)
        case object(ObjectSchema)
    }

    private struct FieldSchema: Equatable {
        var jsonKey: String
        var type: InferredType
        var isOptionalFromAbsence: Bool
    }

    private struct ObjectSchema: Equatable {
        var fields: [FieldSchema]
    }

    private struct DeclaredObject {
        let name: String
        let fields: [(jsonKey: String, typeName: String, isOptionalFromAbsence: Bool, isExplicitNull: Bool)]
    }

    let options: JSONCodegenOptions
    private var usedTypeNames: Set<String> = []
    private var declarations: [DeclaredObject] = []

    init(options: JSONCodegenOptions) {
        self.options = options
    }

    mutating func generate(from value: DevJSONValue) -> String {
        let rootName = sanitizeTypeName(options.rootName, fallback: "RootModel")
        let inferred = inferType(from: value)

        switch inferred {
        case .object(let schema):
            _ = registerObject(schema, preferredName: rootName)
            return renderDeclarations(aliasLine: nil)

        case .array(let elementType):
            if case .object(let schema) = unwrapNullable(elementType) {
                let itemName = registerObject(schema, preferredName: "\(rootName)Item")
                let isNullableElem = isNullableType(elementType)
                let aliasLine: String
                switch options.language {
                case .swiftCodable:
                    let elemSwift = isNullableElem ? "\(itemName)?" : itemName
                    aliasLine = "typealias \(rootName) = [\(elemSwift)]"
                case .typeScript:
                    let elemTS = isNullableElem ? "(\(itemName) | null)" : itemName
                    aliasLine = "export type \(rootName) = \(elemTS)[];"
                }
                return renderDeclarations(aliasLine: aliasLine)
            } else {
                let typeStr = resolveTypeName(elementType, hintName: "\(rootName)Item")
                let aliasLine: String
                switch options.language {
                case .swiftCodable:
                    aliasLine = "typealias \(rootName) = [\(typeStr)]"
                case .typeScript:
                    let formatted = typeStr.contains("|") ? "(\(typeStr))[]" : "\(typeStr)[]"
                    aliasLine = "export type \(rootName) = \(formatted);"
                }
                return renderDeclarations(aliasLine: aliasLine)
            }

        default:
            let typeStr = resolveTypeName(inferred, hintName: rootName)
            switch options.language {
            case .swiftCodable:
                return "typealias \(rootName) = \(typeStr)"
            case .typeScript:
                return "export type \(rootName) = \(typeStr);"
            }
        }
    }

    private func inferType(from value: DevJSONValue) -> InferredType {
        switch value {
        case .string:
            return .string
        case .number(let lexeme):
            if !lexeme.contains("."), !lexeme.contains("e"), !lexeme.contains("E"), Int(lexeme) != nil {
                return .int
            }
            return .double
        case .bool:
            return .bool
        case .null:
            return .null
        case .array(let items):
            guard !items.isEmpty else { return .array(.unknown) }
            var merged = inferType(from: items[0])
            for item in items.dropFirst() {
                merged = mergeTypes(merged, inferType(from: item))
            }
            return .array(merged)
        case .object(let pairs):
            var fields: [FieldSchema] = []
            var seenIndices: [String: Int] = [:]
            for pair in pairs {
                let fieldType = inferType(from: pair.value)
                if let existingIdx = seenIndices[pair.key] {
                    fields[existingIdx].type = mergeTypes(fields[existingIdx].type, fieldType)
                } else {
                    seenIndices[pair.key] = fields.count
                    fields.append(FieldSchema(jsonKey: pair.key, type: fieldType, isOptionalFromAbsence: false))
                }
            }
            return .object(ObjectSchema(fields: fields))
        }
    }

    private func mergeTypes(_ lhs: InferredType, _ rhs: InferredType) -> InferredType {
        if lhs == rhs { return lhs }
        switch (lhs, rhs) {
        case (.null, .null):
            return .null
        case (.null, .nullable(let inner)), (.nullable(let inner), .null):
            return .nullable(inner)
        case (.null, let other), (let other, .null):
            return .nullable(other)
        case (.nullable(let a), .nullable(let b)):
            return .nullable(mergeTypes(a, b))
        case (.nullable(let a), let b), (let b, .nullable(let a)):
            return .nullable(mergeTypes(a, b))
        case (.int, .double), (.double, .int):
            return .double
        case (.array(let a), .array(let b)):
            return .array(mergeTypes(a, b))
        case (.object(let a), .object(let b)):
            return .object(mergeObjects(a, b))
        case (.unknown, let other), (let other, .unknown):
            return other
        default:
            return .unknown
        }
    }

    private func mergeObjects(_ a: ObjectSchema, _ b: ObjectSchema) -> ObjectSchema {
        var mergedFields: [FieldSchema] = []
        let bMap = Dictionary(uniqueKeysWithValues: b.fields.map { ($0.jsonKey, $0) })
        let aKeys = Set(a.fields.map(\.jsonKey))

        for fieldA in a.fields {
            if let fieldB = bMap[fieldA.jsonKey] {
                mergedFields.append(
                    FieldSchema(
                        jsonKey: fieldA.jsonKey,
                        type: mergeTypes(fieldA.type, fieldB.type),
                        isOptionalFromAbsence: fieldA.isOptionalFromAbsence || fieldB.isOptionalFromAbsence
                    )
                )
            } else {
                mergedFields.append(
                    FieldSchema(
                        jsonKey: fieldA.jsonKey,
                        type: fieldA.type,
                        isOptionalFromAbsence: true
                    )
                )
            }
        }

        for fieldB in b.fields where !aKeys.contains(fieldB.jsonKey) {
            mergedFields.append(
                FieldSchema(
                    jsonKey: fieldB.jsonKey,
                    type: fieldB.type,
                    isOptionalFromAbsence: true
                )
            )
        }

        return ObjectSchema(fields: mergedFields)
    }

    private func unwrapNullable(_ type: InferredType) -> InferredType {
        if case .nullable(let inner) = type { return inner }
        return type
    }

    private func isNullableType(_ type: InferredType) -> Bool {
        if case .nullable = type { return true }
        return false
    }

    private mutating func allocateTypeName(_ preferred: String) -> String {
        let base = sanitizeTypeName(preferred, fallback: "Model")
        if !usedTypeNames.contains(base) {
            usedTypeNames.insert(base)
            return base
        }
        var suffix = 2
        while usedTypeNames.contains("\(base)\(suffix)") {
            suffix += 1
        }
        let unique = "\(base)\(suffix)"
        usedTypeNames.insert(unique)
        return unique
    }

    private mutating func registerObject(_ schema: ObjectSchema, preferredName: String) -> String {
        let name = allocateTypeName(preferredName)
        let placeholderIndex = declarations.count
        declarations.append(DeclaredObject(name: name, fields: []))

        var resolvedFields: [(jsonKey: String, typeName: String, isOptionalFromAbsence: Bool, isExplicitNull: Bool)] = []
        for field in schema.fields {
            let childHint = pascalCase(from: field.jsonKey)
            let isExplicitNull: Bool
            let resolvedTypeName: String

            switch field.type {
            case .null:
                isExplicitNull = true
                resolvedTypeName = options.language == .swiftCodable ? "String" : "null"
            case .nullable(let inner):
                isExplicitNull = true
                resolvedTypeName = resolveTypeName(inner, hintName: childHint)
            default:
                isExplicitNull = false
                resolvedTypeName = resolveTypeName(field.type, hintName: childHint)
            }

            resolvedFields.append((
                jsonKey: field.jsonKey,
                typeName: resolvedTypeName,
                isOptionalFromAbsence: field.isOptionalFromAbsence,
                isExplicitNull: isExplicitNull
            ))
        }

        declarations[placeholderIndex] = DeclaredObject(name: name, fields: resolvedFields)
        return name
    }

    private mutating func resolveTypeName(_ type: InferredType, hintName: String) -> String {
        switch type {
        case .string:
            return options.language == .swiftCodable ? "String" : "string"
        case .int:
            return options.language == .swiftCodable ? "Int" : "number"
        case .double:
            return options.language == .swiftCodable ? "Double" : "number"
        case .bool:
            return options.language == .swiftCodable ? "Bool" : "boolean"
        case .null:
            return options.language == .swiftCodable ? "String?" : "null"
        case .unknown:
            return options.language == .swiftCodable ? "String" : "unknown"
        case .nullable(let inner):
            let innerStr = resolveTypeName(inner, hintName: hintName)
            switch options.language {
            case .swiftCodable:
                return innerStr.hasSuffix("?") ? innerStr : "\(innerStr)?"
            case .typeScript:
                return innerStr == "null" ? "null" : "\(innerStr) | null"
            }
        case .array(let element):
            let singularHint = singularize(hintName)
            let elemStr = resolveTypeName(element, hintName: singularHint)
            switch options.language {
            case .swiftCodable:
                return "[\(elemStr)]"
            case .typeScript:
                return elemStr.contains("|") ? "(\(elemStr))[]" : "\(elemStr)[]"
            }
        case .object(let schema):
            return registerObject(schema, preferredName: hintName)
        }
    }

    private func renderDeclarations(aliasLine: String?) -> String {
        var blocks: [String] = []
        if let aliasLine {
            blocks.append(aliasLine)
        }
        for decl in declarations {
            switch options.language {
            case .swiftCodable:
                blocks.append(renderSwiftStruct(decl))
            case .typeScript:
                blocks.append(renderTypeScriptInterface(decl))
            }
        }
        return blocks.joined(separator: "\n\n")
    }

    private func renderSwiftStruct(_ decl: DeclaredObject) -> String {
        let conformance = options.makeSwiftSendable ? "Codable, Sendable" : "Codable"
        let keyword = options.useSwiftLet ? "let" : "var"
        var lines: [String] = ["struct \(decl.name): \(conformance) {"]

        var usedPropNames: Set<String> = []
        var codingKeyEntries: [(escapedProp: String, rawProp: String, jsonKey: String)] = []
        var needsCodingKeys = false

        for field in decl.fields {
            let baseProp = camelCase(from: field.jsonKey)
            var rawProp = baseProp
            var suffix = 2
            while usedPropNames.contains(rawProp) {
                rawProp = "\(baseProp)\(suffix)"
                suffix += 1
            }
            usedPropNames.insert(rawProp)

            let escapedProp = escapeSwiftKeywordIfNeeded(rawProp)
            let isOpt = options.allOptional || field.isOptionalFromAbsence || field.isExplicitNull
            let finalType: String
            if isOpt && !field.typeName.hasSuffix("?") {
                finalType = "\(field.typeName)?"
            } else {
                finalType = field.typeName
            }

            lines.append("    \(keyword) \(escapedProp): \(finalType)")
            codingKeyEntries.append((escapedProp: escapedProp, rawProp: rawProp, jsonKey: field.jsonKey))
            if rawProp != field.jsonKey {
                needsCodingKeys = true
            }
        }

        if needsCodingKeys && !codingKeyEntries.isEmpty {
            lines.append("")
            lines.append("    enum CodingKeys: String, CodingKey {")
            for entry in codingKeyEntries {
                if entry.rawProp == entry.jsonKey {
                    lines.append("        case \(entry.escapedProp)")
                } else {
                    let escapedKey = entry.jsonKey
                        .replacingOccurrences(of: "\\", with: "\\\\")
                        .replacingOccurrences(of: "\"", with: "\\\"")
                    lines.append("        case \(entry.escapedProp) = \"\(escapedKey)\"")
                }
            }
            lines.append("    }")
        }

        lines.append("}")
        return lines.joined(separator: "\n")
    }

    private func renderTypeScriptInterface(_ decl: DeclaredObject) -> String {
        var lines: [String] = ["export interface \(decl.name) {"]
        for field in decl.fields {
            let propName = formatTypeScriptPropertyName(field.jsonKey)
            let isOptionalMark = (options.allOptional || field.isOptionalFromAbsence) ? "?" : ""
            let finalType: String
            if field.isExplicitNull && field.typeName != "null" && !field.typeName.hasSuffix("| null") {
                finalType = "\(field.typeName) | null"
            } else {
                finalType = field.typeName
            }
            lines.append("    \(propName)\(isOptionalMark): \(finalType);")
        }
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    private func formatTypeScriptPropertyName(_ key: String) -> String {
        if isValidJSIdentifier(key) {
            return key
        }
        let escaped = key
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private func isValidJSIdentifier(_ key: String) -> Bool {
        guard let first = key.unicodeScalars.first else { return false }
        let fv = first.value
        let validStart = (fv >= 0x41 && fv <= 0x5A) || (fv >= 0x61 && fv <= 0x7A) || fv == 0x5F || fv == 0x24
        guard validStart else { return false }
        for scalar in key.unicodeScalars.dropFirst() {
            let v = scalar.value
            let validCont = (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) || (v >= 0x30 && v <= 0x39) || v == 0x5F || v == 0x24
            if !validCont { return false }
        }
        return true
    }

    private func splitIdentifierWords(_ raw: String) -> [String] {
        var words: [String] = []
        var current = ""
        for ch in raw {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                words.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            words.append(current)
        }
        return words
    }

    private func pascalCase(from raw: String) -> String {
        let words = splitIdentifierWords(raw)
        guard !words.isEmpty else { return "Model" }
        var joined = ""
        for word in words {
            if let first = word.first {
                joined.append(String(first).uppercased())
                joined.append(String(word.dropFirst()))
            }
        }
        return sanitizeTypeName(joined, fallback: "Model")
    }

    private func camelCase(from raw: String) -> String {
        let words = splitIdentifierWords(raw)
        guard !words.isEmpty else { return "field" }
        var result = ""
        for (index, word) in words.enumerated() {
            if index == 0 {
                if word == word.uppercased() {
                    result.append(word.lowercased())
                } else if let first = word.first {
                    result.append(String(first).lowercased())
                    result.append(String(word.dropFirst()))
                }
            } else if let first = word.first {
                if word == word.uppercased() && word.count > 1 {
                    result.append(String(first).uppercased())
                    result.append(String(word.dropFirst()).lowercased())
                } else {
                    result.append(String(first).uppercased())
                    result.append(String(word.dropFirst()))
                }
            }
        }
        if let first = result.first, first.isNumber {
            return "_\(result)"
        }
        return result.isEmpty ? "field" : result
    }

    private func sanitizeTypeName(_ raw: String, fallback: String) -> String {
        let cleaned = raw.filter { $0.isLetter || $0.isNumber || $0 == "_" }
        guard let first = cleaned.first else { return fallback }
        if first.isNumber {
            return "_\(cleaned)"
        }
        return String(first).uppercased() + String(cleaned.dropFirst())
    }

    private func singularize(_ name: String) -> String {
        if name.count > 4 && name.hasSuffix("ies") {
            return String(name.dropLast(3)) + "y"
        }
        if name.count > 3 && name.hasSuffix("ses") {
            return String(name.dropLast(2))
        }
        if name.count > 2 && name.hasSuffix("s")
            && !name.hasSuffix("ss")
            && !name.hasSuffix("us")
            && !name.hasSuffix("is") {
            return String(name.dropLast())
        }
        return "\(name)Item"
    }

    private static let swiftReservedKeywords: Set<String> = [
        "associatedtype", "class", "deinit", "enum", "extension", "fileprivate",
        "func", "import", "init", "inout", "internal", "let", "open", "operator",
        "private", "precedencegroup", "protocol", "public", "rethrows", "static",
        "struct", "subscript", "typealias", "var", "break", "case", "catch",
        "continue", "default", "defer", "do", "else", "fallthrough", "for",
        "guard", "if", "in", "repeat", "return", "throw", "switch", "where",
        "while", "as", "false", "is", "nil", "self", "Self", "super", "throws",
        "true", "try", "Type", "Protocol", "Any", "type"
    ]

    private func escapeSwiftKeywordIfNeeded(_ name: String) -> String {
        if Self.swiftReservedKeywords.contains(name) {
            return "`\(name)`"
        }
        return name
    }
}
