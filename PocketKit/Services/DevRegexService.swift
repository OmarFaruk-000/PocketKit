import Foundation

struct RegexFlags: Equatable, Hashable, Codable, Sendable {
    var caseInsensitive: Bool = false
    var multiline: Bool = false
    var dotMatchesNewlines: Bool = false
    var allowCommentsAndWhitespace: Bool = false

    nonisolated init(
        caseInsensitive: Bool = false,
        multiline: Bool = false,
        dotMatchesNewlines: Bool = false,
        allowCommentsAndWhitespace: Bool = false
    ) {
        self.caseInsensitive = caseInsensitive
        self.multiline = multiline
        self.dotMatchesNewlines = dotMatchesNewlines
        self.allowCommentsAndWhitespace = allowCommentsAndWhitespace
    }

    nonisolated var nsOptions: NSRegularExpression.Options {
        var options: NSRegularExpression.Options = []
        if caseInsensitive {
            options.insert(.caseInsensitive)
        }
        if multiline {
            options.insert(.anchorsMatchLines)
        }
        if dotMatchesNewlines {
            options.insert(.dotMatchesLineSeparators)
        }
        if allowCommentsAndWhitespace {
            options.insert(.allowCommentsAndWhitespace)
        }
        return options
    }

    nonisolated var flagString: String {
        var flags = ""
        if caseInsensitive { flags.append("i") }
        if multiline { flags.append("m") }
        if dotMatchesNewlines { flags.append("s") }
        if allowCommentsAndWhitespace { flags.append("x") }
        return flags
    }
}

struct RegexCaptureGroup: Identifiable, Equatable, Sendable {
    let id: Int
    let index: Int
    let name: String?
    let text: String?
    let utf16Location: Int?
    let utf16Length: Int?

    nonisolated init(
        id: Int,
        index: Int,
        name: String?,
        text: String?,
        utf16Location: Int?,
        utf16Length: Int?
    ) {
        self.id = id
        self.index = index
        self.name = name
        self.text = text
        self.utf16Location = utf16Location
        self.utf16Length = utf16Length
    }

    nonisolated var nsRange: NSRange? {
        guard let utf16Location, let utf16Length else {
            return nil
        }
        return NSRange(location: utf16Location, length: utf16Length)
    }
}

struct RegexMatchItem: Identifiable, Equatable, Sendable {
    let id: Int
    let matchIndex: Int
    let fullMatch: String
    let utf16Location: Int
    let utf16Length: Int
    let line: Int
    let column: Int
    let groups: [RegexCaptureGroup]

    nonisolated init(
        id: Int,
        matchIndex: Int,
        fullMatch: String,
        utf16Location: Int,
        utf16Length: Int,
        line: Int,
        column: Int,
        groups: [RegexCaptureGroup]
    ) {
        self.id = id
        self.matchIndex = matchIndex
        self.fullMatch = fullMatch
        self.utf16Location = utf16Location
        self.utf16Length = utf16Length
        self.line = line
        self.column = column
        self.groups = groups
    }

    nonisolated var nsRange: NSRange {
        NSRange(location: utf16Location, length: utf16Length)
    }
}

struct RegexExecutionResult: Equatable, Sendable {
    let pattern: String
    let flags: RegexFlags
    let matches: [RegexMatchItem]
    let matchCount: Int
    let isTruncated: Bool
    let elapsedMilliseconds: Double
    let replacedText: String?

    nonisolated init(
        pattern: String,
        flags: RegexFlags,
        matches: [RegexMatchItem],
        matchCount: Int,
        isTruncated: Bool,
        elapsedMilliseconds: Double,
        replacedText: String?
    ) {
        self.pattern = pattern
        self.flags = flags
        self.matches = matches
        self.matchCount = matchCount
        self.isTruncated = isTruncated
        self.elapsedMilliseconds = elapsedMilliseconds
        self.replacedText = replacedText
    }
}

