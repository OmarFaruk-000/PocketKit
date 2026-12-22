//
//  DevDiffService.swift
//  PocketKit
//
//  Standalone, 100% offline, zero-dependency Diff Inspector engine:
//  - Line-level Myers diff with side-by-side alignment and word/token inline highlights
//  - Standard unified diff patch generator
//  - Semantic JSON diff (key-order independent, numeric equivalence, optional multiset arrays)
//

import Foundation

// MARK: - Text Diff Options & Models

nonisolated struct TextDiffOptions: Equatable, Sendable {
    var ignoreWhitespace: Bool
    var ignoreCase: Bool
    var trimTrailingWhitespace: Bool
    var contextLines: Int

    init(
        ignoreWhitespace: Bool = false,
        ignoreCase: Bool = false,
        trimTrailingWhitespace: Bool = false,
        contextLines: Int = 3
    ) {
        self.ignoreWhitespace = ignoreWhitespace
        self.ignoreCase = ignoreCase
        self.trimTrailingWhitespace = trimTrailingWhitespace
        self.contextLines = contextLines
    }
}

nonisolated enum InlineDiffSegmentKind: String, Equatable, Sendable {
    case unchanged
    case removed
    case added
}

nonisolated struct InlineDiffSegment: Identifiable, Equatable, Sendable {
    let id: Int
    let kind: InlineDiffSegmentKind
    let text: String

    init(id: Int, kind: InlineDiffSegmentKind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}

nonisolated enum DiffLineKind: String, Equatable, Sendable {
    case unchanged
    case removed
    case added
    case modified
}

nonisolated struct SideBySideDiffRow: Identifiable, Equatable, Sendable {
    let id: Int
    let kind: DiffLineKind
    let leftLineNumber: Int?
    let rightLineNumber: Int?
    let leftText: String?
    let rightText: String?
    let leftInlineSegments: [InlineDiffSegment]
    let rightInlineSegments: [InlineDiffSegment]

    init(
        id: Int,
        kind: DiffLineKind,
        leftLineNumber: Int?,
        rightLineNumber: Int?,
        leftText: String?,
        rightText: String?,
        leftInlineSegments: [InlineDiffSegment] = [],
        rightInlineSegments: [InlineDiffSegment] = []
    ) {
        self.id = id
        self.kind = kind
        self.leftLineNumber = leftLineNumber
        self.rightLineNumber = rightLineNumber
        self.leftText = leftText
        self.rightText = rightText
        self.leftInlineSegments = leftInlineSegments
        self.rightInlineSegments = rightInlineSegments
    }
}

nonisolated struct TextDiffSummary: Equatable, Sendable {
    let addedLines: Int
    let removedLines: Int
    let modifiedLines: Int
    let unchangedLines: Int

    var isIdentical: Bool {
        addedLines == 0 && removedLines == 0 && modifiedLines == 0
    }

    init(
        addedLines: Int,
        removedLines: Int,
        modifiedLines: Int,
        unchangedLines: Int
    ) {
        self.addedLines = addedLines
        self.removedLines = removedLines
        self.modifiedLines = modifiedLines
        self.unchangedLines = unchangedLines
    }
}

nonisolated struct TextDiffResult: Equatable, Sendable {
    let rows: [SideBySideDiffRow]
    let unifiedPatch: String
    let summary: TextDiffSummary

    init(
        rows: [SideBySideDiffRow],
        unifiedPatch: String,
        summary: TextDiffSummary
    ) {
        self.rows = rows
        self.unifiedPatch = unifiedPatch
        self.summary = summary
    }
}

// MARK: - Semantic JSON Diff Models

nonisolated enum SemanticJSONDiffKind: String, Equatable, Sendable {
    case added
    case removed
    case modified
    case typeChanged
}

nonisolated struct SemanticJSONDiffEntry: Identifiable, Equatable, Sendable {
    var id: String { "\(path)::\(kind.rawValue)" }
    let path: String
    let kind: SemanticJSONDiffKind
    let leftValue: String?
    let rightValue: String?

    init(
        path: String,
        kind: SemanticJSONDiffKind,
        leftValue: String?,
        rightValue: String?
    ) {
        self.path = path
        self.kind = kind
        self.leftValue = leftValue
        self.rightValue = rightValue
    }
}

nonisolated struct SemanticJSONDiffOptions: Equatable, Sendable {
    var ignoreArrayOrder: Bool
    var numericEquivalence: Bool

    init(
        ignoreArrayOrder: Bool = false,
        numericEquivalence: Bool = true
    ) {
        self.ignoreArrayOrder = ignoreArrayOrder
        self.numericEquivalence = numericEquivalence
    }
}

nonisolated struct SemanticJSONDiffResult: Equatable, Sendable {
    let entries: [SemanticJSONDiffEntry]
    let addedCount: Int
    let removedCount: Int
    let modifiedCount: Int
    let typeChangedCount: Int

    var isSemanticallyEqual: Bool {
        entries.isEmpty
    }

    init(
        entries: [SemanticJSONDiffEntry],
        addedCount: Int,
        removedCount: Int,
        modifiedCount: Int,
        typeChangedCount: Int
    ) {
        self.entries = entries
        self.addedCount = addedCount
        self.removedCount = removedCount
        self.modifiedCount = modifiedCount
        self.typeChangedCount = typeChangedCount
    }
}

// MARK: - Diff Inspector Service

nonisolated final class DevDiffService: Sendable {
    nonisolated static let shared = DevDiffService()

    /// Upper bound on Myers edit distance before falling back to linear hunk emission
    /// so extremely large, completely unrelated inputs never exhaust memory.
    private static let maxMyersEditDistance = 2500

    nonisolated init() {}

    // MARK: 1. Text Diff Engine

    nonisolated func diffText(
        left: String,
        right: String,
        options: TextDiffOptions = TextDiffOptions(),
        leftLabel: String = "Original",
        rightLabel: String = "Modified"
    ) -> TextDiffResult {
        let leftLines = splitNormalizedLines(left)
        let rightLines = splitNormalizedLines(right)

        if leftLines.isEmpty && rightLines.isEmpty {
            return TextDiffResult(
                rows: [],
                unifiedPatch: "",
                summary: TextDiffSummary(
                    addedLines: 0,
                    removedLines: 0,
                    modifiedLines: 0,
                    unchangedLines: 0
                )
            )
        }

        let leftKeys = leftLines.map { normalizeLineForComparison($0, options: options) }
        let rightKeys = rightLines.map { normalizeLineForComparison($0, options: options) }

        let editOps = computeMyersDiff(leftKeys, rightKeys, maxD: Self.maxMyersEditDistance)

        var rows: [SideBySideDiffRow] = []
        rows.reserveCapacity(max(leftLines.count, rightLines.count))

        var unifiedEntries: [UnifiedEntry] = []
        unifiedEntries.reserveCapacity(editOps.count)

        var addedLines = 0
        var removedLines = 0
        var modifiedLines = 0
        var unchangedLines = 0

        var pendingRemoved: [Int] = []
        var pendingAdded: [Int] = []

        func flushPendingChanges() {
            guard !pendingRemoved.isEmpty || !pendingAdded.isEmpty else { return }

            for leftIdx in pendingRemoved {
                unifiedEntries.append(.remove(leftLine: leftIdx + 1, text: leftLines[leftIdx]))
            }
            for rightIdx in pendingAdded {
                unifiedEntries.append(.add(rightLine: rightIdx + 1, text: rightLines[rightIdx]))
            }

            let pairCount = min(pendingRemoved.count, pendingAdded.count)
            for idx in 0..<pairCount {
                let leftIdx = pendingRemoved[idx]
                let rightIdx = pendingAdded[idx]
                let leftText = leftLines[leftIdx]
                let rightText = rightLines[rightIdx]
                let (leftSegments, rightSegments) = computeInlineDiff(
                    left: leftText,
                    right: rightText,
                    options: options
                )
                rows.append(
                    SideBySideDiffRow(
                        id: rows.count,
                        kind: .modified,
                        leftLineNumber: leftIdx + 1,
                        rightLineNumber: rightIdx + 1,
                        leftText: leftText,
                        rightText: rightText,
                        leftInlineSegments: leftSegments,
                        rightInlineSegments: rightSegments
                    )
                )
                modifiedLines += 1
            }

            if pendingRemoved.count > pairCount {
                for idx in pairCount..<pendingRemoved.count {
                    let leftIdx = pendingRemoved[idx]
                    rows.append(
                        SideBySideDiffRow(
                            id: rows.count,
                            kind: .removed,
                            leftLineNumber: leftIdx + 1,
                            rightLineNumber: nil,
                            leftText: leftLines[leftIdx],
                            rightText: nil
                        )
                    )
                    removedLines += 1
                }
            }

            if pendingAdded.count > pairCount {
                for idx in pairCount..<pendingAdded.count {
                    let rightIdx = pendingAdded[idx]
                    rows.append(
                        SideBySideDiffRow(
                            id: rows.count,
                            kind: .added,
                            leftLineNumber: nil,
                            rightLineNumber: rightIdx + 1,
                            leftText: nil,
                            rightText: rightLines[rightIdx]
                        )
                    )
                    addedLines += 1
                }
            }

            pendingRemoved.removeAll(keepingCapacity: true)
            pendingAdded.removeAll(keepingCapacity: true)
        }

        for op in editOps {
            switch op {
            case .equal(let leftIdx, let rightIdx):
                flushPendingChanges()
                rows.append(
                    SideBySideDiffRow(
                        id: rows.count,
                        kind: .unchanged,
                        leftLineNumber: leftIdx + 1,
                        rightLineNumber: rightIdx + 1,
                        leftText: leftLines[leftIdx],
                        rightText: rightLines[rightIdx]
                    )
                )
                unifiedEntries.append(
                    .context(
                        leftLine: leftIdx + 1,
                        rightLine: rightIdx + 1,
                        text: leftLines[leftIdx]
                    )
                )
                unchangedLines += 1

            case .delete(let leftIdx):
                pendingRemoved.append(leftIdx)

            case .insert(let rightIdx):
                pendingAdded.append(rightIdx)
            }
        }
        flushPendingChanges()

        let summary = TextDiffSummary(
            addedLines: addedLines,
            removedLines: removedLines,
            modifiedLines: modifiedLines,
            unchangedLines: unchangedLines
        )

        let unifiedPatch = summary.isIdentical
            ? ""
            : buildUnifiedPatch(
                entries: unifiedEntries,
                contextLines: max(0, options.contextLines),
                leftLabel: leftLabel,
                rightLabel: rightLabel
            )

        return TextDiffResult(
            rows: rows,
            unifiedPatch: unifiedPatch,
            summary: summary
        )
    }

    // MARK: 2. Semantic JSON Diff Engine

    nonisolated func diffJSON(
        left: String,
        right: String,
        options: SemanticJSONDiffOptions = SemanticJSONDiffOptions()
    ) throws -> SemanticJSONDiffResult {
        let jsonService = DeveloperToolService.shared
        let leftValue = try jsonService.parseJSONValue(left)
        let rightValue = try jsonService.parseJSONValue(right)

        var entries: [SemanticJSONDiffEntry] = []
        compareJSONValues(
            left: leftValue,
            right: rightValue,
            path: "$",
            options: options,
            into: &entries
        )

        var addedCount = 0
        var removedCount = 0
        var modifiedCount = 0
        var typeChangedCount = 0

        for entry in entries {
            switch entry.kind {
            case .added:
                addedCount += 1
            case .removed:
                removedCount += 1
            case .modified:
                modifiedCount += 1
            case .typeChanged:
                typeChangedCount += 1
            }
        }

        return SemanticJSONDiffResult(
            entries: entries,
            addedCount: addedCount,
            removedCount: removedCount,
            modifiedCount: modifiedCount,
            typeChangedCount: typeChangedCount
        )
    }

    // MARK: - Private Text Diff Helpers

    private enum EditOp {
        case equal(left: Int, right: Int)
        case delete(left: Int)
        case insert(right: Int)
    }

    private enum UnifiedEntry {
        case context(leftLine: Int, rightLine: Int, text: String)
        case remove(leftLine: Int, text: String)
        case add(rightLine: Int, text: String)

        var isChange: Bool {
            switch self {
            case .context: return false
            case .remove, .add: return true
            }
        }
    }

    private func splitNormalizedLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // Drop a single trailing newline terminator so "a\nb\n" and "a\nb" both represent ["a", "b"],
        // while preserving "\n" as [""] and "a\n\n" as ["a", ""].
        if lines.count > 1 && lines.last == "" {
            lines.removeLast()
        }
        return lines
    }

    private func normalizeLineForComparison(_ line: String, options: TextDiffOptions) -> String {
        var result = line
        if options.ignoreWhitespace {
            var collapsed = String.UnicodeScalarView()
            collapsed.reserveCapacity(result.unicodeScalars.count)
            var inWhitespace = false
            var hasNonWhitespace = false
            for scalar in result.unicodeScalars {
                if scalar.properties.isWhitespace {
                    if hasNonWhitespace {
                        inWhitespace = true
                    }
                } else {
                    if inWhitespace {
                        collapsed.append(" ")
                        inWhitespace = false
                    }
                    collapsed.append(scalar)
                    hasNonWhitespace = true
                }
            }
            result = String(collapsed)
        } else if options.trimTrailingWhitespace {
            var scalars = Array(result.unicodeScalars)
            while let last = scalars.last, last.properties.isWhitespace {
                scalars.removeLast()
            }
            result = String(String.UnicodeScalarView(scalars))
        }

        if options.ignoreCase {
            result = result.lowercased()
        }
        return result
    }

    /// Computes a deterministic minimal edit script using Myers O((N + M)D) diff,
    /// stripping common prefix/suffix first and falling back cleanly if edit distance exceeds `maxD`.
    private func computeMyersDiff<T: Equatable>(_ a: [T], _ b: [T], maxD: Int) -> [EditOp] {
        let totalA = a.count
        let totalB = b.count

        // Fast-path common prefix & suffix trimming.
        var prefix = 0
        let minCount = min(totalA, totalB)
        while prefix < minCount && a[prefix] == b[prefix] {
            prefix += 1
        }

        var suffix = 0
        let maxSuffix = minCount - prefix
        while suffix < maxSuffix && a[totalA - 1 - suffix] == b[totalB - 1 - suffix] {
            suffix += 1
        }

        let midACount = totalA - prefix - suffix
        let midBCount = totalB - prefix - suffix

        var result: [EditOp] = []
        result.reserveCapacity(totalA + totalB)

        for idx in 0..<prefix {
            result.append(.equal(left: idx, right: idx))
        }

        if midACount == 0 {
            for idx in 0..<midBCount {
                result.append(.insert(right: prefix + idx))
            }
        } else if midBCount == 0 {
            for idx in 0..<midACount {
                result.append(.delete(left: prefix + idx))
            }
        } else {
            let maxEdit = min(midACount + midBCount, maxD)
            let offset = maxEdit
            var v = Array(repeating: 0, count: 2 * maxEdit + 1)
            var trace: [[Int]] = []
            trace.reserveCapacity(min(maxEdit + 1, 256))

            var foundD: Int? = nil

            outer: for d in 0...maxEdit {
                for k in stride(from: -d, through: d, by: 2) {
                    var x: Int
                    if d == 0 {
                        x = 0
                    } else if k == -d || (k != d && v[k - 1 + offset] < v[k + 1 + offset]) {
                        x = v[k + 1 + offset]
                    } else {
                        x = v[k - 1 + offset] + 1
                    }

                    var y = x - k
                    while x < midACount && y < midBCount && a[prefix + x] == b[prefix + y] {
                        x += 1
                        y += 1
                    }

                    v[k + offset] = x
                    if x >= midACount && y >= midBCount {
                        foundD = d
                        break outer
                    }
                }
                trace.append(Array(v[(offset - d)...(offset + d)]))
            }

            if let finalD = foundD {
                var midOps: [EditOp] = []
                midOps.reserveCapacity(midACount + midBCount)

                var x = midACount
                var y = midBCount

                for d in stride(from: finalD, through: 1, by: -1) {
                    let prev = trace[d - 1]
                    let prevOffset = d - 1
                    let k = x - y

                    let prevK: Int
                    if k == -d || (k != d && prev[k - 1 + prevOffset] < prev[k + 1 + prevOffset]) {
                        prevK = k + 1
                    } else {
                        prevK = k - 1
                    }

                    let prevX = prev[prevK + prevOffset]
                    let prevY = prevX - prevK

                    while x > prevX && y > prevY {
                        midOps.append(.equal(left: prefix + x - 1, right: prefix + y - 1))
                        x -= 1
                        y -= 1
                    }

                    if x == prevX {
                        midOps.append(.insert(right: prefix + prevY))
                    } else {
                        midOps.append(.delete(left: prefix + prevX))
                    }

                    x = prevX
                    y = prevY
                }

                while x > 0 && y > 0 {
                    midOps.append(.equal(left: prefix + x - 1, right: prefix + y - 1))
                    x -= 1
                    y -= 1
                }

                result.append(contentsOf: midOps.reversed())
            } else {
                // Edit distance exceeded maxD: emit deterministic linear fallback without OOM.
                for idx in 0..<midACount {
                    result.append(.delete(left: prefix + idx))
                }
                for idx in 0..<midBCount {
                    result.append(.insert(right: prefix + idx))
                }
            }
        }

        for idx in 0..<suffix {
            result.append(.equal(left: totalA - suffix + idx, right: totalB - suffix + idx))
        }

        return result
    }

    private func computeInlineDiff(
        left: String,
        right: String,
        options: TextDiffOptions
    ) -> (left: [InlineDiffSegment], right: [InlineDiffSegment]) {
        let leftTokens = tokenizeForInlineDiff(left)
        let rightTokens = tokenizeForInlineDiff(right)

        let leftKeys = leftTokens.map { token in
            options.ignoreCase ? token.lowercased() : token
        }
        let rightKeys = rightTokens.map { token in
            options.ignoreCase ? token.lowercased() : token
        }

        let ops = computeMyersDiff(leftKeys, rightKeys, maxD: 512)

        var leftRaw: [(InlineDiffSegmentKind, String)] = []
        var rightRaw: [(InlineDiffSegmentKind, String)] = []

        for op in ops {
            switch op {
            case .equal(let leftIdx, let rightIdx):
                leftRaw.append((.unchanged, leftTokens[leftIdx]))
                rightRaw.append((.unchanged, rightTokens[rightIdx]))
            case .delete(let leftIdx):
                leftRaw.append((.removed, leftTokens[leftIdx]))
            case .insert(let rightIdx):
                rightRaw.append((.added, rightTokens[rightIdx]))
            }
        }

        return (coalesceInlineSegments(leftRaw), coalesceInlineSegments(rightRaw))
    }

    private func tokenizeForInlineDiff(_ line: String) -> [String] {
        guard !line.isEmpty else { return [] }
        var tokens: [String] = []
        var current = ""
        var currentKind: Int = 0 // 1 = word, 2 = whitespace, 3 = punctuation

        for ch in line {
            let kind: Int
            if ch.isLetter || ch.isNumber || ch == "_" {
                kind = 1
            } else if ch.isWhitespace {
                kind = 2
            } else {
                kind = 3
            }

            if kind == 3 {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
                tokens.append(String(ch))
                currentKind = 0
            } else if kind == currentKind {
                current.append(ch)
            } else {
                if !current.isEmpty {
                    tokens.append(current)
                }
                current = String(ch)
                currentKind = kind
            }
        }

        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }

    private func coalesceInlineSegments(
        _ raw: [(InlineDiffSegmentKind, String)]
    ) -> [InlineDiffSegment] {
        var result: [InlineDiffSegment] = []
        result.reserveCapacity(raw.count)

        for (kind, text) in raw {
            if let last = result.last, last.kind == kind {
                result[result.count - 1] = InlineDiffSegment(
                    id: last.id,
                    kind: kind,
                    text: last.text + text
                )
            } else {
                result.append(InlineDiffSegment(id: result.count, kind: kind, text: text))
            }
        }
        return result
    }

    private func buildUnifiedPatch(
        entries: [UnifiedEntry],
        contextLines: Int,
        leftLabel: String,
        rightLabel: String
    ) -> String {
        let changeIndices = entries.indices.filter { entries[$0].isChange }
        guard !changeIndices.isEmpty else { return "" }

        // Merge overlapping or adjacent hunk index ranges.
        var ranges: [ClosedRange<Int>] = []
        for changeIdx in changeIndices {
            let start = max(0, changeIdx - contextLines)
            let end = min(entries.count - 1, changeIdx + contextLines)
            if let last = ranges.last, start <= last.upperBound + 1 {
                ranges[ranges.count - 1] = last.lowerBound...max(last.upperBound, end)
            } else {
                ranges.append(start...end)
            }
        }

        var outputLines: [String] = [
            "--- \(leftLabel)",
            "+++ \(rightLabel)"
        ]

        for range in ranges {
            var leftStart: Int?
            var rightStart: Int?
            var leftCount = 0
            var rightCount = 0

            for idx in range {
                switch entries[idx] {
                case .context(let l, let r, _):
                    if leftStart == nil { leftStart = l }
                    if rightStart == nil { rightStart = r }
                    leftCount += 1
                    rightCount += 1
                case .remove(let l, _):
                    if leftStart == nil { leftStart = l }
                    leftCount += 1
                case .add(let r, _):
                    if rightStart == nil { rightStart = r }
                    rightCount += 1
                }
            }

            // When one side has 0 lines in a hunk (e.g. pure insertion/deletion with 0 context),
            // anchor the start line to the last line seen before the hunk (or 0 at start of file).
            let resolvedLeftStart: Int
            if let s = leftStart {
                resolvedLeftStart = s
            } else {
                resolvedLeftStart = lastLeftLineBefore(index: range.lowerBound, in: entries)
            }

            let resolvedRightStart: Int
            if let s = rightStart {
                resolvedRightStart = s
            } else {
                resolvedRightStart = lastRightLineBefore(index: range.lowerBound, in: entries)
            }

            outputLines.append("@@ -\(resolvedLeftStart),\(leftCount) +\(resolvedRightStart),\(rightCount) @@")

            for idx in range {
                switch entries[idx] {
                case .context(_, _, let text):
                    outputLines.append(" \(text)")
                case .remove(_, let text):
                    outputLines.append("-\(text)")
                case .add(_, let text):
                    outputLines.append("+\(text)")
                }
            }
        }

        return outputLines.joined(separator: "\n")
    }

    private func lastLeftLineBefore(index: Int, in entries: [UnifiedEntry]) -> Int {
        var idx = index - 1
        while idx >= 0 {
            switch entries[idx] {
            case .context(let l, _, _), .remove(let l, _):
                return l
            case .add:
                idx -= 1
            }
        }
        return 0
    }

    private func lastRightLineBefore(index: Int, in entries: [UnifiedEntry]) -> Int {
        var idx = index - 1
        while idx >= 0 {
            switch entries[idx] {
            case .context(_, let r, _), .add(let r, _):
                return r
            case .remove:
                idx -= 1
            }
        }
        return 0
    }

    // MARK: - Private Semantic JSON Diff Helpers

    private func compareJSONValues(
        left: DevJSONValue,
        right: DevJSONValue,
        path: String,
        options: SemanticJSONDiffOptions,
        into entries: inout [SemanticJSONDiffEntry]
    ) {
        switch (left, right) {
        case (.object(let leftPairs), .object(let rightPairs)):
            var leftMap: [String: DevJSONValue] = [:]
            leftMap.reserveCapacity(leftPairs.count)
            for pair in leftPairs {
                leftMap[pair.key] = pair.value
            }

            var rightMap: [String: DevJSONValue] = [:]
            rightMap.reserveCapacity(rightPairs.count)
            for pair in rightPairs {
                rightMap[pair.key] = pair.value
            }

            let allKeys = Set(leftMap.keys).union(rightMap.keys).sorted()
            for key in allKeys {
                let childPath = formatJSONPathChild(parent: path, key: key)
                switch (leftMap[key], rightMap[key]) {
                case (let lVal?, let rVal?):
                    compareJSONValues(
                        left: lVal,
                        right: rVal,
                        path: childPath,
                        options: options,
                        into: &entries
                    )
                case (let lVal?, nil):
                    entries.append(
                        SemanticJSONDiffEntry(
                            path: childPath,
                            kind: .removed,
                            leftValue: formatCompactJSON(lVal),
                            rightValue: nil
                        )
                    )
                case (nil, let rVal?):
                    entries.append(
                        SemanticJSONDiffEntry(
                            path: childPath,
                            kind: .added,
                            leftValue: nil,
                            rightValue: formatCompactJSON(rVal)
                        )
                    )
                case (nil, nil):
                    break
                }
            }

        case (.array(let leftItems), .array(let rightItems)):
            if options.ignoreArrayOrder {
                compareJSONArraysUnordered(
                    leftItems: leftItems,
                    rightItems: rightItems,
                    path: path,
                    options: options,
                    into: &entries
                )
            } else {
                let maxCount = max(leftItems.count, rightItems.count)
                for idx in 0..<maxCount {
                    let childPath = "\(path)[\(idx)]"
                    if idx < leftItems.count && idx < rightItems.count {
                        compareJSONValues(
                            left: leftItems[idx],
                            right: rightItems[idx],
                            path: childPath,
                            options: options,
                            into: &entries
                        )
                    } else if idx < leftItems.count {
                        entries.append(
                            SemanticJSONDiffEntry(
                                path: childPath,
                                kind: .removed,
                                leftValue: formatCompactJSON(leftItems[idx]),
                                rightValue: nil
                            )
                        )
                    } else {
                        entries.append(
                            SemanticJSONDiffEntry(
                                path: childPath,
                                kind: .added,
                                leftValue: nil,
                                rightValue: formatCompactJSON(rightItems[idx])
                            )
                        )
                    }
                }
            }

        case (.string(let l), .string(let r)):
            if l != r {
                entries.append(
                    SemanticJSONDiffEntry(
                        path: path,
                        kind: .modified,
                        leftValue: formatCompactJSON(left),
                        rightValue: formatCompactJSON(right)
                    )
                )
            }

        case (.number(let l), .number(let r)):
            if !areJSONNumbersEqual(l, r, numericEquivalence: options.numericEquivalence) {
                entries.append(
                    SemanticJSONDiffEntry(
                        path: path,
                        kind: .modified,
                        leftValue: l,
                        rightValue: r
                    )
                )
            }

        case (.bool(let l), .bool(let r)):
            if l != r {
                entries.append(
                    SemanticJSONDiffEntry(
                        path: path,
                        kind: .modified,
                        leftValue: l ? "true" : "false",
                        rightValue: r ? "true" : "false"
                    )
                )
            }

        case (.null, .null):
            break

        default:
            entries.append(
                SemanticJSONDiffEntry(
                    path: path,
                    kind: .typeChanged,
                    leftValue: formatCompactJSON(left),
                    rightValue: formatCompactJSON(right)
                )
            )
        }
    }

    private func compareJSONArraysUnordered(
        leftItems: [DevJSONValue],
        rightItems: [DevJSONValue],
        path: String,
        options: SemanticJSONDiffOptions,
        into entries: inout [SemanticJSONDiffEntry]
    ) {
        // Group right indices by canonical semantic signature for fast multiset matching.
        var rightBuckets: [String: [Int]] = [:]
        rightBuckets.reserveCapacity(rightItems.count)
        for (idx, item) in rightItems.enumerated() {
            let signature = canonicalSignature(for: item, options: options)
            rightBuckets[signature, default: []].append(idx)
        }

        var rightMatched = Array(repeating: false, count: rightItems.count)
        var unmatchedLeft: [Int] = []

        for (leftIdx, leftItem) in leftItems.enumerated() {
            let signature = canonicalSignature(for: leftItem, options: options)
            var matched = false
            if let candidates = rightBuckets[signature] {
                for rightIdx in candidates where !rightMatched[rightIdx] {
                    if areJSONValuesSemanticallyEqual(leftItem, rightItems[rightIdx], options: options) {
                        rightMatched[rightIdx] = true
                        matched = true
                        break
                    }
                }
            }
            if !matched {
                unmatchedLeft.append(leftIdx)
            }
        }

        for leftIdx in unmatchedLeft {
            entries.append(
                SemanticJSONDiffEntry(
                    path: "\(path)[\(leftIdx)]",
                    kind: .removed,
                    leftValue: formatCompactJSON(leftItems[leftIdx]),
                    rightValue: nil
                )
            )
        }

        for (rightIdx, rightItem) in rightItems.enumerated() where !rightMatched[rightIdx] {
            entries.append(
                SemanticJSONDiffEntry(
                    path: "\(path)[\(rightIdx)]",
                    kind: .added,
                    leftValue: nil,
                    rightValue: formatCompactJSON(rightItem)
                )
            )
        }
    }

    private func areJSONValuesSemanticallyEqual(
        _ lhs: DevJSONValue,
        _ rhs: DevJSONValue,
        options: SemanticJSONDiffOptions
    ) -> Bool {
        var diffs: [SemanticJSONDiffEntry] = []
        compareJSONValues(left: lhs, right: rhs, path: "$", options: options, into: &diffs)
        return diffs.isEmpty
    }

    private func canonicalSignature(
        for value: DevJSONValue,
        options: SemanticJSONDiffOptions
    ) -> String {
        switch value {
        case .object(let pairs):
            var map: [String: DevJSONValue] = [:]
            map.reserveCapacity(pairs.count)
            for pair in pairs {
                map[pair.key] = pair.value
            }
            let sortedKeys = map.keys.sorted()
            let parts = sortedKeys.map { key -> String in
                let escapedKey = formatCompactJSON(.string(key))
                let valSig = canonicalSignature(for: map[key] ?? .null, options: options)
                return "\(escapedKey):\(valSig)"
            }
            return "{\(parts.joined(separator: ","))}"

        case .array(let items):
            var parts = items.map { canonicalSignature(for: $0, options: options) }
            if options.ignoreArrayOrder {
                parts.sort()
            }
            return "[\(parts.joined(separator: ","))]"

        case .string:
            return formatCompactJSON(value)

        case .number(let lexeme):
            if options.numericEquivalence {
                return canonicalNumberKey(lexeme)
            }
            return "N:\(lexeme)"

        case .bool(let flag):
            return flag ? "true" : "false"

        case .null:
            return "null"
        }
    }

    private func areJSONNumbersEqual(
        _ lhs: String,
        _ rhs: String,
        numericEquivalence: Bool
    ) -> Bool {
        if lhs == rhs { return true }
        guard numericEquivalence else { return false }

        let posixLocale = Locale(identifier: "en_US_POSIX")
        if let leftDecimal = Decimal(string: lhs, locale: posixLocale),
           let rightDecimal = Decimal(string: rhs, locale: posixLocale),
           !leftDecimal.isNaN,
           !rightDecimal.isNaN {
            return leftDecimal == rightDecimal
        }

        if let leftDouble = Double(lhs), let rightDouble = Double(rhs) {
            return leftDouble == rightDouble
        }

        return false
    }

    private func canonicalNumberKey(_ lexeme: String) -> String {
        let posixLocale = Locale(identifier: "en_US_POSIX")
        if var dec = Decimal(string: lexeme, locale: posixLocale), !dec.isNaN {
            if dec == 0 { return "N:0" }
            NSDecimalCompact(&dec)
            return "N:\(NSDecimalNumber(decimal: dec).stringValue)"
        }
        if let dbl = Double(lexeme) {
            if dbl == 0 { return "N:0" }
            return "N:\(dbl)"
        }
        return "N:\(lexeme)"
    }

    private func formatCompactJSON(_ value: DevJSONValue) -> String {
        DeveloperToolService.shared.serializeJSONValueCompact(value, sortKeys: true)
    }

    private func formatJSONPathChild(parent: String, key: String) -> String {
        if isSimpleJSONPathIdentifier(key) {
            return "\(parent).\(key)"
        }
        let escaped = key
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\(parent)[\"\(escaped)\"]"
    }

    private func isSimpleJSONPathIdentifier(_ key: String) -> Bool {
        guard let first = key.unicodeScalars.first else { return false }
        let fv = first.value
        let validStart = (fv >= 0x41 && fv <= 0x5A)
            || (fv >= 0x61 && fv <= 0x7A)
            || fv == 0x5F
            || fv == 0x24
        guard validStart else { return false }

        for scalar in key.unicodeScalars.dropFirst() {
            let v = scalar.value
            let validCont = (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
                || (v >= 0x30 && v <= 0x39)
                || v == 0x5F
                || v == 0x24
            if !validCont { return false }
        }
        return true
    }
}
