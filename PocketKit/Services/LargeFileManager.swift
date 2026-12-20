//
//  LargeFileManager.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/13/26.
//

import Foundation

/// Large-file byte buffer + streaming export + line index + search.
/// Everything here is `nonisolated` in spirit and runs off `@MainActor` on
/// detached tasks. The <25 MB Standard Mode path never touches this type.
final class LargeFileManager: @unchecked Sendable {
    nonisolated static let shared = LargeFileManager()
    private nonisolated init() {}

    struct DocumentBuffer: Sendable {
        let bytes: Data
        let byteCount: Int
    }

    nonisolated static let threshold: Int = 25 * 1024 * 1024
    nonisolated static let maxWindowBytes: Int = 250 * 1024
    nonisolated static let maxWindowLines: Int = 10_000

    /// Maps a file into memory safely (no duplicate `String` materialization).
    nonisolated func loadFile(at url: URL) throws -> DocumentBuffer {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return DocumentBuffer(bytes: data, byteCount: data.count)
    }

    /// Streams already-produced UTF-8 bytes to disk in 64 KB chunks.
    nonisolated func streamToDisk(bytes: [UInt8], to url: URL) throws {
        let stream = try openOutputStream(at: url)
        defer { stream.close() }
        let chunkSize = 64 * 1024
        var offset = 0
        while offset < bytes.count {
            try Task.checkCancellation()
            let size = min(chunkSize, bytes.count - offset)
            let slice = ContiguousArray(bytes[offset ..< offset + size])
            try write(slice, to: stream)
            offset += size
        }
    }

    /// Streams a produced output string's UTF-8 bytes in 64 KB chunks —
    /// the `String` is walked once without being re-materialized as `Data`.
    nonisolated func streamToDisk(string: String, to url: URL) throws {
        let stream = try openOutputStream(at: url)
        defer { stream.close() }
        var buffer: ContiguousArray<UInt8> = []
        buffer.reserveCapacity(64 * 1024)
        var sinceCheck = 0
        for b in string.utf8 {
            buffer.append(b)
            sinceCheck += 1
            if sinceCheck >= 1_048_576 {
                sinceCheck = 0
                try Task.checkCancellation()
            }
            if buffer.count >= 64 * 1024 {
                try write(buffer, to: stream)
                buffer.removeAll(keepingCapacity: true)
            }
        }
        if !buffer.isEmpty { try write(buffer, to: stream) }
    }

    nonisolated private func openOutputStream(at url: URL) throws -> OutputStream {
        guard let stream = OutputStream(url: url, append: false) else {
            throw NSError(domain: "LargeFileManager", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot open output stream for \(url.lastPathComponent)"])
        }
        stream.open()
        return stream
    }

    nonisolated private func write(_ chunk: ContiguousArray<UInt8>, to stream: OutputStream) throws {
        let count = chunk.count
        guard count > 0 else { return }
        var written = 0
        while written < count {
            let n = chunk.withUnsafeBytes { ptr -> Int in
                let base = ptr.baseAddress!.assumingMemoryBound(to: UInt8.self).advanced(by: written)
                return stream.write(base, maxLength: count - written)
            }
            if n < 0 {
                throw stream.streamError ?? NSError(domain: "LargeFileManager", code: 3, userInfo: nil)
            }
            if n == 0 {
                throw NSError(domain: "LargeFileManager", code: 4,
                              userInfo: [NSLocalizedDescriptionKey: "Output stream wrote 0 bytes"])
            }
            written += n
        }
    }

    // MARK: - Line index (compact [UInt32] newline byte offsets)

    /// `offsets[0] == 0`; each subsequent entry is the byte offset right
    /// after a `\n`. `offsets.count` == logical line count.
    nonisolated func generateLineOffsets(bytes: Data) async throws -> [UInt32] {
        var offsets: [UInt32] = [0]
        offsets.reserveCapacity(1 + bytes.count / 64)
        var lastCheck = 0
        for (index, byte) in bytes.enumerated() {
            if byte == 0x0A { offsets.append(UInt32(index + 1)) }
            if index - lastCheck >= 1_048_576 {
                lastCheck = index
                try Task.checkCancellation()
            }
        }
        return offsets
    }

    /// 1-based line for a byte offset via binary search — O(log n).
    nonisolated func line(forByteOffset offset: Int, in offsets: [UInt32]) -> Int {
        guard !offsets.isEmpty else { return 1 }
        var low = 0
        var high = offsets.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if Int(offsets[mid]) <= offset { low = mid + 1 } else { high = mid - 1 }
        }
        return max(1, low)
    }

    /// 1-based column (in bytes) of `offset` within its line.
    nonisolated func column(forByteOffset offset: Int, line: Int, in offsets: [UInt32]) -> Int {
        guard line >= 1, line <= offsets.count else { return 1 }
        return offset - Int(offsets[line - 1]) + 1
    }

    // MARK: - Search (off-main-thread, cooperative cancellation)

    enum SearchMode: String, Sendable, CaseIterable {
        case all = "All"
        case keys = "Keys"
        case values = "Values"
    }

    struct SearchMatch: Identifiable, Sendable {
        let id: Int
        let byteOffset: Int
        let length: Int
        let line: Int
        let column: Int
    }