struct RegexPatternPreset: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let pattern: String
    let flags: RegexFlags
    let description: String
    let sampleText: String

    nonisolated init(
        id: String,
        name: String,
        category: String,
        pattern: String,
        flags: RegexFlags,
        description: String,
        sampleText: String
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.pattern = pattern
        self.flags = flags
        self.description = description
        self.sampleText = sampleText
    }
}

enum DevRegexError: Error, LocalizedError, Equatable, Sendable {
    case emptyPattern
    case invalidPattern(String)
    case cancelled

    nonisolated var errorDescription: String? {
        switch self {
        case .emptyPattern:
            return "Regular expression pattern cannot be empty."
        case .invalidPattern(let reason):
            return "Invalid regular expression: \(reason)"
        case .cancelled:
            return "Regular expression evaluation was cancelled."
        }
    }
}

final class DevRegexService: Sendable {
    nonisolated static let shared = DevRegexService()

    nonisolated init() {}

    nonisolated static let presets: [RegexPatternPreset] = [
        RegexPatternPreset(
            id: "email",
            name: "Email Address",
            category: "Web",
            pattern: #"(?<user>[A-Za-z0-9._%+\-]+)@(?<domain>[A-Za-z0-9.\-]+\.[A-Za-z]{2,})"#,
            flags: RegexFlags(),
            description: "Matches standard email addresses with named user and domain capture groups.",
            sampleText: "Contact support@pocketkit.dev or dev.team+alerts@example.co.uk for assistance."
        ),
        RegexPatternPreset(
            id: "url",
            name: "HTTP/HTTPS URL",
            category: "Web",
            pattern: #"(?<scheme>https?)://(?<host>[A-Za-z0-9.\-]+(?::\d+)?)(?<path>/[^\s]*)?"#,
            flags: RegexFlags(caseInsensitive: true),
            description: "Matches HTTP and HTTPS URLs with scheme, host, and optional path groups.",
            sampleText: "Docs: https://developer.apple.com/documentation/foundation\nLocal: http://localhost:8080/api/v1/health"
        ),
        RegexPatternPreset(
            id: "ipv4",
            name: "IPv4 Address",
            category: "Networking",
            pattern: #"\b(?<o1>25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.(?<o2>25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.(?<o3>25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.(?<o4>25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\b"#,
            flags: RegexFlags(),
            description: "Matches valid IPv4 addresses (0-255 per octet) and captures each octet.",
            sampleText: "Gateway 192.168.1.1 routed traffic to 10.0.0.42 (invalid 999.1.2.3 ignored)."
        ),
        RegexPatternPreset(
            id: "iso8601-date",
            name: "ISO-8601 Date",
            category: "Date & Time",
            pattern: #"\b(?<year>\d{4})-(?<month>0[1-9]|1[0-2])-(?<day>0[1-9]|[12]\d|3[01])(?:T(?<time>\d{2}:\d{2}:\d{2}(?:\.\d+)?)(?<tz>Z|[+\-]\d{2}:\d{2}))?\b"#,
            flags: RegexFlags(),
            description: "Matches ISO-8601 dates with optional time and UTC/offset timezone.",
            sampleText: "Release: 2026-12-23\nUTC: 2026-12-23T18:45:00Z\nOffset: 2026-12-23T00:45:00+06:00"
        ),
        RegexPatternPreset(
            id: "semver",
            name: "Semantic Version",
            category: "Engineering",
            pattern: #"\bv?(?<major>0|[1-9]\d*)\.(?<minor>0|[1-9]\d*)\.(?<patch>0|[1-9]\d*)(?:-(?<prerelease>[0-9A-Za-z.\-]+))?(?:\+(?<build>[0-9A-Za-z.\-]+))?\b"#,
            flags: RegexFlags(),
            description: "Matches SemVer strings with major, minor, patch, prerelease, and build metadata.",
            sampleText: "Upgraded PocketKit from v0.3.2 to 0.4.0-beta.1+build.42"
        ),
        RegexPatternPreset(
            id: "hex-color",
            name: "Hex Color",
            category: "Design",
            pattern: #"#(?<hex>[0-9A-Fa-f]{8}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{3})\b"#,
            flags: RegexFlags(),
            description: "Matches 3-, 6-, and 8-digit CSS/UI hexadecimal color values.",
            sampleText: "Palette: primary #0A84FF, accent #FF9F0A, surface #1C1C1ECC, short #FFF"
        ),
        RegexPatternPreset(
            id: "uuid",
            name: "UUID",
            category: "Identifiers",
            pattern: #"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}\b"#,
            flags: RegexFlags(),
            description: "Matches RFC 9562 / RFC 4122 UUID strings (versions 1 through 8).",
            sampleText: "request_id=550e8400-e29b-41d4-a716-446655440000\ntrace_id=0193a8b2-7c4d-7e20-9a1b-3f5c8d9e0a12"
        ),
        RegexPatternPreset(
            id: "key-value",
            name: "Key-Value Pair",
            category: "Config",
            pattern: #"^(?<key>[A-Za-z_][A-Za-z0-9_.\-]*)\s*=\s*(?<value>.+)$"#,
            flags: RegexFlags(multiline: true),
            description: "Matches environment or INI-style key=value lines.",
            sampleText: "APP_ENV=production\nLOG_LEVEL = debug\nAPI_TIMEOUT_MS=3000"
        ),
        RegexPatternPreset(
            id: "markdown-link",
            name: "Markdown Link",
            category: "Text",
            pattern: #"\[(?<label>[^\]]+)\]\((?<url>https?://[^)\s]+)\)"#,
            flags: RegexFlags(),
            description: "Extracts Markdown inline links into named label and URL capture groups.",
            sampleText: "Read the [Swift Docs](https://www.swift.org/documentation/) or visit [Apple Developer](https://developer.apple.com)."
        ),
        RegexPatternPreset(
            id: "log-line",
            name: "Log Timestamp & Level",
            category: "Logs",
            pattern: #"^\[(?<timestamp>\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}(?:\.\d+)?Z?)\]\s+(?<level>TRACE|DEBUG|INFO|WARN|ERROR|FATAL)\s+(?<message>.+)$"#,
            flags: RegexFlags(multiline: true),
            description: "Parses structured log lines into timestamp, severity level, and message.",
            sampleText: "[2026-12-23 00:45:00.120] INFO  Server listening on :8080\n[2026-12-23 00:45:04.881] ERROR Connection pool exhausted"
        )
    ]

