import Foundation

/// Logical sidebar groups for PocketKit's 14 offline developer tools.
nonisolated enum DeveloperToolGroup: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case dataAndFormats = "Data & Formats"
    case webAndEncoders = "Web & Encoders"
    case securityAndCrypto = "Security & Crypto"
    case engineeringUtils = "Engineering Utils"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dataAndFormats: return "doc.text.magnifyingglass"
        case .webAndEncoders: return "globe"
        case .securityAndCrypto: return "lock.shield"
        case .engineeringUtils: return "wrench.and.screwdriver"
        }
    }
}

/// Catalog of all 14 offline developer tools organized across 4 functional groups.
nonisolated enum DeveloperTool: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    // Data & Formats
    case json = "JSON Formatter"
    case formatConverter = "Format Converter"
    case diffInspector = "Diff Inspector"
    case sqlAndText = "SQL & Text Studio"

    // Web & Encoders
    case base64 = "Base64 Encode/Decode"
    case url = "URL Encode/Decode"
    case escapeAndUnicode = "Escape & Unicode"

    // Security & Crypto
    case jwtDebugger = "JWT Debugger"
    case hashAndChecksum = "Hash & Checksum"
    case uuidAndSecrets = "UUID, ULID & Secrets"

    // Engineering Utils
    case regexLab = "Regex Lab"
    case timestampAndCron = "Timestamp & Cron"
    case numberBase = "Number Base & Bitwise"
    case colorAndContrast = "Color & Contrast"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .json: return "curlybraces"
        case .formatConverter: return "doc.on.doc"
        case .diffInspector: return "square.split.2x1"
        case .sqlAndText: return "cylinder.split.1x2"
        case .base64: return "lock.doc"
        case .url: return "link"
        case .escapeAndUnicode: return "character.book.closed"
        case .jwtDebugger: return "key.horizontal"
        case .hashAndChecksum: return "number.square"
        case .uuidAndSecrets: return "key.fill"
        case .regexLab: return "text.magnifyingglass"
        case .timestampAndCron: return "clock.badge.checkmark"
        case .numberBase: return "01.square"
        case .colorAndContrast: return "paintpalette"
        }
    }

    var shortName: String {
        switch self {
        case .json: return "JSON"
        case .formatConverter: return "Formats"
        case .diffInspector: return "Diff"
        case .sqlAndText: return "SQL & Text"
        case .base64: return "Base64"
        case .url: return "URL"
        case .escapeAndUnicode: return "Escape"
        case .jwtDebugger: return "JWT"
        case .hashAndChecksum: return "Hash"
        case .uuidAndSecrets: return "UUID & Keys"
        case .regexLab: return "Regex"
        case .timestampAndCron: return "Time & Cron"
        case .numberBase: return "Base & Bits"
        case .colorAndContrast: return "Color"
        }
    }

    var group: DeveloperToolGroup {
        switch self {
        case .json, .formatConverter, .diffInspector, .sqlAndText:
            return .dataAndFormats
        case .base64, .url, .escapeAndUnicode:
            return .webAndEncoders
        case .jwtDebugger, .hashAndChecksum, .uuidAndSecrets:
            return .securityAndCrypto
        case .regexLab, .timestampAndCron, .numberBase, .colorAndContrast:
            return .engineeringUtils
        }
    }

    var subtitle: String {
        switch self {
        case .json:
            return "Format, minify, validate, query JSONPath, and generate Codable models"
        case .formatConverter:
            return "Convert between JSON, YAML, XML, CSV, and Property Lists"
        case .diffInspector:
            return "Compare text and JSON side-by-side with line and inline diffs"
        case .sqlAndText:
            return "Format SQL queries and transform text case, lines, and slugs"
        case .base64:
            return "Encode and decode standard, URL-safe Base64, and Data URIs"
        case .url:
            return "Parse URLs, edit query parameters, and percent-encode strings"
        case .escapeAndUnicode:
            return "Escape JSON and HTML strings and inspect Unicode code points"
        case .jwtDebugger:
            return "Decode JWT headers and claims, inspect expiry, and verify HMAC"
        case .hashAndChecksum:
            return "Compute MD5, SHA-1, SHA-256, SHA-512, HMAC, and CRC32 digests"
        case .uuidAndSecrets:
            return "Generate UUID v4/v7, ULID, NanoID, and cryptographic secrets"
        case .regexLab:
            return "Test regular expressions with live captures, flags, and replace"
        case .timestampAndCron:
            return "Convert Unix epochs, ISO-8601 dates, time zones, and cron schedules"
        case .numberBase:
            return "Convert binary, octal, decimal, hex, and evaluate bitwise operations"
        case .colorAndContrast:
            return "Convert HEX, RGB, HSL, SwiftUI colors, and check WCAG contrast"
        }
    }

    var searchKeywords: [String] {
        switch self {
        case .json:
            return ["json", "format", "pretty", "minify", "validate", "lint", "jsonpath", "codable", "swift", "tree", "parse"]
        case .formatConverter:
            return ["yaml", "yml", "csv", "tsv", "xml", "plist", "toml", "json", "convert", "transform", "serialize"]
        case .diffInspector:
            return ["diff", "compare", "patch", "delta", "merge", "side by side", "changes", "text", "json"]
        case .sqlAndText:
            return ["sql", "query", "select", "postgres", "sqlite", "mysql", "case", "camel", "snake", "kebab", "slug", "sort", "dedupe", "lines", "text"]
        case .base64:
            return ["base64", "b64", "base64url", "encode", "decode", "data uri", "mime", "binary"]
        case .url:
            return ["url", "uri", "percent", "encode", "decode", "query", "params", "querystring", "http", "https", "link"]
        case .escapeAndUnicode:
            return ["escape", "unescape", "html", "entities", "unicode", "utf8", "utf16", "codepoint", "ascii", "backslash", "string"]
        case .jwtDebugger:
            return ["jwt", "token", "bearer", "jws", "oauth", "auth", "claims", "hs256", "hmac", "decode", "header", "payload"]
        case .hashAndChecksum:
            return ["hash", "checksum", "digest", "md5", "sha1", "sha256", "sha384", "sha512", "hmac", "crc32", "verify", "crypto"]
        case .uuidAndSecrets:
            return ["uuid", "guid", "uuidv4", "uuidv7", "ulid", "nanoid", "secret", "password", "token", "key", "random", "entropy", "hex"]
        case .regexLab:
            return ["regex", "regexp", "regular expression", "pattern", "match", "replace", "capture", "group", "grep"]
        case .timestampAndCron:
            return ["timestamp", "epoch", "unix", "iso", "iso8601", "date", "time", "timezone", "utc", "cron", "crontab", "schedule"]
        case .numberBase:
            return ["binary", "octal", "decimal", "hex", "hexadecimal", "radix", "base", "bitwise", "and", "or", "xor", "shift", "mask", "bits", "int"]
        case .colorAndContrast:
            return ["color", "colour", "hex", "rgb", "rgba", "hsl", "hsla", "wcag", "contrast", "a11y", "accessibility", "swiftui", "nscolor", "palette"]
        }
    }

    var isSensitiveByDefault: Bool {
        switch self {
        case .jwtDebugger, .uuidAndSecrets:
            return true
        case .json, .formatConverter, .diffInspector, .sqlAndText,
             .base64, .url, .escapeAndUnicode, .hashAndChecksum,
             .regexLab, .timestampAndCron, .numberBase, .colorAndContrast:
            return false
        }
    }

    var defaultSampleInput: String {
        switch self {
        case .json:
            return """
            {
              "app": "PocketKit",
              "version": "0.4.0",
              "active": true,
              "features": [
                "QR Studio",
                "Unit Converter",
                "Dev Tools"
              ]
            }
            """
        case .formatConverter:
            return """
            app: PocketKit
            version: 0.4.0
            offline: true
            modules:
              - name: QR Studio
                enabled: true
              - name: Dev Tools
                enabled: true
            """
        case .diffInspector:
            return """
            app = "PocketKit"
            version = "0.3.0"
            offline = true
            telemetry = false
            """
        case .sqlAndText:
            return "SELECT id, name, category, created_at FROM developer_tools WHERE offline = 1 ORDER BY category ASC, name ASC LIMIT 20;"
        case .base64:
            return "PocketKit is an amazing macOS utility suite."
        case .url:
            return "https://example.com/api/v1/tools?category=dev&query=smart%20paste&offline=true#results"
        case .escapeAndUnicode:
            return "<div class=\"badge\">PocketKit &amp; Swift 6 &#x2728;</div>"
        case .jwtDebugger:
            return "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        case .hashAndChecksum:
            return "PocketKit offline checksum verification"
        case .uuidAndSecrets:
            return "550e8400-e29b-41d4-a716-446655440000"
        case .regexLab:
            return #"/^(?<protocol>https?):\/\/(?<host>[a-zA-Z0-9.-]+)(?<path>\/[^\s]*)?$/i"#
        case .timestampAndCron:
            return "1735689600"
        case .numberBase:
            return "0xFF00A5"
        case .colorAndContrast:
            return "#2563EB"
        }
    }

    static func tools(in group: DeveloperToolGroup) -> [DeveloperTool] {
        allCases.filter { $0.group == group }
    }

    static func search(_ query: String, limit: Int = 14) -> [DeveloperTool] {
        guard limit > 0 else { return [] }
        let normalized = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if normalized.isEmpty {
            return Array(allCases.prefix(limit))
        }

        let tokens = normalized.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var scored: [(tool: DeveloperTool, score: Int, order: Int)] = []
        scored.reserveCapacity(allCases.count)

        for (index, tool) in allCases.enumerated() {
            let shortName = tool.shortName.lowercased()
            let title = tool.rawValue.lowercased()
            let groupName = tool.group.rawValue.lowercased()
            let subtitle = tool.subtitle.lowercased()
            let keywords = tool.searchKeywords.map { $0.lowercased() }

            var totalScore = 0
            var allTokensMatched = true

            for token in tokens {
                let tokenScore = Self.score(
                    term: token,
                    shortName: shortName,
                    title: title,
                    groupName: groupName,
                    subtitle: subtitle,
                    keywords: keywords
                )
                if tokenScore == 0 {
                    allTokensMatched = false
                    break
                }
                totalScore += tokenScore
            }

            guard allTokensMatched else { continue }

            // Bonus when the full multi-word query matches directly.
            if tokens.count > 1 {
                totalScore += Self.score(
                    term: normalized,
                    shortName: shortName,
                    title: title,
                    groupName: groupName,
                    subtitle: subtitle,
                    keywords: keywords
                )
            }

            if totalScore > 0 {
                scored.append((tool: tool, score: totalScore, order: index))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.order < rhs.order
        }

        return Array(scored.prefix(limit).map(\.tool))
    }

    private static func score(
        term: String,
        shortName: String,
        title: String,
        groupName: String,
        subtitle: String,
        keywords: [String]
    ) -> Int {
        if shortName == term || title == term {
            return 120
        }
        if shortName.hasPrefix(term) {
            return 105
        }
        if title.hasPrefix(term) {
            return 95
        }
        if keywords.contains(term) {
            return 90
        }
        if keywords.contains(where: { $0.hasPrefix(term) }) {
            return 75
        }
        if shortName.contains(term) || title.contains(term) {
            return 65
        }
        if keywords.contains(where: { $0.contains(term) }) {
            return 55
        }
        if groupName.contains(term) {
            return 40
        }
        if subtitle.contains(term) {
            return 30
        }
        return 0
    }
}

/// Per-tool workspace buffer holding independent inputs, outputs, and lightweight options.
nonisolated struct DevToolBuffer: Equatable, Codable, Sendable {
    var input: String
    var secondaryInput: String
    var output: String
    var options: [String: String]

    init(
        input: String = "",
        secondaryInput: String = "",
        output: String = "",
        options: [String: String] = [:]
    ) {
        self.input = input
        self.secondaryInput = secondaryInput
        self.output = output
        self.options = options
    }

    static let empty = DevToolBuffer()
}
