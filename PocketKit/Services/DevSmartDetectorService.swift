import Foundation

/// A single offline content classification result produced by `DevSmartDetectorService`.
nonisolated struct SmartPasteDetection: Identifiable, Equatable, Sendable {
    var id: String { "\(tool.rawValue)::\(badge)" }
    let tool: DeveloperTool
    let confidence: Int
    let badge: String
    let reason: String
    let suggestedAction: String
}

/// 100% offline, deterministic content classifier that recommends matching developer tools for pasted input.
nonisolated final class DevSmartDetectorService: Sendable {
    static let shared = DevSmartDetectorService()

    private static let toolOrder: [DeveloperTool: Int] = {
        var map: [DeveloperTool: Int] = [:]
        for (index, tool) in DeveloperTool.allCases.enumerated() {
            map[tool] = index
        }
        return map
    }()

    private static let maxFullJSONBytes = 512_000
    private static let maxBase64FullBytes = 262_144
    private static let maxScanCharacters = 16_384
    private static let maxUnixEpochSeconds: UInt64 = 5_680_281_600 // 2150-01-01T00:00:00Z

    private static let htmlNamedEntities: Set<String> = [
        "amp", "lt", "gt", "quot", "apos", "nbsp", "copy", "reg", "trade",
        "mdash", "ndash", "hellip", "bull", "middot", "laquo", "raquo",
        "lsquo", "rsquo", "ldquo", "rdquo", "euro", "pound", "yen", "cent",
        "times", "divide", "plusmn", "deg", "micro", "para", "sect"
    ]

    private static let cronMonths: [String: Int] = [
        "JAN": 1, "FEB": 2, "MAR": 3, "APR": 4, "MAY": 5, "JUN": 6,
        "JUL": 7, "AUG": 8, "SEP": 9, "OCT": 10, "NOV": 11, "DEC": 12
    ]

    private static let cronWeekdays: [String: Int] = [
        "SUN": 0, "MON": 1, "TUE": 2, "WED": 3, "THU": 4, "FRI": 5, "SAT": 6
    ]

    private init() {}

    func detect(_ rawInput: String, limit: Int = 4) -> [SmartPasteDetection] {
        guard limit > 0 else { return [] }
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let byteCount = trimmed.utf8.count
        let isSingleLine = !trimmed.contains("\n") && !trimmed.contains("\r")
        let hasWhitespace = trimmed.contains(where: { $0.isWhitespace })

        var candidates: [SmartPasteDetection] = []
        candidates.reserveCapacity(8)

        // 1. JWT (98)
        let jwtMatch = detectJWT(trimmed, hasWhitespace: hasWhitespace, byteCount: byteCount)
        if let jwtMatch { candidates.append(jwtMatch) }

        // 2. JSON (95 / 88 for >512 KB)
        let jsonMatch = detectJSON(trimmed, byteCount: byteCount)
        if let jsonMatch { candidates.append(jsonMatch) }

        // 3. Data URI (96)
        let dataURIMatch = detectDataURI(trimmed, byteCount: byteCount)
        if let dataURIMatch { candidates.append(dataURIMatch) }

        // 4. Color (94)
        if let colorMatch = detectColor(trimmed, isSingleLine: isSingleLine) {
            candidates.append(colorMatch)
        }

        // 5. UUID & ULID (94)
        let uuidOrULIDMatch = detectUUIDOrULID(trimmed, hasWhitespace: hasWhitespace)
        if let uuidOrULIDMatch { candidates.append(uuidOrULIDMatch) }

        // 6. URL / Percent-Encoded / Query String (84–93)
        let urlMatch = detectURLOrQuery(trimmed, isSingleLine: isSingleLine, hasWhitespace: hasWhitespace, byteCount: byteCount)
        if let urlMatch { candidates.append(urlMatch) }

        // 7. Timestamp / ISO-8601 (88–92)
        if let timestampMatch = detectTimestamp(trimmed, isSingleLine: isSingleLine, hasWhitespace: hasWhitespace) {
            candidates.append(timestampMatch)
        }

        // 8. Cron Expression (88)
        if let cronMatch = detectCron(trimmed, isSingleLine: isSingleLine) {
            candidates.append(cronMatch)
        }

        // 9. Number Base Prefixed Integers (87)
        if let baseMatch = detectNumberBase(trimmed, isSingleLine: isSingleLine, hasWhitespace: hasWhitespace) {
            candidates.append(baseMatch)
        }

        // 10. Cryptographic Hash String (86)
        let hashMatch = detectHash(trimmed, hasWhitespace: hasWhitespace)
        if let hashMatch { candidates.append(hashMatch) }

        // 11. SQL Statement (85)
        let sqlMatch = jsonMatch == nil ? detectSQL(trimmed) : nil
        if let sqlMatch { candidates.append(sqlMatch) }

        // 12. XML / YAML / CSV (78–86)
        let xmlMatch = jsonMatch == nil ? detectXML(trimmed) : nil
        if let xmlMatch {
            candidates.append(xmlMatch)
        } else if jsonMatch == nil && urlMatch == nil {
            if let yamlMatch = detectYAML(trimmed) {
                candidates.append(yamlMatch)
            } else if sqlMatch == nil, let csvMatch = detectCSV(trimmed) {
                candidates.append(csvMatch)
            }
        }

        // 13. HTML Entities / Escaped Text (82)
        if let escapedMatch = detectEscapedText(trimmed, isJSON: jsonMatch != nil) {
            candidates.append(escapedMatch)
        }

        // 14. Base64 Text (80)
        if jwtMatch == nil,
           jsonMatch == nil,
           dataURIMatch == nil,
           uuidOrULIDMatch == nil,
           urlMatch == nil,
           hashMatch == nil,
           let base64Match = detectBase64(trimmed, byteCount: byteCount) {
            candidates.append(base64Match)
        }

        // 15. Regex Literal (78)
        if let regexMatch = detectRegexLiteral(trimmed, isSingleLine: isSingleLine) {
            candidates.append(regexMatch)
        }

        // Deduplicate by tool (keeping highest confidence per tool).
        var bestByTool: [DeveloperTool: SmartPasteDetection] = [:]
        bestByTool.reserveCapacity(candidates.count)
        for detection in candidates {
            if let existing = bestByTool[detection.tool] {
                if detection.confidence > existing.confidence {
                    bestByTool[detection.tool] = detection
                }
            } else {
                bestByTool[detection.tool] = detection
            }
        }

        let sorted = bestByTool.values.sorted { lhs, rhs in
            if lhs.confidence != rhs.confidence {
                return lhs.confidence > rhs.confidence
            }
            let lhsOrder = Self.toolOrder[lhs.tool] ?? Int.max
            let rhsOrder = Self.toolOrder[rhs.tool] ?? Int.max
            return lhsOrder < rhsOrder
        }

        return Array(sorted.prefix(limit))
    }

    func topMatch(_ rawInput: String) -> SmartPasteDetection? {
        detect(rawInput, limit: 1).first
    }

    // MARK: - 1. JWT

    private func detectJWT(_ input: String, hasWhitespace: Bool, byteCount: Int) -> SmartPasteDetection? {
        guard !hasWhitespace, byteCount >= 16, byteCount <= 65_536 else { return nil }
        let parts = input.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        guard parts.allSatisfy({ !$0.isEmpty && Self.isBase64URLToken($0) }) else { return nil }

        guard let headerData = Self.decodeBase64URL(parts[0]),
              let payloadData = Self.decodeBase64URL(parts[1]),
              let headerObject = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              (try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any]) != nil else {
            return nil
        }

        let reason: String
        if let alg = headerObject["alg"] as? String, !alg.isEmpty {
            reason = "Valid 3-part JWT (\(alg))"
        } else {
            reason = "Valid 3-part JWT"
        }

        return SmartPasteDetection(
            tool: .jwtDebugger,
            confidence: 98,
            badge: "JWT",
            reason: reason,
            suggestedAction: "Decode JWT"
        )
    }

    // MARK: - 2. JSON

    private func detectJSON(_ input: String, byteCount: Int) -> SmartPasteDetection? {
        guard let first = input.first, let last = input.last else { return nil }
        let isObject = first == "{" && last == "}"
        let isArray = first == "[" && last == "]"
        guard isObject || isArray else { return nil }

        let kind = isObject ? "object" : "array"

        if byteCount <= Self.maxFullJSONBytes {
            let result = DeveloperToolService.shared.validateJSONDetailed(input)
            guard result.isValid else { return nil }
            return SmartPasteDetection(
                tool: .json,
                confidence: 95,
                badge: "JSON",
                reason: "Valid JSON \(kind) (\(Self.formattedByteCount(byteCount)))",
                suggestedAction: "Format JSON"
            )
        }

        // Fast O(1) structural guard for multi-MB JSON pastes.
        guard Self.looksLikeLargeJSON(input, isObject: isObject) else { return nil }
        return SmartPasteDetection(
            tool: .json,
            confidence: 88,
            badge: "JSON",
            reason: "Large JSON \(kind) (\(Self.formattedByteCount(byteCount)))",
            suggestedAction: "Format JSON"
        )
    }

    private static func looksLikeLargeJSON(_ input: String, isObject: Bool) -> Bool {
        var idx = input.index(after: input.startIndex)
        while idx < input.endIndex && input[idx].isWhitespace {
            idx = input.index(after: idx)
        }
        guard idx < input.endIndex else { return false }
        let next = input[idx]
        if isObject {
            return next == "\"" || next == "}"
        } else {
            return next == "{" || next == "[" || next == "\"" || next == "]"
                || next == "-" || next == "t" || next == "f" || next == "n"
                || (next.isASCII && next.isNumber)
        }
    }

    // MARK: - 3. Data URI

    private func detectDataURI(_ input: String, byteCount: Int) -> SmartPasteDetection? {
        guard byteCount >= 14 else { return nil }
        let head = String(input.prefix(160))
        let lowerHead = head.lowercased()
        guard lowerHead.hasPrefix("data:"),
              let markerRange = lowerHead.range(of: ";base64,") else {
            return nil
        }

        let mimeStart = head.index(head.startIndex, offsetBy: 5)
        let mimeEnd = markerRange.lowerBound
        let mime = String(head[mimeStart..<mimeEnd])

        // Validate MIME header characters (allows empty or type/subtype with optional ;charset=...).
        if !mime.isEmpty {
            let validMime = mime.unicodeScalars.allSatisfy { scalar in
                let v = scalar.value
                return (v >= 0x30 && v <= 0x39)
                    || (v >= 0x41 && v <= 0x5A)
                    || (v >= 0x61 && v <= 0x7A)
                    || v == 0x2F || v == 0x2B || v == 0x2D || v == 0x2E || v == 0x3B || v == 0x3D
            }
            guard validMime else { return nil }
        }

        let payloadOffset = head.distance(from: head.startIndex, to: markerRange.upperBound)
        let payloadStart = input.index(input.startIndex, offsetBy: payloadOffset)
        let payloadSample = input[payloadStart...].prefix(4096)
        guard !payloadSample.isEmpty else { return nil }

        var payloadCharCount = 0
        for scalar in payloadSample.unicodeScalars {
            let v = scalar.value
            if v == 0x0A || v == 0x0D { continue }
            guard Self.isStandardBase64Scalar(v) || v == 0x3D else { return nil }
            payloadCharCount += 1
        }
        guard payloadCharCount >= 4 else { return nil }

        let reason = mime.isEmpty ? "Base64 Data URI" : "Base64 Data URI (\(mime))"
        return SmartPasteDetection(
            tool: .base64,
            confidence: 96,
            badge: "Data URI",
            reason: reason,
            suggestedAction: "Decode Data URI"
        )
    }

    // MARK: - 4. Color

    private func detectColor(_ input: String, isSingleLine: Bool) -> SmartPasteDetection? {
        guard isSingleLine, input.count >= 4, input.count <= 64 else { return nil }

        // Hex color: #RGB, #RGBA, #RRGGBB, #RRGGBBAA
        if input.first == "#" {
            let hex = input.dropFirst()
            if (hex.count == 3 || hex.count == 4 || hex.count == 6 || hex.count == 8),
               hex.unicodeScalars.allSatisfy({ Self.isHexScalar($0.value) }) {
                return SmartPasteDetection(
                    tool: .colorAndContrast,
                    confidence: 94,
                    badge: "Color",
                    reason: "Hex color (\(input.uppercased()))",
                    suggestedAction: "Inspect Color"
                )
            }
            return nil
        }

        let lower = input.lowercased()
        guard lower.hasSuffix(")") else { return nil }

        if lower.hasPrefix("rgba(") {
            let inner = String(lower.dropFirst(5).dropLast())
            guard Self.isValidRGBArguments(inner, requireAlpha: true) else { return nil }
            return SmartPasteDetection(
                tool: .colorAndContrast,
                confidence: 94,
                badge: "Color",
                reason: "CSS RGBA color",
                suggestedAction: "Inspect Color"
            )
        }

        if lower.hasPrefix("rgb(") {
            let inner = String(lower.dropFirst(4).dropLast())
            guard Self.isValidRGBArguments(inner, requireAlpha: false) else { return nil }
            return SmartPasteDetection(
                tool: .colorAndContrast,
                confidence: 94,
                badge: "Color",
                reason: "CSS RGB color",
                suggestedAction: "Inspect Color"
            )
        }

        if lower.hasPrefix("hsla(") {
            let inner = String(lower.dropFirst(5).dropLast())
            guard Self.isValidHSLArguments(inner, requireAlpha: true) else { return nil }
            return SmartPasteDetection(
                tool: .colorAndContrast,
                confidence: 94,
                badge: "Color",
                reason: "CSS HSLA color",
                suggestedAction: "Inspect Color"
            )
        }

        if lower.hasPrefix("hsl(") {
            let inner = String(lower.dropFirst(4).dropLast())
            guard Self.isValidHSLArguments(inner, requireAlpha: false) else { return nil }
            return SmartPasteDetection(
                tool: .colorAndContrast,
                confidence: 94,
                badge: "Color",
                reason: "CSS HSL color",
                suggestedAction: "Inspect Color"
            )
        }

        return nil
    }

    private static func splitColorChannels(_ inner: String) -> (channels: [String], alpha: String?)? {
        let trimmed = inner.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains(",") {
            guard !trimmed.contains("/") else { return nil }
            let parts = trimmed.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.allSatisfy({ !$0.isEmpty }) else { return nil }
            if parts.count == 3 {
                return (parts, nil)
            } else if parts.count == 4 {
                return (Array(parts.prefix(3)), parts[3])
            }
            return nil
        }

        // Modern CSS space-separated syntax: "255 128 0" or "255 128 0 / 50%"
        let slashParts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard slashParts.count == 1 || slashParts.count == 2 else { return nil }
        let channels = slashParts[0].split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard channels.count == 3 else { return nil }
        if slashParts.count == 2 {
            let alpha = slashParts[1].trimmingCharacters(in: .whitespaces)
            guard !alpha.isEmpty else { return nil }
            return (channels, alpha)
        }
        return (channels, nil)
    }

    private static func isValidRGBArguments(_ inner: String, requireAlpha: Bool) -> Bool {
        guard let parsed = splitColorChannels(inner) else { return false }
        if requireAlpha && parsed.alpha == nil { return false }

        for channel in parsed.channels {
            if channel.hasSuffix("%") {
                guard let pct = Double(channel.dropLast()), pct >= 0, pct <= 100 else { return false }
            } else {
                guard let val = Double(channel), val >= 0, val <= 255 else { return false }
            }
        }
        if let alpha = parsed.alpha {
            guard isValidAlpha(alpha) else { return false }
        }
        return true
    }

    private static func isValidHSLArguments(_ inner: String, requireAlpha: Bool) -> Bool {
        guard let parsed = splitColorChannels(inner) else { return false }
        if requireAlpha && parsed.alpha == nil { return false }

        var hueToken = parsed.channels[0]
        if hueToken.hasSuffix("deg") {
            hueToken = String(hueToken.dropLast(3))
        }
        guard let hue = Double(hueToken), hue >= 0, hue <= 360 else { return false }

        for pctToken in parsed.channels.dropFirst() {
            guard pctToken.hasSuffix("%"),
                  let val = Double(pctToken.dropLast()),
                  val >= 0, val <= 100 else {
                return false
            }
        }
        if let alpha = parsed.alpha {
            guard isValidAlpha(alpha) else { return false }
        }
        return true
    }

    private static func isValidAlpha(_ token: String) -> Bool {
        if token.hasSuffix("%") {
            guard let pct = Double(token.dropLast()), pct >= 0, pct <= 100 else { return false }
            return true
        }
        guard let val = Double(token), val >= 0, val <= 1 else { return false }
        return true
    }

    // MARK: - 5. UUID & ULID

    private func detectUUIDOrULID(_ input: String, hasWhitespace: Bool) -> SmartPasteDetection? {
        guard !hasWhitespace else { return nil }

        // Exact 36-char RFC 4122 UUID: 8-4-4-4-12
        if input.count == 36 {
            let bytes = Array(input.utf8)
            guard bytes.count == 36,
                  bytes[8] == 0x2D, bytes[13] == 0x2D, bytes[18] == 0x2D, bytes[23] == 0x2D else {
                return nil
            }
            for i in 0..<36 {
                if i == 8 || i == 13 || i == 18 || i == 23 { continue }
                guard Self.isHexByte(bytes[i]) else { return nil }
            }

            let versionByte = bytes[14]
            let badge: String
            let reason: String
            switch versionByte {
            case 0x34:
                badge = "UUID v4"
                reason = "RFC 4122 random UUID v4"
            case 0x37:
                badge = "UUID v7"
                reason = "RFC 9562 time-ordered UUID v7"
            case 0x31, 0x32, 0x33, 0x35, 0x36, 0x38:
                let versionChar = Character(UnicodeScalar(versionByte))
                badge = "UUID v\(versionChar)"
                reason = "RFC UUID version \(versionChar)"
            default:
                badge = "UUID"
                reason = "128-bit UUID identifier"
            }

            return SmartPasteDetection(
                tool: .uuidAndSecrets,
                confidence: 94,
                badge: badge,
                reason: reason,
                suggestedAction: "Inspect UUID"
            )
        }

        // Exact 26-char Crockford Base32 ULID: [0-7][0-9A-HJKMNP-TV-Z]{25}
        if input.count == 26 {
            let bytes = Array(input.utf8)
            guard bytes.count == 26 else { return nil }
            guard bytes[0] >= 0x30 && bytes[0] <= 0x37 else { return nil }
            for i in 1..<26 {
                guard Self.isCrockfordBase32Byte(bytes[i]) else { return nil }
            }
            return SmartPasteDetection(
                tool: .uuidAndSecrets,
                confidence: 94,
                badge: "ULID",
                reason: "26-character Crockford Base32 ULID",
                suggestedAction: "Inspect ULID"
            )
        }

        return nil
    }

    // MARK: - 6. URL / Percent-Encoded / Query String

    private func detectURLOrQuery(_ input: String, isSingleLine: Bool, hasWhitespace: Bool, byteCount: Int) -> SmartPasteDetection? {
        guard isSingleLine, byteCount <= 16_384 else { return nil }

        // A. Absolute URL with known scheme (93)
        if !hasWhitespace, let schemeSep = input.range(of: ":") {
            let scheme = input[..<schemeSep.lowerBound].lowercased()
            let allowedSchemes: Set<String> = ["http", "https", "ws", "wss", "ftp", "mailto"]
            if allowedSchemes.contains(scheme), let components = URLComponents(string: input) {
                if scheme == "mailto" {
                    let path = components.path
                    if path.contains("@"), !path.hasPrefix("@"), !path.hasSuffix("@") {
                        return SmartPasteDetection(
                            tool: .url,
                            confidence: 93,
                            badge: "URL",
                            reason: "Valid MAILTO URL",
                            suggestedAction: "Inspect URL"
                        )
                    }
                } else if input.lowercased().hasPrefix("\(scheme)://"),
                          let host = components.host, !host.isEmpty {
                    return SmartPasteDetection(
                        tool: .url,
                        confidence: 93,
                        badge: "URL",
                        reason: "Valid \(scheme.uppercased()) URL (\(host))",
                        suggestedAction: "Inspect URL"
                    )
                }
            }
        }

        // B. Percent-encoded string containing %XX hex escapes (87)
        if Self.containsPercentHexEscape(input) {
            return SmartPasteDetection(
                tool: .url,
                confidence: 87,
                badge: "URL",
                reason: "Percent-encoded URL string",
                suggestedAction: "Decode URL"
            )
        }

        // C. Standalone query string like key=val&other=123 (84)
        if !hasWhitespace {
            let hasLeadingQuestion = input.first == "?"
            let queryBody = hasLeadingQuestion ? String(input.dropFirst()) : input
            if !queryBody.isEmpty, (hasLeadingQuestion || queryBody.contains("&")) {
                let pairs = queryBody.split(separator: "&", omittingEmptySubsequences: false)
                if !pairs.isEmpty, pairs.allSatisfy(Self.isValidQueryPair) {
                    return SmartPasteDetection(
                        tool: .url,
                        confidence: 84,
                        badge: "URL",
                        reason: "URL query string (\(pairs.count) \(pairs.count == 1 ? "parameter" : "parameters"))",
                        suggestedAction: "Inspect URL"
                    )
                }
            }
        }

        return nil
    }

    private static func containsPercentHexEscape(_ input: String) -> Bool {
        let bytes = Array(input.utf8)
        guard bytes.count >= 3 else { return false }
        var i = 0
        while i + 2 < bytes.count {
            if bytes[i] == 0x25, isHexByte(bytes[i + 1]), isHexByte(bytes[i + 2]) {
                return true
            }
            i += 1
        }
        return false
    }

    private static func isValidQueryPair(_ pair: Substring) -> Bool {
        guard let eqIndex = pair.firstIndex(of: "=") else { return false }
        let key = pair[..<eqIndex]
        guard !key.isEmpty, key.count <= 128 else { return false }
        return key.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (v >= 0x30 && v <= 0x39)
                || (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
                || v == 0x5F || v == 0x2D || v == 0x2E || v == 0x5B || v == 0x5D
        }
    }

    // MARK: - 7. Timestamp / ISO-8601

    private func detectTimestamp(_ input: String, isSingleLine: Bool, hasWhitespace: Bool) -> SmartPasteDetection? {
        guard isSingleLine, !hasWhitespace, input.count >= 10, input.count <= 40 else { return nil }

        // A. Strict ISO-8601 datetime: YYYY-MM-DDTHH:mm:ss(.frac)?(Z|±HH:mm|±HHmm)
        if Self.isStrictISO8601DateTime(input) {
            return SmartPasteDetection(
                tool: .timestampAndCron,
                confidence: 92,
                badge: "ISO-8601",
                reason: "Strict ISO-8601 timestamp",
                suggestedAction: "Convert Timestamp"
            )
        }

        // B. Pure integer Unix epoch (10, 13, 16, or 19 digits, realistic 1970–2150 range)
        let bytes = Array(input.utf8)
        guard bytes.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        guard bytes[0] != 0x30 else { return nil }
        guard let numeric = UInt64(input) else { return nil }

        switch bytes.count {
        case 10:
            guard numeric <= Self.maxUnixEpochSeconds else { return nil }
            return SmartPasteDetection(
                tool: .timestampAndCron,
                confidence: 90,
                badge: "Unix Timestamp",
                reason: "Unix timestamp in seconds",
                suggestedAction: "Convert Timestamp"
            )
        case 13:
            guard numeric <= Self.maxUnixEpochSeconds * 1_000 else { return nil }
            return SmartPasteDetection(
                tool: .timestampAndCron,
                confidence: 91,
                badge: "Unix Timestamp",
                reason: "Unix timestamp in milliseconds",
                suggestedAction: "Convert Timestamp"
            )
        case 16:
            guard numeric <= Self.maxUnixEpochSeconds * 1_000_000 else { return nil }
            return SmartPasteDetection(
                tool: .timestampAndCron,
                confidence: 89,
                badge: "Unix Timestamp",
                reason: "Unix timestamp in microseconds",
                suggestedAction: "Convert Timestamp"
            )
        case 19:
            guard numeric <= Self.maxUnixEpochSeconds * 1_000_000_000 else { return nil }
            return SmartPasteDetection(
                tool: .timestampAndCron,
                confidence: 88,
                badge: "Unix Timestamp",
                reason: "Unix timestamp in nanoseconds",
                suggestedAction: "Convert Timestamp"
            )
        default:
            return nil
        }
    }

    private static func isStrictISO8601DateTime(_ input: String) -> Bool {
        let bytes = Array(input.utf8)
        // Minimum: YYYY-MM-DDTHH:mm:ssZ (20 bytes)
        guard bytes.count >= 20 else { return false }
        guard bytes[4] == 0x2D, bytes[7] == 0x2D,
              (bytes[10] == 0x54 || bytes[10] == 0x74),
              bytes[13] == 0x3A, bytes[16] == 0x3A else {
            return false
        }

        func parseDigits(_ start: Int, _ length: Int) -> Int? {
            var value = 0
            for i in start..<(start + length) {
                let b = bytes[i]
                guard b >= 0x30 && b <= 0x39 else { return nil }
                value = value * 10 + Int(b - 0x30)
            }
            return value
        }

        guard let year = parseDigits(0, 4),
              let month = parseDigits(5, 2),
              let day = parseDigits(8, 2),
              let hour = parseDigits(11, 2),
              let minute = parseDigits(14, 2),
              let second = parseDigits(17, 2) else {
            return false
        }

        guard (1...9999).contains(year),
              (1...12).contains(month),
              (1...31).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...60).contains(second) else {
            return false
        }

        // Calendar day upper bound per month (with leap-year check for Feb).
        let isLeapYear = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
        let maxDay: Int
        switch month {
        case 2: maxDay = isLeapYear ? 29 : 28
        case 4, 6, 9, 11: maxDay = 30
        default: maxDay = 31
        }
        guard day <= maxDay else { return false }

        var pos = 19
        // Optional fractional seconds (.1 to .9 digits)
        if pos < bytes.count && bytes[pos] == 0x2E {
            pos += 1
            let fracStart = pos
            while pos < bytes.count && bytes[pos] >= 0x30 && bytes[pos] <= 0x39 {
                pos += 1
            }
            let fracCount = pos - fracStart
            guard fracCount >= 1 && fracCount <= 9 else { return false }
        }

        guard pos < bytes.count else { return false }

        // Timezone: Z / z OR ±HH:mm OR ±HHmm
        let tz = bytes[pos]
        if tz == 0x5A || tz == 0x7A {
            return pos + 1 == bytes.count
        }
        if tz == 0x2B || tz == 0x2D {
            let remaining = bytes.count - (pos + 1)
            if remaining == 5 && bytes[pos + 3] == 0x3A {
                guard let tzH = parseDigits(pos + 1, 2),
                      let tzM = parseDigits(pos + 4, 2) else { return false }
                return (0...23).contains(tzH) && (0...59).contains(tzM)
            } else if remaining == 4 {
                guard let tzH = parseDigits(pos + 1, 2),
                      let tzM = parseDigits(pos + 3, 2) else { return false }
                return (0...23).contains(tzH) && (0...59).contains(tzM)
            }
        }
        return false
    }

    // MARK: - 8. Cron Expression

    private func detectCron(_ input: String, isSingleLine: Bool) -> SmartPasteDetection? {
        guard isSingleLine, input.count >= 9, input.count <= 120 else { return nil }
        let fields = input.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard fields.count == 5 else { return nil }

        guard Self.isValidCronField(fields[0], min: 0, max: 59, names: nil),
              Self.isValidCronField(fields[1], min: 0, max: 23, names: nil),
              Self.isValidCronField(fields[2], min: 1, max: 31, names: nil),
              Self.isValidCronField(fields[3], min: 1, max: 12, names: Self.cronMonths),
              Self.isValidCronField(fields[4], min: 0, max: 7, names: Self.cronWeekdays) else {
            return nil
        }

        // Ensure at least one standard cron token is present.
        let hasCronToken = input.contains(where: { $0 == "*" || $0 == "/" || $0 == "," || $0 == "-" || ($0.isASCII && $0.isNumber) })
        guard hasCronToken else { return nil }

        return SmartPasteDetection(
            tool: .timestampAndCron,
            confidence: 88,
            badge: "Cron",
            reason: "Valid 5-field cron schedule",
            suggestedAction: "Explain Cron"
        )
    }

    private static func isValidCronField(_ field: Substring, min: Int, max: Int, names: [String: Int]?) -> Bool {
        guard !field.isEmpty else { return false }
        let items = field.split(separator: ",", omittingEmptySubsequences: false)
        guard !items.isEmpty else { return false }

        for item in items {
            guard !item.isEmpty else { return false }
            let stepParts = item.split(separator: "/", omittingEmptySubsequences: false)
            guard stepParts.count == 1 || stepParts.count == 2 else { return false }

            if stepParts.count == 2 {
                let stepStr = stepParts[1]
                guard !stepStr.isEmpty,
                      stepStr.allSatisfy({ $0.isASCII && $0.isNumber }),
                      let step = Int(stepStr),
                      step >= 1, step <= max + 1 else {
                    return false
                }
            }

            let base = stepParts[0]
            if base == "*" {
                continue
            }

            if base.contains("-") {
                let bounds = base.split(separator: "-", omittingEmptySubsequences: false)
                guard bounds.count == 2,
                      let start = parseCronAtom(bounds[0], min: min, max: max, names: names),
                      let end = parseCronAtom(bounds[1], min: min, max: max, names: names),
                      start <= end else {
                    return false
                }
            } else {
                guard parseCronAtom(base, min: min, max: max, names: names) != nil else {
                    return false
                }
            }
        }
        return true
    }

    private static func parseCronAtom(_ token: Substring, min: Int, max: Int, names: [String: Int]?) -> Int? {
        guard !token.isEmpty else { return nil }
        if token.allSatisfy({ $0.isASCII && $0.isNumber }) {
            guard let val = Int(token), val >= min, val <= max else { return nil }
            return val
        }
        if let names {
            return names[token.uppercased()]
        }
        return nil
    }

    // MARK: - 9. Number Base Prefixed Integers

    private func detectNumberBase(_ input: String, isSingleLine: Bool, hasWhitespace: Bool) -> SmartPasteDetection? {
        guard isSingleLine, !hasWhitespace, input.count >= 3, input.count <= 160 else { return nil }
        let lower = input.lowercased()

        if lower.hasPrefix("0b") {
            let digits = lower.dropFirst(2)
            guard !digits.isEmpty,
                  digits.contains(where: { $0 == "0" || $0 == "1" }),
                  digits.allSatisfy({ $0 == "0" || $0 == "1" || $0 == "_" }) else {
                return nil
            }
            return SmartPasteDetection(
                tool: .numberBase,
                confidence: 87,
                badge: "Binary / Hex Int",
                reason: "Binary integer literal",
                suggestedAction: "Convert Base"
            )
        }

        if lower.hasPrefix("0o") {
            let digits = lower.dropFirst(2)
            guard !digits.isEmpty,
                  digits.contains(where: { $0 >= "0" && $0 <= "7" }),
                  digits.allSatisfy({ ($0 >= "0" && $0 <= "7") || $0 == "_" }) else {
                return nil
            }
            return SmartPasteDetection(
                tool: .numberBase,
                confidence: 87,
                badge: "Binary / Hex Int",
                reason: "Octal integer literal",
                suggestedAction: "Convert Base"
            )
        }

        if lower.hasPrefix("0x") {
            let digits = lower.dropFirst(2)
            guard !digits.isEmpty,
                  digits.unicodeScalars.contains(where: { Self.isHexScalar($0.value) }),
                  digits.unicodeScalars.allSatisfy({ Self.isHexScalar($0.value) || $0.value == 0x5F }) else {
                return nil
            }
            return SmartPasteDetection(
                tool: .numberBase,
                confidence: 87,
                badge: "Binary / Hex Int",
                reason: "Hexadecimal integer literal",
                suggestedAction: "Convert Base"
            )
        }

        return nil
    }

    // MARK: - 10. Cryptographic Hash String

    private func detectHash(_ input: String, hasWhitespace: Bool) -> SmartPasteDetection? {
        guard !hasWhitespace else { return nil }
        let length = input.count
        let algorithm: String
        switch length {
        case 32: algorithm = "MD5"
        case 40: algorithm = "SHA-1"
        case 64: algorithm = "SHA-256"
        case 96: algorithm = "SHA-384"
        case 128: algorithm = "SHA-512"
        default: return nil
        }

        let bytes = Array(input.utf8)
        guard bytes.count == length else { return nil }
        guard bytes.allSatisfy(Self.isHexByte) else { return nil }

        return SmartPasteDetection(
            tool: .hashAndChecksum,
            confidence: 86,
            badge: "\(algorithm) Hash",
            reason: "\(length)-character hex digest (\(algorithm))",
            suggestedAction: "Verify Hash"
        )
    }

    // MARK: - 11. SQL Statement

    private func detectSQL(_ input: String) -> SmartPasteDetection? {
        let sample = String(input.prefix(8_192))
        let normalized = sample
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .uppercased()

        guard normalized.count >= 10 else { return nil }

        let matchedClause: String?
        if normalized.hasPrefix("SELECT "), normalized.contains(" FROM ") {
            matchedClause = "SELECT"
        } else if normalized.hasPrefix("INSERT INTO ") {
            matchedClause = "INSERT"
        } else if normalized.hasPrefix("UPDATE "), normalized.contains(" SET ") {
            matchedClause = "UPDATE"
        } else if normalized.hasPrefix("DELETE FROM ") {
            matchedClause = "DELETE"
        } else if normalized.hasPrefix("CREATE TABLE ")
                    || normalized.hasPrefix("CREATE TEMP TABLE ")
                    || normalized.hasPrefix("CREATE TEMPORARY TABLE ") {
            matchedClause = "CREATE TABLE"
        } else if normalized.hasPrefix("ALTER TABLE ") {
            matchedClause = "ALTER TABLE"
        } else if normalized.hasPrefix("WITH "), normalized.contains(" AS ") {
            matchedClause = "WITH"
        } else {
            matchedClause = nil
        }

        guard let clause = matchedClause else { return nil }
        return SmartPasteDetection(
            tool: .sqlAndText,
            confidence: 85,
            badge: "SQL",
            reason: "SQL \(clause) statement",
            suggestedAction: "Format SQL"
        )
    }

    // MARK: - 12. XML / YAML / CSV

    private func detectXML(_ input: String) -> SmartPasteDetection? {
        guard input.first == "<" else { return nil }
        let sample = String(input.prefix(Self.maxScanCharacters))

        if sample.lowercased().hasPrefix("<?xml") {
            return SmartPasteDetection(
                tool: .formatConverter,
                confidence: 86,
                badge: "XML",
                reason: "XML document with declaration",
                suggestedAction: "Convert XML"
            )
        }

        guard input.last == ">" else { return nil }
        guard let rootTag = Self.extractOpeningXMLTagName(sample) else { return nil }

        // Require either a matching closing tag </rootTag> or a self-closing tag with attributes.
        let closingTag = "</\(rootTag)>"
        let hasClosingTag = sample.range(of: closingTag, options: .caseInsensitive) != nil
            || input.suffix(min(input.count, 512)).range(of: closingTag, options: .caseInsensitive) != nil

        let isSelfClosingWithAttrs = sample.hasSuffix("/>") && sample.contains("=")

        guard hasClosingTag || isSelfClosingWithAttrs else { return nil }
        return SmartPasteDetection(
            tool: .formatConverter,
            confidence: 86,
            badge: "XML",
            reason: "Structured XML markup (<\(rootTag)>)",
            suggestedAction: "Convert XML"
        )
    }

    private static func extractOpeningXMLTagName(_ text: String) -> String? {
        guard text.first == "<" else { return nil }
        let afterLt = text.dropFirst()
        guard let first = afterLt.first else { return nil }
        let firstVal = first.unicodeScalars.first?.value ?? 0
        guard (firstVal >= 0x41 && firstVal <= 0x5A)
                || (firstVal >= 0x61 && firstVal <= 0x7A)
                || firstVal == 0x5F else {
            return nil
        }

        var name = ""
        for ch in afterLt {
            if ch.isWhitespace || ch == ">" || ch == "/" {
                break
            }
            guard let v = ch.unicodeScalars.first?.value,
                  (v >= 0x30 && v <= 0x39)
                    || (v >= 0x41 && v <= 0x5A)
                    || (v >= 0x61 && v <= 0x7A)
                    || v == 0x5F || v == 0x2D || v == 0x2E || v == 0x3A else {
                return nil
            }
            name.append(ch)
            if name.count > 64 { return nil }
        }
        return name.isEmpty ? nil : name
    }

    private func detectYAML(_ input: String) -> SmartPasteDetection? {
        guard input.contains("\n") || input.contains("\r") else { return nil }
        let sample = String(input.prefix(Self.maxScanCharacters))
        let rawLines = sample.components(separatedBy: .newlines)

        var inspected = 0
        var kvLines = 0
        var yamlLikeLines = 0

        for rawLine in rawLines {
            let trimmedLine = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty || trimmedLine.hasPrefix("#") || trimmedLine == "---" || trimmedLine == "..." {
                continue
            }
            inspected += 1
            if inspected > 64 { break }

            if trimmedLine.hasPrefix("- ") {
                yamlLikeLines += 1
                let rest = String(trimmedLine.dropFirst(2))
                if Self.isYAMLKeyValueLine(rest) {
                    kvLines += 1
                }
                continue
            }

            if Self.isYAMLKeyValueLine(trimmedLine) {
                kvLines += 1
                yamlLikeLines += 1
            } else if rawLine.hasPrefix("  ") || rawLine.hasPrefix("\t") {
                yamlLikeLines += 1
            }
        }

        guard kvLines >= 2, inspected >= 2 else { return nil }
        guard yamlLikeLines * 10 >= inspected * 6 else { return nil }

        return SmartPasteDetection(
            tool: .formatConverter,
            confidence: 80,
            badge: "YAML",
            reason: "Structured YAML document (\(kvLines) keys)",
            suggestedAction: "Convert YAML"
        )
    }

    private static func isYAMLKeyValueLine(_ line: String) -> Bool {
        guard let first = line.first, first != "{", first != "[", first != "<", first != "\"" else {
            return false
        }
        guard !line.contains("://") else { return false }
        guard let colonIndex = line.firstIndex(of: ":") else { return false }

        let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, key.count <= 64 else { return false }
        guard key.unicodeScalars.allSatisfy({ scalar in
            let v = scalar.value
            return (v >= 0x30 && v <= 0x39)
                || (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
                || v == 0x5F || v == 0x2D || v == 0x2E || v == 0x20
        }) else {
            return false
        }

        let afterColon = line.index(after: colonIndex)
        if afterColon == line.endIndex {
            return true
        }
        return line[afterColon] == " " || line[afterColon] == "\t"
    }

    private func detectCSV(_ input: String) -> SmartPasteDetection? {
        guard input.contains("\n") || input.contains("\r"), input.contains(",") else { return nil }
        let sample = String(input.prefix(Self.maxScanCharacters))
        let lines = sample
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard lines.count >= 2 else { return nil }
        let inspected = Array(lines.prefix(32))

        var expectedColumns: Int?
        for line in inspected {
            // Reject common code syntax lines.
            if line.hasSuffix("{") || line.hasSuffix("}") || line.hasSuffix(";")
                || line.contains("=>") || line.hasPrefix("func ") || line.hasPrefix("import ") {
                return nil
            }
            guard let count = Self.csvColumnCount(in: line), count >= 2 else { return nil }
            if let expected = expectedColumns {
                guard count == expected else { return nil }
            } else {
                expectedColumns = count
            }
        }

        guard let columnCount = expectedColumns else { return nil }
        let rowLabel = lines.count > 32 ? "32+" : "\(lines.count)"
        return SmartPasteDetection(
            tool: .formatConverter,
            confidence: 78,
            badge: "CSV",
            reason: "Tabular CSV data (\(columnCount) columns, \(rowLabel) rows)",
            suggestedAction: "Convert CSV"
        )
    }

    private static func csvColumnCount(in line: String) -> Int? {
        var count = 1
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" {
                if inQuotes && i + 1 < chars.count && chars[i + 1] == "\"" {
                    i += 2
                    continue
                }
                inQuotes.toggle()
            } else if c == "," && !inQuotes {
                count += 1
            }
            i += 1
        }
        return inQuotes ? nil : count
    }

    // MARK: - 13. HTML Entities / Escaped Text

    private func detectEscapedText(_ input: String, isJSON: Bool) -> SmartPasteDetection? {
        let sample = String(input.prefix(Self.maxScanCharacters))

        if Self.containsHTMLEntity(sample) {
            return SmartPasteDetection(
                tool: .escapeAndUnicode,
                confidence: 82,
                badge: "Escaped Text",
                reason: "Contains HTML character entities",
                suggestedAction: "Unescape Text"
            )
        }

        // Skip standard JSON backslash escapes when the whole input is already valid JSON.
        guard !isJSON else { return nil }
        let escapeStats = Self.countEscapeSequences(sample)
        if escapeStats.unicodeEscapes >= 1 || escapeStats.totalEscapes >= 2 {
            return SmartPasteDetection(
                tool: .escapeAndUnicode,
                confidence: 82,
                badge: "Escaped Text",
                reason: "Contains escaped Unicode or control sequences",
                suggestedAction: "Unescape Text"
            )
        }

        return nil
    }

    private static func containsHTMLEntity(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x26 { // '&'
                var j = i + 1
                if j < bytes.count && bytes[j] == 0x23 { // '#'
                    j += 1
                    if j < bytes.count && (bytes[j] == 0x78 || bytes[j] == 0x58) { // 'x' / 'X'
                        j += 1
                        let start = j
                        while j < bytes.count && isHexByte(bytes[j]) && (j - start) < 6 {
                            j += 1
                        }
                        if j > start && j < bytes.count && bytes[j] == 0x3B { // ';'
                            return true
                        }
                    } else {
                        let start = j
                        while j < bytes.count && bytes[j] >= 0x30 && bytes[j] <= 0x39 && (j - start) < 7 {
                            j += 1
                        }
                        if j > start && j < bytes.count && bytes[j] == 0x3B {
                            return true
                        }
                    }
                } else {
                    let start = j
                    while j < bytes.count && ((bytes[j] >= 0x41 && bytes[j] <= 0x5A) || (bytes[j] >= 0x61 && bytes[j] <= 0x7A)) && (j - start) < 12 {
                        j += 1
                    }
                    if j - start >= 2 && j < bytes.count && bytes[j] == 0x3B {
                        let name = String(decoding: bytes[start..<j], as: UTF8.self).lowercased()
                        if htmlNamedEntities.contains(name) {
                            return true
                        }
                    }
                }
            }
            i += 1
        }
        return false
    }

    private static func countEscapeSequences(_ text: String) -> (totalEscapes: Int, unicodeEscapes: Int) {
        let bytes = Array(text.utf8)
        var total = 0
        var unicode = 0
        var i = 0
        while i + 1 < bytes.count {
            if bytes[i] == 0x5C { // '\'
                let next = bytes[i + 1]
                switch next {
                case 0x75: // 'u'
                    if i + 5 < bytes.count
                        && isHexByte(bytes[i + 2])
                        && isHexByte(bytes[i + 3])
                        && isHexByte(bytes[i + 4])
                        && isHexByte(bytes[i + 5]) {
                        total += 1
                        unicode += 1
                        i += 6
                        continue
                    }
                case 0x22, 0x6E, 0x72, 0x74, 0x5C: // \", \n, \r, \t, \\
                    total += 1
                    i += 2
                    continue
                default:
                    break
                }
            }
            i += 1
        }
        return (total, unicode)
    }

    // MARK: - 14. Base64 Text

    private func detectBase64(_ input: String, byteCount: Int) -> SmartPasteDetection? {
        guard byteCount >= 16 else { return nil }
        // Disallow spaces or tabs inside the token (allow newline-wrapped base64 lines).
        guard !input.contains(" "), !input.contains("\t") else { return nil }

        let target = byteCount > Self.maxBase64FullBytes
            ? String(input.prefix(4096))
            : input

        let cleaned = target
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")

        guard cleaned.count >= 16 else { return nil }

        var hasPadding = false
        var hasStandardSymbol = false
        var hasURLSafeSymbol = false
        var hasUpper = false
        var hasLower = false
        var hasDigit = false

        let bytes = Array(cleaned.utf8)
        var paddingStart: Int?

        for (index, b) in bytes.enumerated() {
            if b == 0x3D { // '='
                if paddingStart == nil {
                    paddingStart = index
                }
                hasPadding = true
                continue
            }
            // No non-padding character may appear after '='.
            if paddingStart != nil { return nil }

            if b >= 0x41 && b <= 0x5A {
                hasUpper = true
            } else if b >= 0x61 && b <= 0x7A {
                hasLower = true
            } else if b >= 0x30 && b <= 0x39 {
                hasDigit = true
            } else if b == 0x2B || b == 0x2F { // '+' or '/'
                hasStandardSymbol = true
            } else if b == 0x2D || b == 0x5F { // '-' or '_'
                hasURLSafeSymbol = true
            } else {
                return nil
            }
        }

        // Cannot mix standard Base64 (+/) and URL-safe Base64 (-_).
        guard !(hasStandardSymbol && hasURLSafeSymbol) else { return nil }

        if hasPadding {
            guard bytes.count % 4 == 0 else { return nil }
            let padCount = bytes.count - (paddingStart ?? bytes.count)
            guard padCount == 1 || padCount == 2 else { return nil }
        } else if byteCount <= Self.maxBase64FullBytes {
            guard bytes.count % 4 != 1 else { return nil }
        }

        // Attempt Base64 decode on full token (or aligned prefix for very large payloads).
        let decodeCandidate: String
        if byteCount > Self.maxBase64FullBytes {
            let alignedLen = (cleaned.count / 4) * 4
            decodeCandidate = String(cleaned.prefix(alignedLen))
        } else {
            decodeCandidate = cleaned
        }

        guard let decodedData = Self.decodeFlexibleBase64(decodeCandidate), !decodedData.isEmpty else {
            return nil
        }

        let decodedUTF8 = String(data: decodedData, encoding: .utf8)
        let isPrintableUTF8 = decodedUTF8.map(Self.isMostlyPrintableUTF8) ?? false
        let hasReadableWhitespaceOrPunct = decodedUTF8.map { text in
            text.count >= 4 && text.contains(where: { $0 == " " || $0 == "\n" || $0.isPunctuation })
        } ?? false

        // Guard against plain single English words, hex tokens, and kebab/snake-case identifiers.
        let hasStrongSignal: Bool
        if hasPadding || hasStandardSymbol {
            hasStrongSignal = true
        } else if hasURLSafeSymbol {
            // Avoid kebab-case or snake_case slugs (e.g., "feature-v04-dev-core").
            hasStrongSignal = (hasUpper && hasLower && hasDigit) || (isPrintableUTF8 && hasReadableWhitespaceOrPunct)
        } else if hasUpper && hasLower && hasDigit {
            hasStrongSignal = true
        } else if isPrintableUTF8 && hasReadableWhitespaceOrPunct {
            hasStrongSignal = true
        } else {
            hasStrongSignal = false
        }

        guard hasStrongSignal else { return nil }

        let reason: String
        if isPrintableUTF8 {
            reason = "Base64 encoded UTF-8 text (\(Self.formattedByteCount(decodedData.count)))"
        } else {
            reason = "Base64 encoded data (\(Self.formattedByteCount(decodedData.count)))"
        }

        return SmartPasteDetection(
            tool: .base64,
            confidence: 80,
            badge: "Base64",
            reason: reason,
            suggestedAction: "Decode Base64"
        )
    }

    // MARK: - 15. Regex Literal

    private func detectRegexLiteral(_ input: String, isSingleLine: Bool) -> SmartPasteDetection? {
        guard isSingleLine, input.count >= 3, input.count <= 2048, input.first == "/" else { return nil }
        guard let lastSlash = input.lastIndex(of: "/"), lastSlash > input.startIndex else { return nil }

        let flags = String(input[input.index(after: lastSlash)...])
        let allowedFlags: Set<Character> = ["g", "i", "m", "s", "u", "y"]
        var seenFlags: Set<Character> = []
        for ch in flags {
            guard allowedFlags.contains(ch), seenFlags.insert(ch).inserted else { return nil }
        }

        let rawPattern = String(input[input.index(after: input.startIndex)..<lastSlash])
        guard !rawPattern.isEmpty else { return nil }

        // Reject file paths like /Users/foo/bar: any unescaped '/' inside pattern is invalid in /pattern/.
        var escaped = false
        for ch in rawPattern {
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" {
                escaped = true
                continue
            }
            if ch == "/" {
                return nil
            }
        }
        guard !escaped else { return nil }

        // Require at least one regex metacharacter construct.
        guard Self.containsRegexMetacharacter(rawPattern) else { return nil }

        // Ensure the unescaped pattern compiles cleanly as a valid regular expression.
        let unescapedPattern = rawPattern.replacingOccurrences(of: "\\/", with: "/")
        guard (try? NSRegularExpression(pattern: unescapedPattern)) != nil else { return nil }

        let reason = flags.isEmpty
            ? "Regular expression literal"
            : "Regular expression literal (flags: \(flags))"

        return SmartPasteDetection(
            tool: .regexLab,
            confidence: 78,
            badge: "Regex",
            reason: reason,
            suggestedAction: "Test Regex"
        )
    }

    private static func containsRegexMetacharacter(_ pattern: String) -> Bool {
        let chars = Array(pattern)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\" && i + 1 < chars.count {
                let next = chars[i + 1]
                if "dDwWsSbB.".contains(next) {
                    return true
                }
                i += 2
                continue
            }
            if "^$+*?|()[]{}".contains(c) {
                return true
            }
            i += 1
        }
        return false
    }

    // MARK: - Low-Level Helpers

    private static func isHexByte(_ b: UInt8) -> Bool {
        (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
    }

    private static func isHexScalar(_ v: UInt32) -> Bool {
        (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x46) || (v >= 0x61 && v <= 0x66)
    }

    private static func isStandardBase64Scalar(_ v: UInt32) -> Bool {
        (v >= 0x41 && v <= 0x5A)
            || (v >= 0x61 && v <= 0x7A)
            || (v >= 0x30 && v <= 0x39)
            || v == 0x2B || v == 0x2F
    }

    private static func isCrockfordBase32Byte(_ raw: UInt8) -> Bool {
        // Normalize lowercase ASCII a-z to A-Z.
        let b = (raw >= 0x61 && raw <= 0x7A) ? (raw - 32) : raw
        if b >= 0x30 && b <= 0x39 { return true }
        guard b >= 0x41 && b <= 0x5A else { return false }
        // Exclude I (0x49), L (0x4C), O (0x4F), U (0x55).
        return b != 0x49 && b != 0x4C && b != 0x4F && b != 0x55
    }

    private static func isBase64URLToken(_ segment: Substring) -> Bool {
        segment.utf8.allSatisfy { b in
            (b >= 0x41 && b <= 0x5A)
                || (b >= 0x61 && b <= 0x7A)
                || (b >= 0x30 && b <= 0x39)
                || b == 0x2D || b == 0x5F
        }
    }

    private static func decodeBase64URL(_ segment: Substring) -> Data? {
        var normalized = segment
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: normalized)
    }

    private static func decodeFlexibleBase64(_ token: String) -> Data? {
        var normalized = token
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: normalized)
    }

    private static func isMostlyPrintableUTF8(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        var total = 0
        var printable = 0
        for scalar in text.unicodeScalars {
            total += 1
            let v = scalar.value
            if v == 0 { return false }
            if v == 0x09 || v == 0x0A || v == 0x0D || (v >= 0x20 && v != 0x7F) {
                printable += 1
            }
        }
        return total > 0 && printable * 100 >= total * 90
    }

    private static func formattedByteCount(_ bytes: Int) -> String {
        if bytes < 1024 {
            return "\(bytes) \(bytes == 1 ? "byte" : "bytes")"
        } else if bytes < 1_048_576 {
            let kb = Double(bytes) / 1024.0
            return String(format: "%.1f KB", kb)
        } else {
            let mb = Double(bytes) / 1_048_576.0
            return String(format: "%.1f MB", mb)
        }
    }
}