    nonisolated func validatePattern(
        _ pattern: String,
        flags: RegexFlags = RegexFlags()
    ) -> Result<Void, DevRegexError> {
        guard !pattern.isEmpty else {
            return .failure(.emptyPattern)
        }
        do {
            _ = try NSRegularExpression(pattern: pattern, options: flags.nsOptions)
            return .success(())
        } catch {
            return .failure(.invalidPattern(error.localizedDescription))
        }
    }

    nonisolated func extractNamedGroupOrder(from pattern: String) -> [Int: String] {
        let scalars = Array(pattern.unicodeScalars)
        let count = scalars.count
        var index = 0
        var groupIndex = 0
        var inCharClass = false
        var charClassStart = -1
        var namedGroups: [Int: String] = [:]

        while index < count {
            let scalar = scalars[index]

            // Handle backslash escapes and \Q...\E literal spans
            if scalar == "\\" {
                if index + 1 < count, scalars[index + 1] == "Q" {
                    index += 2
                    while index + 1 < count {
                        if scalars[index] == "\\" && scalars[index + 1] == "E" {
                            index += 2
                            break
                        }
                        index += 1
                    }
                    continue
                }
                index += 2
                continue
            }

            // Inside [...] character class, skip parentheses until matching ]
            if inCharClass {
                // Skip POSIX classes such as [:alpha:] inside [...]
                if scalar == "[", index + 1 < count, scalars[index + 1] == ":" {
                    index += 2
                    while index + 1 < count {
                        if scalars[index] == ":" && scalars[index + 1] == "]" {
                            index += 2
                            break
                        }
                        index += 1
                    }
                    continue
                }

                // A ']' immediately after '[' or '[^' is literal in regex character classes
                let isLiteralLeadingClose: Bool
                if index == charClassStart + 1 {
                    isLiteralLeadingClose = true
                } else if index == charClassStart + 2, scalars[charClassStart + 1] == "^" {
                    isLiteralLeadingClose = true
                } else {
                    isLiteralLeadingClose = false
                }

                if scalar == "]" && !isLiteralLeadingClose {
                    inCharClass = false
                }
                index += 1
                continue
            }

            if scalar == "[" {
                inCharClass = true
                charClassStart = index
                index += 1
                continue
            }

            if scalar == "(" {
                if index + 1 < count, scalars[index + 1] == "?" {
                    if index + 2 < count {
                        let marker = scalars[index + 2]

                        // Inline comment (?#...)
                        if marker == "#" {
                            index += 3
                            while index < count {
                                if scalars[index] == "\\" {
                                    index += 2
                                    continue
                                }
                                if scalars[index] == ")" {
                                    index += 1
                                    break
                                }
                                index += 1
                            }
                            continue
                        }

                        // Named capture group (?<name>...) vs lookbehind (?<=...) / (?<!...)
                        if marker == "<", index + 3 < count {
                            let afterAngle = scalars[index + 3]
                            if afterAngle != "=" && afterAngle != "!" {
                                var nameEnd = index + 3
                                var nameScalars: [UnicodeScalar] = []
                                var foundClose = false

                                while nameEnd < count {
                                    let ch = scalars[nameEnd]
                                    if ch == ">" {
                                        foundClose = true
                                        break
                                    }
                                    nameScalars.append(ch)
                                    nameEnd += 1
                                }

                                if foundClose && !nameScalars.isEmpty {
                                    groupIndex += 1
                                    var name = ""
                                    name.unicodeScalars.append(contentsOf: nameScalars)
                                    namedGroups[groupIndex] = name
                                    index = nameEnd + 1
                                    continue
                                }
                            }
                        }
                    }

                    // Non-capturing (?:...), lookahead (?=...), (?!...), atomic (?>...), inline flags (?i)
                    index += 2
                    continue
                } else {
                    // Standard unnamed capturing group
                    groupIndex += 1
                    index += 1
                    continue
                }
            }

            index += 1
        }

        return namedGroups
    }