    /// Byte-level search over `bytes` for literal UTF-8 `queryBytes`.
    /// - `all`: every literal occurrence.
    /// - `keys`: occurrences inside a JSON string immediately followed by
    ///   optional whitespace and `:`.
    /// - `values`: occurrences inside a value string (not a key), or a
    ///   non-string token following `:`, `,`, or `[`.
    /// A single string-aware pre-pass classifies key vs value string ranges.
    nonisolated func search(bytes: Data, queryBytes: [UInt8], mode: SearchMode,
                            lineOffsets: [UInt32]) async throws -> [SearchMatch] {
        guard !queryBytes.isEmpty, bytes.count >= queryBytes.count else { return [] }
        let arr = [UInt8](bytes)
        let n = arr.count
        let m = queryBytes.count

        var keyRanges: [(start: Int, end: Int)] = []
        var valueStringRanges: [(start: Int, end: Int)] = []
        var lastCheck = 0
        var i = 0
        while i < n {
            if i - lastCheck >= 1_048_576 {
                lastCheck = i
                try Task.checkCancellation()
            }
            if arr[i] == 0x22 { // '"'
                let start = i
                i += 1
                while i < n {
                    if arr[i] == 0x5C { i += 2; continue }
                    if arr[i] == 0x22 { break }
                    i += 1
                }
                let end = min(i + 1, n)
                var j = end
                while j < n, arr[j] == 0x20 || arr[j] == 0x09 || arr[j] == 0x0A || arr[j] == 0x0D { j += 1 }
                if j < n, arr[j] == 0x3A {
                    keyRanges.append((start, end))
                } else {
                    valueStringRanges.append((start, end))
                }
                i = end
            } else {
                i += 1
            }
        }

        func inRanges(_ pos: Int, _ ranges: [(start: Int, end: Int)]) -> Bool {
            var lo = 0, hi = ranges.count - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                if pos < ranges[mid].start { hi = mid - 1 }
                else if pos >= ranges[mid].end { lo = mid + 1 }
                else { return true }
            }
            return false
        }

        func prevSignificant(_ pos: Int) -> UInt8? {
            var p = pos - 1
            while p >= 0 {
                let b = arr[p]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { p -= 1; continue }
                return b
            }
            return nil
        }

        var matches: [SearchMatch] = []
        var pos = 0
        let limit = n - m
        while pos <= limit {
            if pos - lastCheck >= 1_048_576 {
                lastCheck = pos
                try Task.checkCancellation()
            }
            var equal = true
            var k = 0
            while k < m {
                if arr[pos + k] != queryBytes[k] { equal = false; break }
                k += 1
            }
            if equal {
                let keep: Bool
                switch mode {
                case .all:
                    keep = true
                case .keys:
                    keep = inRanges(pos, keyRanges)
                case .values:
                    if inRanges(pos, valueStringRanges) {
                        keep = true
                    } else if inRanges(pos, keyRanges) {
                        keep = false
                    } else if let prev = prevSignificant(pos) {
                        keep = prev == 0x3A || prev == 0x2C || prev == 0x5B
                    } else {
                        keep = false
                    }
                }
                if keep {
                    let ln = line(forByteOffset: pos, in: lineOffsets)
                    let col = column(forByteOffset: pos, line: ln, in: lineOffsets)
                    matches.append(SearchMatch(id: matches.count, byteOffset: pos,
                                               length: m, line: ln, column: col))
                }
                pos += max(1, m)
            } else {
                pos += 1
            }
        }
        return matches
    }

    // MARK: - Dual-capped window slicing (<=10,000 lines AND <=250 KB)

    /// Returns the preview `String` + byte range for the window starting at
    /// 0-based `lineIndex0`. Caps at BOTH `maxWindowLines` and
    /// `maxWindowBytes`, snapping to a line boundary — except a single
    /// over-cap line, which is cut at the byte cap (UTF-8 repaired).
    nonisolated func windowSlice(bytes: Data, lineOffsets: [UInt32],
                                 startingAtLine lineIndex0: Int)
        -> (text: String, range: Range<Int>, startLine: Int, endLine: Int) {
        let total = bytes.count
        guard total > 0, !lineOffsets.isEmpty else { return ("", 0..<0, 1, 1) }
        let startLine0 = min(max(0, lineIndex0), lineOffsets.count - 1)
        let startByte = Int(lineOffsets[startLine0])

        var endLine0 = min(lineOffsets.count - 1, startLine0 + Self.maxWindowLines - 1)
        var endByte = (endLine0 + 1 < lineOffsets.count) ? Int(lineOffsets[endLine0 + 1]) : total
        if endByte - startByte > Self.maxWindowBytes {
            var lo = startLine0
            var hi = endLine0
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                let midEnd = (mid + 1 < lineOffsets.count) ? Int(lineOffsets[mid + 1]) : total
                if midEnd - startByte <= Self.maxWindowBytes { lo = mid } else { hi = mid - 1 }
            }
            endLine0 = lo
            let lineEnd = (endLine0 + 1 < lineOffsets.count) ? Int(lineOffsets[endLine0 + 1]) : total
            endByte = (lineEnd - startByte > Self.maxWindowBytes)
                ? startByte + Self.maxWindowBytes : lineEnd
        }
        let sliceData = bytes.subdata(in: startByte ..< endByte)
        let text = String(decoding: sliceData, as: UTF8.self)
        return (text, startByte ..< endByte, startLine0 + 1, endLine0 + 1)
    }
}