    nonisolated func evaluate(
        pattern: String,
        in text: String,
        flags: RegexFlags = RegexFlags(),
        replacementTemplate: String? = nil,
        maxMatches: Int = 1_000
    ) throws -> RegexExecutionResult {
        guard !pattern.isEmpty else {
            throw DevRegexError.emptyPattern
        }

        if Task.isCancelled {
            throw DevRegexError.cancelled
        }

        let clock = ContinuousClock()
        let startInstant = clock.now

        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern, options: flags.nsOptions)
        } catch {
            throw DevRegexError.invalidPattern(error.localizedDescription)
        }

        let namedGroups = extractNamedGroupOrder(from: pattern)
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let lineStartOffsets = buildLineStartUTF16Offsets(for: text)
        let effectiveMaxMatches = max(0, maxMatches)

        var matches: [RegexMatchItem] = []
        var isTruncated = false
        var wasCancelled = false

        regex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, stop in
            if Task.isCancelled {
                wasCancelled = true
                stop.pointee = true
                return
            }

            guard let result else {
                return
            }

            if matches.count >= effectiveMaxMatches {
                isTruncated = true
                stop.pointee = true
                return
            }

            let matchIndex = matches.count
            let matchRange = result.range
            let fullMatch = nsText.substring(with: matchRange)
            let location = lineAndColumn(
                forUTF16Offset: matchRange.location,
                lineStartOffsets: lineStartOffsets
            )

            var captureGroups: [RegexCaptureGroup] = []
            if result.numberOfRanges > 1 {
                captureGroups.reserveCapacity(result.numberOfRanges - 1)
                for groupIndex in 1..<result.numberOfRanges {
                    let groupRange = result.range(at: groupIndex)
                    let groupName = namedGroups[groupIndex]
                    if groupRange.location != NSNotFound {
                        let groupText = nsText.substring(with: groupRange)
                        captureGroups.append(
                            RegexCaptureGroup(
                                id: groupIndex,
                                index: groupIndex,
                                name: groupName,
                                text: groupText,
                                utf16Location: groupRange.location,
                                utf16Length: groupRange.length
                            )
                        )
                    } else {
                        captureGroups.append(
                            RegexCaptureGroup(
                                id: groupIndex,
                                index: groupIndex,
                                name: groupName,
                                text: nil,
                                utf16Location: nil,
                                utf16Length: nil
                            )
                        )
                    }
                }
            }

            matches.append(
                RegexMatchItem(
                    id: matchIndex,
                    matchIndex: matchIndex,
                    fullMatch: fullMatch,
                    utf16Location: matchRange.location,
                    utf16Length: matchRange.length,
                    line: location.line,
                    column: location.column,
                    groups: captureGroups
                )
            )
        }

        if wasCancelled || Task.isCancelled {
            throw DevRegexError.cancelled
        }

        let replacedText: String?
        if let replacementTemplate {
            if Task.isCancelled {
                throw DevRegexError.cancelled
            }
            replacedText = regex.stringByReplacingMatches(
                in: text,
                options: [],
                range: fullRange,
                withTemplate: replacementTemplate
            )
        } else {
            replacedText = nil
        }

        let elapsed = startInstant.duration(to: clock.now)
        let elapsedMilliseconds =
            Double(elapsed.components.seconds) * 1_000.0
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0

        return RegexExecutionResult(
            pattern: pattern,
            flags: flags,
            matches: matches,
            matchCount: matches.count,
            isTruncated: isTruncated,
            elapsedMilliseconds: elapsedMilliseconds,
            replacedText: replacedText
        )
    }

    nonisolated func evaluateAsync(
        pattern: String,
        in text: String,
        flags: RegexFlags = RegexFlags(),
        replacementTemplate: String? = nil,
        maxMatches: Int = 1_000
    ) async throws -> RegexExecutionResult {
        let service = self
        let workerTask = Task.detached(priority: .userInitiated) {
            try service.evaluate(
                pattern: pattern,
                in: text,
                flags: flags,
                replacementTemplate: replacementTemplate,
                maxMatches: maxMatches
            )
        }

        return try await withTaskCancellationHandler {
            try await workerTask.value
        } onCancel: {
            workerTask.cancel()
        }
    }

    // MARK: - Line Index Helpers

    private nonisolated func buildLineStartUTF16Offsets(for text: String) -> [Int] {
        var offsets: [Int] = [0]
        let utf16 = text.utf16
        var offset = 0
        var iterator = utf16.makeIterator()
        var current = iterator.next()

        while let unit = current {
            let next = iterator.next()
            if unit == 0x0A { // \n
                offsets.append(offset + 1)
            } else if unit == 0x0D { // \r (handle standalone \r; \r\n records on \n)
                if next != 0x0A {
                    offsets.append(offset + 1)
                }
            }
            offset += 1
            current = next
        }

        return offsets
    }

    private nonisolated func lineAndColumn(
        forUTF16Offset offset: Int,
        lineStartOffsets: [Int]
    ) -> (line: Int, column: Int) {
        let clampedOffset = max(0, offset)
        var low = 0
        var high = lineStartOffsets.count - 1
        var lineIndex = 0

        while low <= high {
            let mid = low + (high - low) / 2
            if lineStartOffsets[mid] <= clampedOffset {
                lineIndex = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        let column = (clampedOffset - lineStartOffsets[lineIndex]) + 1
        return (line: lineIndex + 1, column: column)
    }
}
