//
//  QRCodeService+Parser.swift
//  PocketKit
//
//  Pure, deterministic wire encoders, validators, sanitizers, and smart reverse-parsers
//  for all offline QR Code Studio templates (`Wi-Fi`, `Contact`, `Email`, `Phone / SMS`,
//  `Event`, `Location`, `WhatsApp`, `Social`, and `URL / Text`).
//

import Foundation

extension QRCodeService {
    private nonisolated static let parserPOSIXLocale = Locale(identifier: "en_US_POSIX")

    // MARK: - Smart Payload Reverse-Parser

    /// Pure, deterministic reverse-parser converting a decoded QR string into
    /// a structured template payload (`Wi-Fi`, `Contact`, `Event`, `Email`,
    /// `Phone / SMS`, `Location`, `WhatsApp`, `Social`) or falling back to `.urlOrText`.
    nonisolated static func parseRawPayload(_ raw: String) -> QRDecodedImportPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .urlOrText(raw)
        }

        // 1. Wi-Fi QR (`WIFI:` prefix, case-insensitive)
        if trimmed.count >= 5,
           trimmed.prefix(5).caseInsensitiveCompare("WIFI:") == .orderedSame {
            let body = String(trimmed.dropFirst(5))
            if let wifi = parseWifiPayload(body) {
                return wifi
            }
        }

        let normalizedNewlines = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let firstLine = normalizedNewlines
            .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            .first?
            .trimmingCharacters(in: .whitespaces) ?? ""

        // 2. Contact vCard (`BEGIN:VCARD` ... `END:VCARD`, case-insensitive)
        if firstLine.caseInsensitiveCompare("BEGIN:VCARD") == .orderedSame,
           let contact = parseVCardPayload(normalizedNewlines) {
            return contact
        }

        // 3. Calendar Event (`BEGIN:VCALENDAR` or bare `BEGIN:VEVENT`, case-insensitive)
        if (firstLine.caseInsensitiveCompare("BEGIN:VCALENDAR") == .orderedSame
            || firstLine.caseInsensitiveCompare("BEGIN:VEVENT") == .orderedSame),
           let event = parseICalEventPayload(normalizedNewlines) {
            return event
        }

        // 4. Email (`mailto:` prefix, case-insensitive)
        if let email = parseEmailPayload(trimmed) {
            return email
        }

        // 5. SMS (`SMSTO:` or `sms:` prefix, case-insensitive) -> unified `.phoneSMS` (`.sms`)
        if let sms = parseSMSPayload(trimmed) {
            return sms
        }

        // 6. Phone (`tel:` prefix, case-insensitive) -> unified `.phoneSMS` (`.call`)
        if let phone = parsePhonePayload(trimmed) {
            return phone
        }

        // 7. Location (`geo:` URI, `maps.google.com` / `google.com/maps`, `maps.apple.com`)
        if let location = parseLocationPayload(trimmed) {
            return location
        }

        // 8. WhatsApp (`wa.me/<digits>` or `api.whatsapp.com/send?phone=<digits>...`)
        if let whatsapp = parseWhatsAppPayload(trimmed) {
            return whatsapp
        }

        // 9. Social (single-profile links across 9 supported platforms)
        if let social = parseSocialPayload(trimmed) {
            return social
        }

        // 10. Fallback: URL / Text
        return .urlOrText(raw)
    }

    // MARK: - RFC 3986 Percent-Encoding & Query Helpers

    /// Strict RFC 3986 unreserved byte check (`ALPHA / DIGIT / "-" / "." / "_" / "~"`).
    private nonisolated static func isRFC3986UnreservedByte(_ byte: UInt8) -> Bool {
        (0x41...0x5A).contains(byte)        // A-Z
            || (0x61...0x7A).contains(byte) // a-z
            || (0x30...0x39).contains(byte) // 0-9
            || byte == 0x2D                 // -
            || byte == 0x2E                 // .
            || byte == 0x5F                 // _
            || byte == 0x7E                 // ~
    }

    /// Percent-encodes UTF-8 bytes strictly according to RFC 3986 so reserved query delimiters
    /// (`&`, `?`, `=`, `#`, `+`, `(`, `)`), spaces (`%20`), newlines (`%0A`), and Unicode
    /// characters (such as Bengali UTF-8) round-trip cleanly without ambiguity.
    nonisolated static func rfc3986PercentEncode(
        _ string: String,
        extraAllowedASCII: Set<UInt8> = []
    ) -> String {
        var output = ""
        output.reserveCapacity(string.utf8.count)
        for byte in string.utf8 {
            if isRFC3986UnreservedByte(byte) || extraAllowedASCII.contains(byte) {
                output.unicodeScalars.append(UnicodeScalar(byte))
            } else {
                output.append(String(format: "%%%02X", locale: parserPOSIXLocale, byte))
            }
        }
        return output
    }

    /// Splits a raw query string (`a=1&b=2`) into `(lowercasedDecodedKey, rawValue)` pairs
    /// without converting literal `+` into spaces.
    private nonisolated static func parseRawQueryPairs(_ rawQuery: String) -> [(key: String, rawValue: String)] {
        guard !rawQuery.isEmpty else { return [] }
        var pairs: [(key: String, rawValue: String)] = []
        for segment in rawQuery.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = segment.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawKey = String(parts[0])
            let decodedKey = (rawKey.removingPercentEncoding ?? rawKey)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !decodedKey.isEmpty else { continue }
            let rawVal = parts.count > 1 ? String(parts[1]) : ""
            pairs.append((decodedKey, rawVal))
        }
        return pairs
    }

    // MARK: - Email (`mailto:` — RFC 6068)

    nonisolated static func encodeEmailPayload(_ email: QREmailPayload) -> String {
        let trimmedTo = email.to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTo.isEmpty else { return "" }

        // Keep standard email address characters (`@`, `+`, `,`) readable in `mailto:<to>`
        // while RFC 3986-encoding `?`, `#`, `&`, spaces, and non-ASCII characters.
        let allowedAddressBytes: Set<UInt8> = [0x40, 0x2B, 0x2C] // @ + ,
        let encodedTo = rfc3986PercentEncode(trimmedTo, extraAllowedASCII: allowedAddressBytes)

        let trimmedCC = email.cc.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBCC = email.bcc.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSubject = email.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedBody = email.body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let hasBody = !normalizedBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        var queryItems: [String] = []
        if !trimmedCC.isEmpty {
            queryItems.append("cc=\(rfc3986PercentEncode(trimmedCC))")
        }
        if !trimmedBCC.isEmpty {
            queryItems.append("bcc=\(rfc3986PercentEncode(trimmedBCC))")
        }
        if !trimmedSubject.isEmpty {
            queryItems.append("subject=\(rfc3986PercentEncode(trimmedSubject))")
        }
        if hasBody {
            queryItems.append("body=\(rfc3986PercentEncode(normalizedBody))")
        }

        if queryItems.isEmpty {
            return "mailto:\(encodedTo)"
        }
        return "mailto:\(encodedTo)?\(queryItems.joined(separator: "&"))"
    }

    private nonisolated static func parseEmailPayload(_ trimmed: String) -> QRDecodedImportPayload? {
        guard trimmed.count >= 7,
              trimmed.prefix(7).caseInsensitiveCompare("mailto:") == .orderedSame else {
            return nil
        }

        let remainder = String(trimmed.dropFirst(7))
        let parts = remainder.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let rawTo = String(parts[0])
        var to = (rawTo.removingPercentEncoding ?? rawTo)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var cc = ""
        var bcc = ""
        var subject = ""
        var body = ""

        if parts.count > 1 {
            let rawQuery = String(parts[1])
            for pair in parseRawQueryPairs(rawQuery) {
                let decodedValue = pair.rawValue.removingPercentEncoding ?? pair.rawValue
                switch pair.key {
                case "to":
                    let cleaned = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if to.isEmpty {
                        to = cleaned
                    } else if !cleaned.isEmpty {
                        to += ", \(cleaned)"
                    }
                case "cc":
                    let cleaned = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if cc.isEmpty {
                        cc = cleaned
                    } else if !cleaned.isEmpty {
                        cc += ", \(cleaned)"
                    }
                case "bcc":
                    let cleaned = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if bcc.isEmpty {
                        bcc = cleaned
                    } else if !cleaned.isEmpty {
                        bcc += ", \(cleaned)"
                    }
                case "subject":
                    subject = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                case "body":
                    body = decodedValue
                        .replacingOccurrences(of: "\r\n", with: "\n")
                        .replacingOccurrences(of: "\r", with: "\n")
                default:
                    break
                }
            }
        }

        guard !to.isEmpty else {
            return nil
        }

        return .email(
            QREmailPayload(
                to: to,
                cc: cc,
                bcc: bcc,
                subject: subject,
                body: body
            )
        )
    }

    // MARK: - Phone Sanitization, SMS (`SMSTO:` / `sms:`) & Phone (`tel:`)

    /// Sanitizes a phone number string by preserving a leading `+` (if present) and
    /// ASCII digits `0-9`, stripping formatting spaces, dashes, dots, and parentheses.
    /// Returns `""` if no digits exist.
    nonisolated static func sanitizePhoneNumber(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let hasLeadingPlus = trimmed.first == "+"
        var digits = ""
        digits.reserveCapacity(trimmed.count)
        for ch in trimmed where ch.isASCII && ch.isNumber {
            digits.append(ch)
        }
        guard !digits.isEmpty else { return "" }
        return hasLeadingPlus ? "+\(digits)" : digits
    }

    nonisolated static func encodePhoneSMSPayload(_ payload: QRPhoneSMSPayload) -> String {
        let sanitizedNumber = sanitizePhoneNumber(payload.phoneNumber)
        guard !sanitizedNumber.isEmpty else { return "" }

        switch payload.action {
        case .call:
            return "tel:\(sanitizedNumber)"
        case .sms:
            let normalizedMessage = payload.message
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            return "SMSTO:\(sanitizedNumber):\(normalizedMessage)"
        }
    }

    private nonisolated static func parseSMSPayload(_ trimmed: String) -> QRDecodedImportPayload? {
        // 1. Standard cross-platform `SMSTO:<number>:<message>` (preserving colons inside `<message>`)
        if trimmed.count >= 6,
           trimmed.prefix(6).caseInsensitiveCompare("SMSTO:") == .orderedSame {
            let remainder = String(trimmed.dropFirst(6))
            let rawNumber: String
            let rawMessage: String
            if let firstColon = remainder.firstIndex(of: ":") {
                rawNumber = String(remainder[..<firstColon])
                rawMessage = String(remainder[remainder.index(after: firstColon)...])
            } else {
                rawNumber = remainder
                rawMessage = ""
            }

            let sanitizedNumber = sanitizePhoneNumber(rawNumber)
            guard !sanitizedNumber.isEmpty else { return nil }
            let normalizedMessage = rawMessage
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            return .phoneSMS(
                QRPhoneSMSPayload(
                    action: .sms,
                    phoneNumber: sanitizedNumber,
                    message: normalizedMessage
                )
            )
        }

        // 2. URI `sms:<number>?body=<encoded>` / `sms:<number>` (and legacy `sms:<number>&body=...`)
        if trimmed.count >= 4,
           trimmed.prefix(4).caseInsensitiveCompare("sms:") == .orderedSame {
            var remainder = String(trimmed.dropFirst(4))
            if remainder.hasPrefix("//") {
                remainder = String(remainder.dropFirst(2))
            }

            let rawNumberPart: String
            let rawQueryPart: String
            if let questionIndex = remainder.firstIndex(of: "?") {
                rawNumberPart = String(remainder[..<questionIndex])
                rawQueryPart = String(remainder[remainder.index(after: questionIndex)...])
            } else if let ampersandIndex = remainder.firstIndex(of: "&") {
                rawNumberPart = String(remainder[..<ampersandIndex])
                rawQueryPart = String(remainder[remainder.index(after: ampersandIndex)...])
            } else {
                rawNumberPart = remainder
                rawQueryPart = ""
            }

            let numberWithoutParams = rawNumberPart.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? rawNumberPart
            let decodedNumber = numberWithoutParams.removingPercentEncoding ?? numberWithoutParams
            let sanitizedNumber = sanitizePhoneNumber(decodedNumber)
            guard !sanitizedNumber.isEmpty else { return nil }

            var message = ""
            for pair in parseRawQueryPairs(rawQueryPart) where pair.key == "body" {
                let decoded = pair.rawValue.removingPercentEncoding ?? pair.rawValue
                message = decoded
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                break
            }

            return .phoneSMS(
                QRPhoneSMSPayload(
                    action: .sms,
                    phoneNumber: sanitizedNumber,
                    message: message
                )
            )
        }

        return nil
    }

    private nonisolated static func parsePhonePayload(_ trimmed: String) -> QRDecodedImportPayload? {
        guard trimmed.count >= 4,
              trimmed.prefix(4).caseInsensitiveCompare("tel:") == .orderedSame else {
            return nil
        }

        var remainder = String(trimmed.dropFirst(4))
        if remainder.hasPrefix("//") {
            remainder = String(remainder.dropFirst(2))
        }

        let endIndex = remainder.firstIndex(where: { $0 == ";" || $0 == "?" }) ?? remainder.endIndex
        let rawNumber = String(remainder[..<endIndex])
        let decodedNumber = rawNumber.removingPercentEncoding ?? rawNumber
        let sanitizedNumber = sanitizePhoneNumber(decodedNumber)
        guard !sanitizedNumber.isEmpty else { return nil }

        return .phoneSMS(
            QRPhoneSMSPayload(
                action: .call,
                phoneNumber: sanitizedNumber,
                message: ""
            )
        )
    }

    // MARK: - Event (`VCALENDAR` / `VEVENT` — RFC 5545)

    /// RFC 5545 §3.3.11 `TEXT` escaping: `\\`, `\n`, `\;`, `\,` (backslash first).
    nonisolated static func escapeICalString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
    }

    /// RFC 5545 §3.3.11 `TEXT` unescaping (`\\`, `\;`, `\,`, `\n` / `\N`).
    nonisolated static func unescapeICalText(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.count)
        var index = string.startIndex
        while index < string.endIndex {
            let ch = string[index]
            if ch == "\\" {
                let next = string.index(after: index)
                if next < string.endIndex {
                    let escaped = string[next]
                    switch escaped {
                    case "\\", ";", ",":
                        result.append(escaped)
                        index = string.index(after: next)
                        continue
                    case "n", "N":
                        result.append("\n")
                        index = string.index(after: next)
                        continue
                    default:
                        break
                    }
                }
            }
            result.append(ch)
            index = string.index(after: index)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Formats a `Date` as an RFC 5545 UTC timestamp (`YYYYMMDDTHHMMSSZ`).
    nonisolated static func formatICalUTCDateTime(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d%02d%02dT%02d%02d%02dZ",
            locale: parserPOSIXLocale,
            comps.year ?? 2000,
            comps.month ?? 1,
            comps.day ?? 1,
            comps.hour ?? 0,
            comps.minute ?? 0,
            comps.second ?? 0
        )
    }

    /// Formats a `Date` as an RFC 5545 local calendar `VALUE=DATE` token (`YYYYMMDD`),
    /// shifting by `addingDays` (e.g. `+1` for RFC 5545 exclusive `DTEND`).
    nonisolated static func formatICalAllDayDate(_ date: Date, addingDays: Int = 0) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let dayComps = calendar.dateComponents([.year, .month, .day], from: date)
        var anchorComps = DateComponents()
        anchorComps.year = dayComps.year ?? 2000
        anchorComps.month = dayComps.month ?? 1
        anchorComps.day = dayComps.day ?? 1
        anchorComps.hour = 12

        let anchorNoon = calendar.date(from: anchorComps) ?? date
        let shifted = addingDays == 0
            ? anchorNoon
            : (calendar.date(byAdding: .day, value: addingDays, to: anchorNoon) ?? anchorNoon)
        let finalComps = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(
            format: "%04d%02d%02d",
            locale: parserPOSIXLocale,
            finalComps.year ?? 2000,
            finalComps.month ?? 1,
            finalComps.day ?? 1
        )
    }

    nonisolated static func encodeEventPayload(_ event: QREventPayload) -> String {
        let trimmedTitle = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return "" }

        let trimmedLocation = event.location.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = event.eventDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let clampedEnd = max(event.startDate, event.endDate)

        var lines: [String] = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//PocketKit//QR Code Studio//EN",
            "BEGIN:VEVENT",
            "SUMMARY:\(escapeICalString(trimmedTitle))"
        ]

        if event.isAllDay {
            let startYMD = formatICalAllDayDate(event.startDate, addingDays: 0)
            let endExclusiveYMD = formatICalAllDayDate(clampedEnd, addingDays: 1)
            lines.append("DTSTART;VALUE=DATE:\(startYMD)")
            lines.append("DTEND;VALUE=DATE:\(endExclusiveYMD)")
        } else {
            lines.append("DTSTART:\(formatICalUTCDateTime(event.startDate))")
            lines.append("DTEND:\(formatICalUTCDateTime(clampedEnd))")
        }

        if !trimmedLocation.isEmpty {
            lines.append("LOCATION:\(escapeICalString(trimmedLocation))")
        }
        if !trimmedDescription.isEmpty {
            lines.append("DESCRIPTION:\(escapeICalString(trimmedDescription))")
        }

        lines.append("END:VEVENT")
        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n")
    }

    private struct ICalDuration: Sendable {
        let weeks: Int
        let days: Int
        let hours: Int
        let minutes: Int
        let seconds: Int

        nonisolated var totalDays: Int {
            weeks * 7 + days
        }

        nonisolated var totalSeconds: TimeInterval {
            TimeInterval((((weeks * 7 + days) * 24 + hours) * 60 + minutes) * 60 + seconds)
        }

        nonisolated var hasPositiveDuration: Bool {
            weeks > 0 || days > 0 || hours > 0 || minutes > 0 || seconds > 0
        }
    }

    /// Parses a positive RFC 5545 §3.3.6 `DURATION` value (`PT1H`, `PT30M`, `PT1H30M`,
    /// `P1D`, `P1DT2H30M`, `P2W`, etc.). Rejects negative, zero, or malformed values.
    private nonisolated static func parseICalDuration(_ raw: String) -> ICalDuration? {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !token.isEmpty else { return nil }

        if token.hasPrefix("-") {
            return nil
        }
        if token.hasPrefix("+") {
            token.removeFirst()
        }
        guard token.hasPrefix("P") else { return nil }
        token.removeFirst()
        guard !token.isEmpty else { return nil }

        var weeks = 0
        var days = 0
        var hours = 0
        var minutes = 0
        var seconds = 0

        var inTimeSection = false
        var seenComponent = false
        var seenTimeComponent = false
        var seenUnits: Set<Character> = []

        var index = token.startIndex
        while index < token.endIndex {
            let ch = token[index]
            if ch == "T" {
                guard !inTimeSection, weeks == 0 else { return nil }
                inTimeSection = true
                index = token.index(after: index)
                continue
            }

            let numStart = index
            while index < token.endIndex, token[index].isASCII, token[index].isNumber {
                index = token.index(after: index)
            }
            guard index > numStart, index < token.endIndex else { return nil }
            guard let amount = Int(token[numStart..<index]), amount >= 0, amount <= 1_000_000 else {
                return nil
            }

            let unit = token[index]
            index = token.index(after: index)

            if !inTimeSection {
                switch unit {
                case "W":
                    guard days == 0, !seenUnits.contains("W"), index == token.endIndex else { return nil }
                    weeks = amount
                case "D":
                    guard weeks == 0, !seenUnits.contains("D") else { return nil }
                    days = amount
                default:
                    return nil
                }
            } else {
                switch unit {
                case "H":
                    guard !seenUnits.contains("H"), !seenUnits.contains("M"), !seenUnits.contains("S") else {
                        return nil
                    }
                    hours = amount
                case "M":
                    guard !seenUnits.contains("M"), !seenUnits.contains("S") else { return nil }
                    minutes = amount
                case "S":
                    guard !seenUnits.contains("S") else { return nil }
                    seconds = amount
                default:
                    return nil
                }
                seenTimeComponent = true
            }

            seenUnits.insert(unit)
            seenComponent = true
        }

        guard seenComponent, (!inTimeSection || seenTimeComponent) else { return nil }
        let parsed = ICalDuration(weeks: weeks, days: days, hours: hours, minutes: minutes, seconds: seconds)
        guard parsed.hasPositiveDuration else { return nil }
        return parsed
    }

    private nonisolated static func computeICalEndDate(
        startDate: Date,
        isAllDay: Bool,
        duration: ICalDuration
    ) -> Date {
        if isAllDay {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current

            if duration.hours == 0 && duration.minutes == 0 && duration.seconds == 0 {
                // Anchor at local noon before adding days so DST transitions never shift the calendar day
                let startComps = calendar.dateComponents([.year, .month, .day], from: startDate)
                var noonComps = DateComponents()
                noonComps.year = startComps.year
                noonComps.month = startComps.month
                noonComps.day = startComps.day
                noonComps.hour = 12

                let inclusiveDayShift = max(0, duration.totalDays - 1)
                if let noonStart = calendar.date(from: noonComps),
                   let shiftedNoon = calendar.date(byAdding: .day, value: inclusiveDayShift, to: noonStart) {
                    let finalYMD = calendar.dateComponents([.year, .month, .day], from: shiftedNoon)
                    var endOfDayStart = DateComponents()
                    endOfDayStart.year = finalYMD.year
                    endOfDayStart.month = finalYMD.month
                    endOfDayStart.day = finalYMD.day
                    if let resolved = calendar.date(from: endOfDayStart) {
                        return max(startDate, QREventPayload.normalizeDate(resolved))
                    }
                }
            }

            var delta = DateComponents()
            delta.day = duration.totalDays
            delta.hour = duration.hours
            delta.minute = duration.minutes
            delta.second = duration.seconds
            let exclusiveEnd = calendar.date(byAdding: delta, to: startDate)
                ?? startDate.addingTimeInterval(duration.totalSeconds)
            let inclusiveEnd = calendar.date(byAdding: .day, value: -1, to: exclusiveEnd) ?? exclusiveEnd
            return max(startDate, QREventPayload.normalizeDate(inclusiveEnd))
        }

        let computed = startDate.addingTimeInterval(duration.totalSeconds)
        return max(startDate, QREventPayload.normalizeDate(computed))
    }

    private nonisolated static func parseICalEventPayload(_ normalized: String) -> QRDecodedImportPayload? {
        // RFC 5545 §3.1 line unfolding (continuation lines start with space or horizontal tab)
        var unfoldedLines: [String] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            if let first = rawLine.first, (first == " " || first == "\t"), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1].append(contentsOf: rawLine.dropFirst())
            } else {
                unfoldedLines.append(rawLine)
            }
        }

        var isInsideVEvent = false
        var nestedComponentDepth = 0
        var hasCompletedVEvent = false

        var summary = ""
        var location = ""
        var eventDescription = ""
        var parsedStart: (date: Date, isAllDay: Bool)?
        var parsedEnd: (date: Date, isAllDay: Bool)?
        var parsedDuration: ICalDuration?

        for line in unfoldedLines {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty { continue }

            guard let parsed = splitVCardLine(trimmedLine) else { continue }
            let prop = parsed.property
            let val = parsed.value.trimmingCharacters(in: .whitespaces)

            if prop == "BEGIN" {
                if !isInsideVEvent {
                    if val.caseInsensitiveCompare("VEVENT") == .orderedSame {
                        isInsideVEvent = true
                        nestedComponentDepth = 0
                    }
                } else {
                    nestedComponentDepth += 1
                }
                continue
            }

            if prop == "END" {
                if isInsideVEvent {
                    if nestedComponentDepth > 0 {
                        nestedComponentDepth -= 1
                    } else if val.caseInsensitiveCompare("VEVENT") == .orderedSame {
                        isInsideVEvent = false
                        hasCompletedVEvent = true
                        break
                    }
                }
                continue
            }

            guard isInsideVEvent, nestedComponentDepth == 0 else { continue }

            switch prop {
            case "SUMMARY":
                if summary.isEmpty {
                    summary = unescapeICalText(parsed.value)
                }
            case "LOCATION":
                if location.isEmpty {
                    location = unescapeICalText(parsed.value)
                }
            case "DESCRIPTION":
                if eventDescription.isEmpty {
                    eventDescription = unescapeICalText(parsed.value)
                }
            case "DTSTART":
                if parsedStart == nil {
                    parsedStart = parseICalDateValue(
                        parsed.value,
                        parameters: parsed.parameters,
                        isExclusiveAllDayEnd: false
                    )
                }
            case "DTEND":
                if parsedEnd == nil {
                    parsedEnd = parseICalDateValue(
                        parsed.value,
                        parameters: parsed.parameters,
                        isExclusiveAllDayEnd: true
                    )
                }
            case "DURATION":
                if parsedDuration == nil {
                    parsedDuration = parseICalDuration(parsed.value)
                }
            default:
                break
            }
        }

        guard hasCompletedVEvent,
              let startInfo = parsedStart else {
            return nil
        }

        let resolvedTitle = summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Untitled Event"
            : summary

        let isAllDay = startInfo.isAllDay
        let startDate = startInfo.date
        let endDate: Date
        if let endInfo = parsedEnd {
            endDate = max(startDate, endInfo.date)
        } else if let duration = parsedDuration {
            endDate = computeICalEndDate(startDate: startDate, isAllDay: isAllDay, duration: duration)
        } else {
            endDate = startDate
        }

        return .event(
            QREventPayload(
                title: resolvedTitle,
                location: location,
                isAllDay: isAllDay,
                startDate: startDate,
                endDate: endDate,
                eventDescription: eventDescription
            )
        )
    }

    private nonisolated static func parseICalDateValue(
        _ rawValue: String,
        parameters: [String: String],
        isExclusiveAllDayEnd: Bool
    ) -> (date: Date, isAllDay: Bool)? {
        let token = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !token.isEmpty else { return nil }

        let isExplicitDateOnly = parameters["VALUE"]?.uppercased() == "DATE"
        if isExplicitDateOnly || (token.count == 8 && token.allSatisfy({ $0.isASCII && $0.isNumber })) {
            let dateDigits = String(token.prefix(8))
            guard dateDigits.count == 8,
                  dateDigits.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let ymd = parseValidatedGregorianYMD(dateDigits) else {
                return nil
            }

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            var noonComps = DateComponents()
            noonComps.year = ymd.year
            noonComps.month = ymd.month
            noonComps.day = ymd.day
            noonComps.hour = 12

            guard let noonDate = calendar.date(from: noonComps) else { return nil }
            let adjustedNoon = isExclusiveAllDayEnd
                ? (calendar.date(byAdding: .day, value: -1, to: noonDate) ?? noonDate)
                : noonDate

            let finalYMD = calendar.dateComponents([.year, .month, .day], from: adjustedNoon)
            var startOfDayComps = DateComponents()
            startOfDayComps.year = finalYMD.year
            startOfDayComps.month = finalYMD.month
            startOfDayComps.day = finalYMD.day
            guard let resolvedDate = calendar.date(from: startOfDayComps) else { return nil }
            return (QREventPayload.normalizeDate(resolvedDate), true)
        }

        // Timed timestamp: `YYYYMMDDTHHMMSSZ`, `YYYYMMDDTHHMMSS`, `YYYYMMDDTHHMMZ`, or `YYYYMMDDTHHMM`
        let isUTC = token.hasSuffix("Z")
        let stripped = isUTC ? String(token.dropLast()) : token
        let parts = stripped.split(separator: "T", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }

        let datePart = String(parts[0])
        let timePart = String(parts[1])
        guard let ymd = parseValidatedGregorianYMD(datePart),
              (timePart.count == 6 || timePart.count == 4),
              timePart.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }

        let hStart = timePart.startIndex
        let mStart = timePart.index(hStart, offsetBy: 2)
        guard let hour = Int(timePart[hStart..<mStart]), (0...23).contains(hour) else {
            return nil
        }

        let minute: Int
        let second: Int
        if timePart.count == 6 {
            let sStart = timePart.index(mStart, offsetBy: 2)
            guard let m = Int(timePart[mStart..<sStart]),
                  let s = Int(timePart[sStart...]),
                  (0...59).contains(m),
                  (0...60).contains(s) else {
                return nil
            }
            minute = m
            second = min(s, 59)
        } else {
            guard let m = Int(timePart[mStart...]), (0...59).contains(m) else {
                return nil
            }
            minute = m
            second = 0
        }

        var calendar = Calendar(identifier: .gregorian)
        if isUTC {
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        } else if let tzid = parameters["TZID"], let resolvedTZ = TimeZone(identifier: tzid) {
            calendar.timeZone = resolvedTZ
        } else {
            calendar.timeZone = .current
        }

        var comps = DateComponents()
        comps.year = ymd.year
        comps.month = ymd.month
        comps.day = ymd.day
        comps.hour = hour
        comps.minute = minute
        comps.second = second

        guard let date = calendar.date(from: comps) else { return nil }
        return (QREventPayload.normalizeDate(date), false)
    }

    private nonisolated static func parseValidatedGregorianYMD(_ digits: String) -> (year: Int, month: Int, day: Int)? {
        guard digits.count == 8, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        let yStart = digits.startIndex
        let mStart = digits.index(yStart, offsetBy: 4)
        let dStart = digits.index(mStart, offsetBy: 2)
        guard let year = Int(digits[yStart..<mStart]),
              let month = Int(digits[mStart..<dStart]),
              let day = Int(digits[dStart...]),
              (1...9999).contains(year),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        let calendar = Calendar(identifier: .gregorian)
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = calendar.date(from: comps) else { return nil }
        let verified = calendar.dateComponents([.year, .month, .day], from: date)
        guard verified.year == year, verified.month == month, verified.day == day else {
            return nil
        }
        return (year, month, day)
    }

    // MARK: - Location (Google Maps, Apple Maps & `geo:` URI)

    nonisolated static func parseLatitude(_ raw: String) -> (value: Double, normalizedText: String)? {
        parseCoordinate(raw, validRange: -90.0...90.0)
    }

    nonisolated static func parseLongitude(_ raw: String) -> (value: Double, normalizedText: String)? {
        parseCoordinate(raw, validRange: -180.0...180.0)
    }

    nonisolated static func locationValidationError(latitude: String, longitude: String) -> String? {
        let trimmedLat = latitude.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLon = longitude.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLatInvalid = !trimmedLat.isEmpty && parseLatitude(trimmedLat) == nil
        let isLonInvalid = !trimmedLon.isEmpty && parseLongitude(trimmedLon) == nil

        if isLatInvalid && isLonInvalid {
            return "Latitude must be -90 to 90 and Longitude must be -180 to 180."
        } else if isLatInvalid {
            return "Latitude must be a valid decimal between -90 and 90."
        } else if isLonInvalid {
            return "Longitude must be a valid decimal between -180 and 180."
        }
        return nil
    }

    private nonisolated static func parseCoordinate(
        _ raw: String,
        validRange: ClosedRange<Double>
    ) -> (value: Double, normalizedText: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let value = Double(trimmed),
              value.isFinite,
              validRange.contains(value) else {
            return nil
        }

        let withoutLeadingPlus = trimmed.hasPrefix("+") ? String(trimmed.dropFirst()) : trimmed
        if isCanonicalDecimalLiteral(withoutLeadingPlus) {
            if value == 0 && withoutLeadingPlus.hasPrefix("-") {
                return (0, String(withoutLeadingPlus.dropFirst()))
            }
            return (value, withoutLeadingPlus)
        }

        var formatted = String(format: "%.6f", locale: parserPOSIXLocale, value)
        if formatted.contains(".") {
            while formatted.hasSuffix("0") {
                formatted.removeLast()
            }
            if formatted.hasSuffix(".") {
                formatted.removeLast()
            }
        }
        if formatted == "-0" {
            formatted = "0"
        }
        return (value, formatted)
    }

    private nonisolated static func isCanonicalDecimalLiteral(_ text: String) -> Bool {
        let body = text.hasPrefix("-") ? String(text.dropFirst()) : text
        guard !body.isEmpty else { return false }
        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 1 {
            return !parts[0].isEmpty && parts[0].allSatisfy { $0.isASCII && $0.isNumber }
        } else if parts.count == 2 {
            return !parts[0].isEmpty
                && !parts[1].isEmpty
                && parts[0].allSatisfy { $0.isASCII && $0.isNumber }
                && parts[1].allSatisfy { $0.isASCII && $0.isNumber }
        }
        return false
    }

    nonisolated static func encodeLocationPayload(_ location: QRLocationPayload) -> String {
        guard let lat = parseLatitude(location.latitude),
              let lon = parseLongitude(location.longitude) else {
            return ""
        }

        let coordPair = "\(lat.normalizedText),\(lon.normalizedText)"
        let trimmedLabel = location.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let encodedLabel = trimmedLabel.isEmpty ? "" : rfc3986PercentEncode(trimmedLabel)

        switch location.format {
        case .googleMaps:
            if encodedLabel.isEmpty {
                return "https://maps.google.com/?q=\(coordPair)"
            }
            return "https://maps.google.com/?q=\(coordPair)(\(encodedLabel))"

        case .appleMaps:
            if encodedLabel.isEmpty {
                return "https://maps.apple.com/?ll=\(coordPair)"
            }
            return "https://maps.apple.com/?ll=\(coordPair)&q=\(encodedLabel)"

        case .geoURI:
            if encodedLabel.isEmpty {
                return "geo:\(coordPair)"
            }
            return "geo:\(coordPair)?q=\(coordPair)(\(encodedLabel))"
        }
    }

    private nonisolated static func parseLocationPayload(_ trimmed: String) -> QRDecodedImportPayload? {
        // 1. Standard `geo:` URI (`geo:<lat>,<lon>` or `geo:<lat>,<lon>?q=<lat>,<lon>(<label>)`)
        if trimmed.count >= 4,
           trimmed.prefix(4).caseInsensitiveCompare("geo:") == .orderedSame {
            let remainder = String(trimmed.dropFirst(4))
            let parts = remainder.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            let rawCoordSection = String(parts[0])
            let coordBeforeParams = rawCoordSection
                .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
                .first
                .map(String.init) ?? rawCoordSection

            guard let baseCoords = parseCoordinatePair(coordBeforeParams) else {
                return nil
            }

            var resolvedLat = baseCoords.latitude
            var resolvedLon = baseCoords.longitude
            var label = ""

            if parts.count > 1 {
                let rawQuery = String(parts[1])
                for pair in parseRawQueryPairs(rawQuery) where pair.key == "q" {
                    if let parsedQ = parseCoordinateAndOptionalLabel(pair.rawValue) {
                        if resolvedLat == "0" && resolvedLon == "0" {
                            resolvedLat = parsedQ.latitude
                            resolvedLon = parsedQ.longitude
                        }
                        label = parsedQ.label
                    } else {
                        let decoded = (pair.rawValue.removingPercentEncoding ?? pair.rawValue)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !decoded.isEmpty {
                            label = decoded
                        }
                    }
                    break
                }
            }

            return .location(
                QRLocationPayload(
                    latitude: resolvedLat,
                    longitude: resolvedLon,
                    label: label,
                    format: .geoURI
                )
            )
        }

        // 2. HTTP(S) Apple Maps & Google Maps coordinate links
        guard let urlParts = splitHTTPURLComponents(trimmed) else {
            return nil
        }

        if urlParts.host == "maps.apple.com" {
            return parseAppleMapsLocation(rawQuery: urlParts.rawQuery)
        }

        if isGoogleMapsHostAndPath(host: urlParts.host, path: urlParts.path) {
            return parseGoogleMapsLocation(path: urlParts.path, rawQuery: urlParts.rawQuery)
        }

        return nil
    }

    private nonisolated static func parseAppleMapsLocation(rawQuery: String) -> QRDecodedImportPayload? {
        let queryPairs = parseRawQueryPairs(rawQuery)
        var coords: (latitude: String, longitude: String)?
        var rawQValue: String?

        for pair in queryPairs {
            switch pair.key {
            case "ll", "sll":
                if coords == nil {
                    let decoded = pair.rawValue.removingPercentEncoding ?? pair.rawValue
                    coords = parseCoordinatePair(decoded)
                }
            case "q":
                if rawQValue == nil {
                    rawQValue = pair.rawValue
                }
            default:
                break
            }
        }

        if let coords {
            var label = ""
            if let rawQValue {
                let decodedQ = (rawQValue.removingPercentEncoding ?? rawQValue)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let qParsed = parseCoordinateAndOptionalLabel(rawQValue),
                   qParsed.latitude == coords.latitude,
                   qParsed.longitude == coords.longitude {
                    label = qParsed.label
                } else if decodedQ != "\(coords.latitude),\(coords.longitude)" {
                    label = decodedQ
                }
            }
            return .location(
                QRLocationPayload(
                    latitude: coords.latitude,
                    longitude: coords.longitude,
                    label: label,
                    format: .appleMaps
                )
            )
        }

        if let rawQValue, let qParsed = parseCoordinateAndOptionalLabel(rawQValue) {
            return .location(
                QRLocationPayload(
                    latitude: qParsed.latitude,
                    longitude: qParsed.longitude,
                    label: qParsed.label,
                    format: .appleMaps
                )
            )
        }

        return nil
    }

    private nonisolated static func parseGoogleMapsLocation(
        path: String,
        rawQuery: String
    ) -> QRDecodedImportPayload? {
        let queryPairs = parseRawQueryPairs(rawQuery)
        for pair in queryPairs where pair.key == "q" || pair.key == "query" || pair.key == "ll" {
            if let parsed = parseCoordinateAndOptionalLabel(pair.rawValue) {
                return .location(
                    QRLocationPayload(
                        latitude: parsed.latitude,
                        longitude: parsed.longitude,
                        label: parsed.label,
                        format: .googleMaps
                    )
                )
            }
        }

        // Also support Google Maps `/maps/@<lat>,<lon>,...` and `/maps/place/<label>/@<lat>,<lon>,...`
        let segments = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        for (idx, segment) in segments.enumerated() where segment.hasPrefix("@") {
            let afterAt = String(segment.dropFirst())
            if let coords = parseCoordinatePair(afterAt) {
                var placeLabel = ""
                if idx >= 2, segments[idx - 2].lowercased() == "place" {
                    let rawPlace = segments[idx - 1].replacingOccurrences(of: "+", with: "%20")
                    placeLabel = (rawPlace.removingPercentEncoding ?? segments[idx - 1])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return .location(
                    QRLocationPayload(
                        latitude: coords.latitude,
                        longitude: coords.longitude,
                        label: placeLabel,
                        format: .googleMaps
                    )
                )
            }
        }

        return nil
    }

    private nonisolated static func parseCoordinatePair(_ raw: String) -> (latitude: String, longitude: String)? {
        let decoded = (raw.removingPercentEncoding ?? raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let components = decoded.split(separator: ",", omittingEmptySubsequences: false)
        guard components.count >= 2 else { return nil }
        guard let lat = parseLatitude(String(components[0])),
              let lon = parseLongitude(String(components[1])) else {
            return nil
        }
        return (lat.normalizedText, lon.normalizedText)
    }

    private nonisolated static func parseCoordinateAndOptionalLabel(
        _ rawQueryValue: String
    ) -> (latitude: String, longitude: String, label: String)? {
        let trimmed = rawQueryValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Check `<lat>,<lon>(<percentEncodedLabel>)` BEFORE decoding so encoded `%28`/`%29`
        // inside the label never collide with the outer wrapper parentheses.
        if trimmed.hasSuffix(")"), let openParen = trimmed.firstIndex(of: "(") {
            let coordPart = String(trimmed[..<openParen])
            let innerStart = trimmed.index(after: openParen)
            let innerEnd = trimmed.index(before: trimmed.endIndex)
            if innerStart <= innerEnd, let coords = parseCoordinatePair(coordPart) {
                let rawLabel = String(trimmed[innerStart..<innerEnd])
                let decodedLabel = (rawLabel.removingPercentEncoding ?? rawLabel)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (coords.latitude, coords.longitude, decodedLabel)
            }
        }

        // 2. Check after percent-decoding (handles third-party `%2C` commas or `%28...%29` wrappers)
        let decoded = (trimmed.removingPercentEncoding ?? trimmed)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if decoded.hasSuffix(")"), let openParen = decoded.firstIndex(of: "(") {
            let coordPart = String(decoded[..<openParen])
            let innerStart = decoded.index(after: openParen)
            let innerEnd = decoded.index(before: decoded.endIndex)
            if innerStart <= innerEnd, let coords = parseCoordinatePair(coordPart) {
                let label = String(decoded[innerStart..<innerEnd])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (coords.latitude, coords.longitude, label)
            }
        }

        let commaParts = decoded.split(separator: ",", omittingEmptySubsequences: false)
        if commaParts.count == 2, let coords = parseCoordinatePair(decoded) {
            return (coords.latitude, coords.longitude, "")
        }

        return nil
    }

    private nonisolated static func splitHTTPURLComponents(
        _ urlString: String
    ) -> (host: String, path: String, rawQuery: String, rawFragment: String)? {
        let afterScheme: String
        if urlString.count > 8, urlString.prefix(8).caseInsensitiveCompare("https://") == .orderedSame {
            afterScheme = String(urlString.dropFirst(8))
        } else if urlString.count > 7, urlString.prefix(7).caseInsensitiveCompare("http://") == .orderedSame {
            afterScheme = String(urlString.dropFirst(7))
        } else {
            return nil
        }

        let fragmentParts = afterScheme.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let beforeFragment = String(fragmentParts[0])
        let rawFragment = fragmentParts.count > 1
            ? String(fragmentParts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""

        let queryParts = beforeFragment.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let authorityAndPath = String(queryParts[0])
        let rawQuery = queryParts.count > 1 ? String(queryParts[1]) : ""

        let rawAuthority: String
        let path: String
        if let slashIndex = authorityAndPath.firstIndex(of: "/") {
            rawAuthority = String(authorityAndPath[..<slashIndex])
            path = String(authorityAndPath[slashIndex...])
        } else {
            rawAuthority = authorityAndPath
            path = "/"
        }

        let withoutUser = rawAuthority.split(separator: "@").last.map(String.init) ?? rawAuthority
        let host = (withoutUser.split(separator: ":").first.map(String.init) ?? withoutUser)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !host.isEmpty else { return nil }

        return (host, path, rawQuery, rawFragment)
    }

    private nonisolated static func isGoogleMapsHostAndPath(host: String, path: String) -> Bool {
        if host == "maps.google.com"
            || host == "www.maps.google.com"
            || host.hasPrefix("maps.google.")
            || host.hasPrefix("www.maps.google.") {
            return true
        }
        let isGoogleDomain = host == "google.com"
            || host == "www.google.com"
            || host.hasPrefix("google.")
            || host.hasPrefix("www.google.")
        if isGoogleDomain {
            let loweredPath = path.lowercased()
            return loweredPath == "/maps" || loweredPath.hasPrefix("/maps/")
        }
        return false
    }

    // MARK: - WhatsApp (Click-to-Chat — `https://wa.me/...`)

    /// Extracts ASCII digits only for WhatsApp Click-to-Chat links, stripping a leading
    /// international call prefix `"00"` when more than 2 digits exist.
    nonisolated static func sanitizeWhatsAppDigits(_ raw: String) -> String {
        var digits = ""
        digits.reserveCapacity(raw.count)
        for ch in raw where ch.isASCII && ch.isNumber {
            digits.append(ch)
        }
        if digits.hasPrefix("00"), digits.count > 2 {
            digits = String(digits.dropFirst(2))
        }
        return digits
    }

    nonisolated static func encodeWhatsAppPayload(_ whatsapp: QRWhatsAppPayload) -> String {
        let digits = sanitizeWhatsAppDigits(whatsapp.phoneNumber)
        guard !digits.isEmpty else { return "" }

        let normalizedMessage = whatsapp.message
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let hasMessage = !normalizedMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        guard hasMessage else {
            return "https://wa.me/\(digits)"
        }
        return "https://wa.me/\(digits)?text=\(rfc3986PercentEncode(normalizedMessage))"
    }

    private nonisolated static func parseWhatsAppPayload(_ trimmed: String) -> QRDecodedImportPayload? {
        guard let urlParts = splitHTTPURLComponents(trimmed) else {
            return nil
        }

        let host = urlParts.host
        let segments = urlParts.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)

        // 1. `wa.me/<digits>` (with optional `?text=`)
        if host == "wa.me" || host == "www.wa.me" {
            guard segments.count == 1 else { return nil }
            let rawSegment = segments[0]
            let decodedSegment = (rawSegment.removingPercentEncoding ?? rawSegment)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !decodedSegment.isEmpty,
                  !decodedSegment.contains(where: { $0.isLetter }) else {
                return nil
            }
            let digits = sanitizeWhatsAppDigits(decodedSegment)
            guard !digits.isEmpty else { return nil }

            var message = ""
            for pair in parseRawQueryPairs(urlParts.rawQuery) where pair.key == "text" {
                let decoded = pair.rawValue.replacingOccurrences(of: "+", with: "%20").removingPercentEncoding ?? pair.rawValue
                message = decoded
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                break
            }

            return .whatsapp(
                QRWhatsAppPayload(
                    phoneNumber: "+\(digits)",
                    message: message
                )
            )
        }

        // 2. `api.whatsapp.com/send?phone=<digits>&text=...`
        if host == "api.whatsapp.com" {
            guard segments.count == 1,
                  segments[0].caseInsensitiveCompare("send") == .orderedSame else {
                return nil
            }

            var rawPhone: String?
            var message = ""
            for pair in parseRawQueryPairs(urlParts.rawQuery) {
                switch pair.key {
                case "phone":
                    if rawPhone == nil {
                        rawPhone = pair.rawValue.removingPercentEncoding ?? pair.rawValue
                    }
                case "text":
                    let decoded = pair.rawValue.replacingOccurrences(of: "+", with: "%20").removingPercentEncoding ?? pair.rawValue
                    message = decoded
                        .replacingOccurrences(of: "\r\n", with: "\n")
                        .replacingOccurrences(of: "\r", with: "\n")
                default:
                    break
                }
            }

            guard let phoneValue = rawPhone?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !phoneValue.isEmpty,
                  !phoneValue.contains(where: { $0.isLetter }) else {
                return nil
            }
            let digits = sanitizeWhatsAppDigits(phoneValue)
            guard !digits.isEmpty else { return nil }

            return .whatsapp(
                QRWhatsAppPayload(
                    phoneNumber: "+\(digits)",
                    message: message
                )
            )
        }

        return nil
    }

    // MARK: - Social (Unified 9-Platform Profile Link Builder)

    private nonisolated static func acceptedHosts(for platform: QRSocialPlatform) -> Set<String> {
        switch platform {
        case .linkedin:
            return ["linkedin.com", "www.linkedin.com", "m.linkedin.com"]
        case .github:
            return ["github.com", "www.github.com"]
        case .instagram:
            return ["instagram.com", "www.instagram.com", "m.instagram.com"]
        case .x:
            return ["x.com", "www.x.com", "mobile.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com"]
        case .threads:
            return ["threads.com", "www.threads.com", "threads.net", "www.threads.net"]
        case .reddit:
            return ["reddit.com", "www.reddit.com", "old.reddit.com", "m.reddit.com", "np.reddit.com"]
        case .youtube:
            return ["youtube.com", "www.youtube.com", "m.youtube.com"]
        case .facebook:
            return ["facebook.com", "www.facebook.com", "m.facebook.com", "fb.com", "www.fb.com"]
        case .telegram:
            return ["t.me", "www.t.me", "telegram.me", "www.telegram.me", "telegram.dog", "www.telegram.dog"]
        }
    }

    private nonisolated static func looksLikeSocialDomainURL(
        _ text: String,
        for platform: QRSocialPlatform
    ) -> Bool {
        let firstPart = text
            .split(whereSeparator: { $0 == "/" || $0 == "?" || $0 == "#" })
            .first
            .map(String.init)?
            .lowercased() ?? ""
        return acceptedHosts(for: platform).contains(firstPart)
    }

    private nonisolated static func extractHandleFromPastedPlatformURL(
        _ urlString: String,
        for platform: QRSocialPlatform
    ) -> String? {
        guard let urlParts = splitHTTPURLComponents(urlString),
              acceptedHosts(for: platform).contains(urlParts.host) else {
            return nil
        }

        let segments = urlParts.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        guard !segments.isEmpty else { return nil }

        switch platform {
        case .linkedin:
            if segments.count >= 2, segments[0].caseInsensitiveCompare("in") == .orderedSame {
                return segments[1]
            }
            return nil

        case .reddit:
            if segments.count >= 2,
               (segments[0].caseInsensitiveCompare("user") == .orderedSame
                || segments[0].caseInsensitiveCompare("u") == .orderedSame) {
                return segments[1]
            }
            return nil

        case .threads, .youtube:
            let first = segments[0]
            if first.hasPrefix("@") {
                return String(first.dropFirst())
            }
            return first

        case .github, .instagram, .x, .facebook, .telegram:
            return segments[0]
        }
    }

    /// Normalizes a Social handle by trimming whitespace, stripping leading `@` and
    /// leading/trailing `/`, removing Reddit `u/` or `user/` prefixes, and extracting
    /// the clean handle if the user pasted a full URL for the selected platform.
    nonisolated static func normalizeSocialHandle(
        _ raw: String,
        for platform: QRSocialPlatform
    ) -> String {
        var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return "" }

        let lowered = candidate.lowercased()
        let urlToInspect: String?
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            urlToInspect = candidate
        } else if looksLikeSocialDomainURL(candidate, for: platform) {
            urlToInspect = "https://\(candidate)"
        } else {
            urlToInspect = nil
        }

        if let urlString = urlToInspect {
            guard let extracted = extractHandleFromPastedPlatformURL(urlString, for: platform) else {
                return ""
            }
            candidate = extracted
        }

        let slashAndSpace = CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines)
        candidate = candidate.trimmingCharacters(in: slashAndSpace)

        switch platform {
        case .reddit:
            if candidate.count >= 5,
               candidate.prefix(5).caseInsensitiveCompare("user/") == .orderedSame {
                candidate = String(candidate.dropFirst(5))
            } else if candidate.count >= 2,
                      candidate.prefix(2).caseInsensitiveCompare("u/") == .orderedSame {
                candidate = String(candidate.dropFirst(2))
            }
        case .linkedin:
            if candidate.count >= 3,
               candidate.prefix(3).caseInsensitiveCompare("in/") == .orderedSame {
                candidate = String(candidate.dropFirst(3))
            }
        case .github, .instagram, .x, .threads, .youtube, .facebook, .telegram:
            break
        }

        candidate = candidate.trimmingCharacters(in: slashAndSpace)
        while candidate.hasPrefix("@") {
            candidate.removeFirst()
        }
        candidate = candidate.trimmingCharacters(in: slashAndSpace)

        if let decoded = candidate.removingPercentEncoding {
            candidate = decoded.trimmingCharacters(in: slashAndSpace)
        }

        guard !candidate.isEmpty,
              !candidate.contains("/"),
              !candidate.contains(where: { $0.isWhitespace }) else {
            return ""
        }
        return candidate
    }

    nonisolated static func encodeSocialPayload(_ social: QRSocialPayload) -> String {
        let normalizedHandle = normalizeSocialHandle(social.handle, for: social.platform)
        guard !normalizedHandle.isEmpty else { return "" }
        let encodedHandle = rfc3986PercentEncode(normalizedHandle)
        return social.platform.profileURL(forNormalizedHandle: encodedHandle)
    }

    private nonisolated static let reservedGitHubSegments: Set<String> = [
        "about", "apps", "collections", "contact", "customer-stories", "enterprise",
        "events", "explore", "features", "issues", "join", "login", "marketplace",
        "new", "notifications", "organizations", "orgs", "pricing", "pulls",
        "readme", "resources", "search", "security", "settings", "signup",
        "site", "solutions", "sponsors", "topics", "trending"
    ]

    private nonisolated static let reservedInstagramSegments: Set<String> = [
        "about", "accounts", "challenge", "developer", "direct", "directory",
        "explore", "legal", "lite", "p", "reel", "reels", "session", "stories", "tv"
    ]

    private nonisolated static let reservedXSegments: Set<String> = [
        "about", "compose", "download", "explore", "hashtag", "home", "i",
        "intent", "jobs", "login", "messages", "notifications", "privacy",
        "search", "settings", "share", "signup", "tos"
    ]

    private nonisolated static let reservedFacebookSegments: Set<String> = [
        "about", "bookmarks", "events", "friends", "fundraisers", "gaming",
        "groups", "hashtag", "help", "login", "login.php", "marketplace",
        "messages", "notifications", "pages", "people", "permalink.php", "pg",
        "photo", "photo.php", "photos", "policies", "privacy", "profile.php",
        "reel", "reels", "reg", "search", "settings", "share.php", "sharer.php",
        "stories", "videos", "watch"
    ]

    private nonisolated static let reservedTelegramSegments: Set<String> = [
        "addemoji", "addlist", "addstickers", "addtheme", "bg", "boost", "c",
        "giftcode", "invoice", "iv", "joinchat", "login", "nft", "proxy", "s",
        "setlanguage", "share", "socks"
    ]

    private nonisolated static func parseSocialPayload(_ trimmed: String) -> QRDecodedImportPayload? {
        guard let urlParts = splitHTTPURLComponents(trimmed),
              urlParts.rawQuery.isEmpty,
              urlParts.rawFragment.isEmpty else {
            return nil
        }

        let host = urlParts.host
        let segments = urlParts.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        guard !segments.isEmpty else { return nil }

        func cleanDecodedHandle(_ rawSegment: String, stripLeadingAt: Bool = false) -> String? {
            var decoded = (rawSegment.removingPercentEncoding ?? rawSegment)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if stripLeadingAt {
                guard decoded.hasPrefix("@") else { return nil }
                decoded.removeFirst()
            } else if decoded.hasPrefix("@") {
                decoded.removeFirst()
            }
            guard !decoded.isEmpty,
                  !decoded.contains("/"),
                  !decoded.contains(where: { $0.isWhitespace }) else {
                return nil
            }
            return decoded
        }

        // 1. LinkedIn: `linkedin.com/in/<handle>` (exactly 2 segments)
        if acceptedHosts(for: .linkedin).contains(host) {
            guard segments.count == 2,
                  segments[0].caseInsensitiveCompare("in") == .orderedSame,
                  let handle = cleanDecodedHandle(segments[1]) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .linkedin, handle: handle))
        }

        // 2. GitHub: `github.com/<handle>` (exactly 1 non-reserved segment)
        if acceptedHosts(for: .github).contains(host) {
            guard segments.count == 1,
                  let handle = cleanDecodedHandle(segments[0]),
                  !reservedGitHubSegments.contains(handle.lowercased()) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .github, handle: handle))
        }

        // 3. Instagram: `instagram.com/<handle>` (exactly 1 non-reserved segment)
        if acceptedHosts(for: .instagram).contains(host) {
            guard segments.count == 1,
                  let handle = cleanDecodedHandle(segments[0]),
                  !reservedInstagramSegments.contains(handle.lowercased()) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .instagram, handle: handle))
        }

        // 4. X (Twitter): `x.com/<handle>` or `twitter.com/<handle>` (exactly 1 non-reserved segment)
        if acceptedHosts(for: .x).contains(host) {
            guard segments.count == 1,
                  let handle = cleanDecodedHandle(segments[0]),
                  !reservedXSegments.contains(handle.lowercased()) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .x, handle: handle))
        }

        // 5. Threads: `threads.com/@<handle>` or `threads.net/@<handle>` (exactly 1 `@`-prefixed segment)
        if acceptedHosts(for: .threads).contains(host) {
            guard segments.count == 1,
                  let handle = cleanDecodedHandle(segments[0], stripLeadingAt: true) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .threads, handle: handle))
        }

        // 6. Reddit: `reddit.com/user/<handle>` or `reddit.com/u/<handle>` (exactly 2 segments)
        if acceptedHosts(for: .reddit).contains(host) {
            guard segments.count == 2,
                  (segments[0].caseInsensitiveCompare("user") == .orderedSame
                   || segments[0].caseInsensitiveCompare("u") == .orderedSame),
                  let handle = cleanDecodedHandle(segments[1]) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .reddit, handle: handle))
        }

        // 7. YouTube: `youtube.com/@<handle>` (exactly 1 `@`-prefixed segment)
        if acceptedHosts(for: .youtube).contains(host) {
            guard segments.count == 1,
                  let handle = cleanDecodedHandle(segments[0], stripLeadingAt: true) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .youtube, handle: handle))
        }

        // 8. Facebook: `facebook.com/<handle>` or `fb.com/<handle>` (exactly 1 non-reserved segment)
        if acceptedHosts(for: .facebook).contains(host) {
            guard segments.count == 1,
                  let handle = cleanDecodedHandle(segments[0]),
                  !reservedFacebookSegments.contains(handle.lowercased()),
                  !handle.lowercased().hasSuffix(".php") else {
                return nil
            }
            return .social(QRSocialPayload(platform: .facebook, handle: handle))
        }

        // 9. Telegram: `t.me/<handle>` (exactly 1 non-reserved, non-invite segment)
        if acceptedHosts(for: .telegram).contains(host) {
            guard segments.count == 1,
                  !segments[0].hasPrefix("+"),
                  let handle = cleanDecodedHandle(segments[0]),
                  !reservedTelegramSegments.contains(handle.lowercased()) else {
                return nil
            }
            return .social(QRSocialPayload(platform: .telegram, handle: handle))
        }

        return nil
    }

    // MARK: - Wi-Fi Reverse-Parser

    private nonisolated static func parseWifiPayload(_ body: String) -> QRDecodedImportPayload? {
        var ssid = ""
        var hasSSID = false
        var password = ""
        var rawEncryption = ""
        var rawHidden = ""
        var rawIdentity = ""
        var rawEAPMethod = ""
        var rawPhase2 = ""
        var rawAnonymousIdentity = ""

        var index = body.startIndex
        while index < body.endIndex {
            // Skip empty segments (such as trailing `;;`)
            if body[index] == ";" {
                index = body.index(after: index)
                continue
            }

            // Read token key up to unescaped `:` or `;`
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

            // Read token value up to unescaped `;`, unescaping ZXing Wi-Fi escapes (`\\`, `\;`, `\:`, `\,`, `\"`)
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

            switch key {
            case "S":
                ssid = value
                hasSSID = true
            case "P":
                password = value
            case "T":
                rawEncryption = value
            case "H":
                rawHidden = value
            case "I":
                rawIdentity = value
            case "E":
                rawEAPMethod = value
            case "PH2":
                rawPhase2 = value
            case "A":
                rawAnonymousIdentity = value
            default:
                break
            }
        }

        guard hasSSID, !ssid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let security: QRWiFiSecurityType
        if rawEncryption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !rawEAPMethod.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            security = .wpa2EAP
        } else {
            security = QRWiFiSecurityType.from(
                rawOrWireValue: rawEncryption,
                hasPassword: !password.isEmpty
            )
        }

        let normalizedHidden = rawHidden
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let isHidden = normalizedHidden == "true" || normalizedHidden == "1"

        if security == .wpa2EAP {
            let eapMethod = QRWiFiEAPMethod.from(rawValue: rawEAPMethod) ?? .peap
            let eapPhase2: QRWiFiPhase2Method = eapMethod.supportsPhase2
                ? QRWiFiPhase2Method.from(rawValue: rawPhase2)
                : .none
            return .wifi(
                ssid: ssid,
                password: password,
                encryption: security.rawValue,
                isHidden: isHidden,
                eapIdentity: rawIdentity,
                eapMethod: eapMethod,
                eapPhase2Method: eapPhase2,
                eapAnonymousIdentity: rawAnonymousIdentity
            )
        }

        return .wifi(
            ssid: ssid,
            password: security == .none ? "" : password,
            encryption: security.rawValue,
            isHidden: isHidden
        )
    }

    // MARK: - vCard Reverse-Parser

    private nonisolated static func parseVCardPayload(_ normalized: String) -> QRDecodedImportPayload? {
        // RFC 2425 / 6350 line unfolding: continuation lines begin with a single space or tab
        var unfoldedLines: [String] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            if let first = rawLine.first, (first == " " || first == "\t"), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1].append(contentsOf: rawLine.dropFirst())
            } else {
                unfoldedLines.append(rawLine)
            }
        }

        var hasEndMarker = false
        var formattedName = ""
        var structuredFirstName = ""
        var structuredLastName = ""
        var hasStructuredName = false

        var organization = ""
        var department = ""
        var title = ""

        var mobilePhone = ""
        var workPhone = ""
        var homePhone = ""

        var email = ""
        var website = ""

        var hasAddress = false
        var street = ""
        var city = ""
        var state = ""
        var postalCode = ""
        var country = ""

        var nickname = ""
        var birthday = ""
        var linkedIn = ""
        var gitHub = ""
        var notes = ""

        for line in unfoldedLines {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty { continue }

            guard let parsed = splitVCardLine(trimmedLine) else {
                continue
            }

            let propertyName = parsed.property
            let typeTokens = parsed.typeTokens
            let parameters = parsed.parameters
            let rawValue = parsed.value

            if propertyName == "END",
               rawValue.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("VCARD") == .orderedSame {
                hasEndMarker = true
                break
            }

            switch propertyName {
            case "FN":
                if formattedName.isEmpty {
                    formattedName = unescapeVCardSingleLine(rawValue)
                }

            case "N":
                if !hasStructuredName {
                    // RFC 2426: Family;Given;Additional;Prefix;Suffix
                    let parts = splitUnescapedSemicolons(rawValue).map { unescapeVCardSingleLine($0) }
                    let family = parts.count > 0 ? parts[0] : ""
                    let given = parts.count > 1 ? parts[1] : ""
                    let additional = parts.count > 2 ? parts[2] : ""
                    let prefix = parts.count > 3 ? parts[3] : ""
                    let suffix = parts.count > 4 ? parts[4] : ""

                    let first = [prefix, given, additional].filter { !$0.isEmpty }.joined(separator: " ")
                    let last = [family, suffix].filter { !$0.isEmpty }.joined(separator: " ")
                    if !first.isEmpty || !last.isEmpty {
                        structuredFirstName = first
                        structuredLastName = last
                        hasStructuredName = true
                    }
                }

            case "ORG":
                if organization.isEmpty && department.isEmpty {
                    let parts = splitUnescapedSemicolons(rawValue).map { unescapeVCardSingleLine($0) }
                    if let firstOrg = parts.first {
                        organization = firstOrg
                    }
                    if parts.count > 1 {
                        department = parts.dropFirst()
                            .filter { !$0.isEmpty }
                            .joined(separator: ", ")
                    }
                }

            case "TITLE":
                if title.isEmpty {
                    title = unescapeVCardSingleLine(rawValue)
                }

            case "TEL":
                var value = unescapeVCardSingleLine(rawValue)
                if value.count >= 4, value.prefix(4).caseInsensitiveCompare("tel:") == .orderedSame {
                    value = String(value.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                }
                guard !value.isEmpty else { continue }

                if typeTokens.contains("CELL") || typeTokens.contains("MOBILE") || typeTokens.contains("IPHONE") {
                    if mobilePhone.isEmpty { mobilePhone = value }
                } else if typeTokens.contains("WORK") {
                    if workPhone.isEmpty { workPhone = value }
                } else if typeTokens.contains("HOME") {
                    if homePhone.isEmpty { homePhone = value }
                } else {
                    // Legacy plain `TEL:` or untyped number cascades cleanly without losing data
                    if mobilePhone.isEmpty {
                        mobilePhone = value
                    } else if workPhone.isEmpty {
                        workPhone = value
                    } else if homePhone.isEmpty {
                        homePhone = value
                    }
                }

            case "EMAIL":
                if email.isEmpty {
                    var value = unescapeVCardSingleLine(rawValue)
                    if value.count >= 7, value.prefix(7).caseInsensitiveCompare("mailto:") == .orderedSame {
                        value = String(value.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                    }
                    email = value
                }

            case "URL":
                if website.isEmpty {
                    website = unescapeVCardSingleLine(rawValue)
                }

            case "ADR":
                if !hasAddress {
                    // ADR: POBox;Extended;Street;Locality;Region;PostalCode;Country
                    let parts = splitUnescapedSemicolons(rawValue)
                        .map { unescapeVCardSingleLine($0, newlineReplacement: ", ") }
                    if parts.count == 1 {
                        // Legacy flat single-field ADR without semicolons
                        let flat = parts[0]
                        if !flat.isEmpty {
                            street = flat
                            hasAddress = true
                        }
                    } else {
                        let poBox = parts.count > 0 ? parts[0] : ""
                        let extended = parts.count > 1 ? parts[1] : ""
                        let streetPart = parts.count > 2 ? parts[2] : ""
                        let parsedStreet = [poBox, extended, streetPart]
                            .filter { !$0.isEmpty }
                            .joined(separator: ", ")
                        let parsedCity = parts.count > 3 ? parts[3] : ""
                        let parsedState = parts.count > 4 ? parts[4] : ""
                        let parsedPostal = parts.count > 5 ? parts[5] : ""
                        let parsedCountry = parts.count > 6 ? parts[6] : ""

                        if ![parsedStreet, parsedCity, parsedState, parsedPostal, parsedCountry]
                            .allSatisfy(\.isEmpty) {
                            street = parsedStreet
                            city = parsedCity
                            state = parsedState
                            postalCode = parsedPostal
                            country = parsedCountry
                            hasAddress = true
                        }
                    }
                }

            case "NICKNAME":
                if nickname.isEmpty {
                    nickname = unescapeVCardSingleLine(rawValue)
                }

            case "BDAY":
                if birthday.isEmpty {
                    birthday = normalizeVCardBirthday(unescapeVCardSingleLine(rawValue))
                }

            case "X-SOCIALPROFILE":
                var value = unescapeVCardSingleLine(rawValue)
                if value.isEmpty, let xUser = parameters["X-USER"] {
                    value = unescapeVCardSingleLine(xUser)
                }
                guard !value.isEmpty else { continue }
                if typeTokens.contains("LINKEDIN"), linkedIn.isEmpty {
                    linkedIn = value
                } else if typeTokens.contains("GITHUB"), gitHub.isEmpty {
                    gitHub = value
                }

            case "NOTE":
                if notes.isEmpty {
                    notes = unescapeVCardText(rawValue, newlineReplacement: "\n")
                }

            default:
                break
            }
        }

        let resolvedFirstName: String
        let resolvedLastName: String
        if hasStructuredName {
            resolvedFirstName = structuredFirstName
            resolvedLastName = structuredLastName
        } else if !formattedName.isEmpty {
            let isOrganizationOrNicknameFallback =
                (!organization.isEmpty && formattedName == organization)
                || (!nickname.isEmpty && formattedName == nickname)
            if isOrganizationOrNicknameFallback {
                resolvedFirstName = ""
                resolvedLastName = ""
            } else {
                let split = splitFullName(formattedName)
                resolvedFirstName = split.firstName
                resolvedLastName = split.lastName
            }
        } else {
            resolvedFirstName = ""
            resolvedLastName = ""
        }

        let contact = QRContactPayload(
            firstName: resolvedFirstName,
            lastName: resolvedLastName,
            organization: organization,
            department: department,
            title: title,
            mobilePhone: mobilePhone,
            workPhone: workPhone,
            homePhone: homePhone,
            email: email,
            website: website,
            street: street,
            city: city,
            state: state,
            postalCode: postalCode,
            country: country,
            nickname: nickname,
            birthday: birthday,
            linkedIn: linkedIn,
            gitHub: gitHub,
            notes: notes
        )

        guard hasEndMarker || contact.hasAnyContent else {
            return nil
        }
        guard contact.hasAnyContent else {
            return nil
        }

        return .contact(contact)
    }

    /// Splits a vCard / iCalendar content line into its normalized uppercase property name
    /// (with any group prefix like `item1.` stripped), parsed uppercase `TYPE` parameter tokens,
    /// parameter dictionary, and raw value.
    private nonisolated static func splitVCardLine(
        _ line: String
    ) -> (property: String, typeTokens: Set<String>, parameters: [String: String], value: String)? {
        var inQuotes = false
        var colonIndex: String.Index?

        var index = line.startIndex
        while index < line.endIndex {
            let ch = line[index]
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == ":" && !inQuotes {
                colonIndex = index
                break
            }
            index = line.index(after: index)
        }

        guard let foundColon = colonIndex else { return nil }
        let header = String(line[..<foundColon])
        let value = String(line[line.index(after: foundColon)...])

        let headerSegments = splitUnquotedSemicolons(header)
        guard let rawNamePart = headerSegments.first else { return nil }

        let ungrouped = rawNamePart.split(separator: ".").last.map(String.init) ?? rawNamePart
        let property = ungrouped
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard !property.isEmpty else { return nil }

        var typeTokens: Set<String> = []
        var parameters: [String: String] = [:]

        for segment in headerSegments.dropFirst() {
            let trimmedSegment = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSegment.isEmpty else { continue }

            if let equalsIndex = trimmedSegment.firstIndex(of: "=") {
                let paramName = String(trimmedSegment[..<equalsIndex])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                var paramValue = String(trimmedSegment[trimmedSegment.index(after: equalsIndex)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if paramValue.count >= 2, paramValue.hasPrefix("\""), paramValue.hasSuffix("\"") {
                    paramValue = String(paramValue.dropFirst().dropLast())
                }
                guard !paramName.isEmpty else { continue }
                parameters[paramName] = paramValue

                if paramName == "TYPE" {
                    for token in paramValue.split(separator: ",") {
                        let cleaned = token
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                            .uppercased()
                        if !cleaned.isEmpty {
                            typeTokens.insert(cleaned)
                        }
                    }
                }
            } else {
                // vCard 2.1 bare type tokens such as `TEL;CELL:` or `TEL;WORK:`
                for token in trimmedSegment.split(separator: ",") {
                    let cleaned = token
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .uppercased()
                    if !cleaned.isEmpty {
                        typeTokens.insert(cleaned)
                    }
                }
            }
        }

        return (property, typeTokens, parameters, value)
    }

    private nonisolated static func splitUnquotedSemicolons(_ string: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inQuotes = false

        for ch in string {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch == ";" && !inQuotes {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        return parts
    }

    private nonisolated static func splitUnescapedSemicolons(_ string: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var index = string.startIndex

        while index < string.endIndex {
            let ch = string[index]
            if ch == "\\" {
                let next = string.index(after: index)
                if next < string.endIndex {
                    current.append(ch)
                    current.append(string[next])
                    index = string.index(after: next)
                    continue
                }
            }
            if ch == ";" {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            index = string.index(after: index)
        }
        parts.append(current)
        return parts
    }

    private nonisolated static func unescapeVCardText(
        _ string: String,
        newlineReplacement: String
    ) -> String {
        var result = ""
        var index = string.startIndex
        while index < string.endIndex {
            let ch = string[index]
            if ch == "\\" {
                let next = string.index(after: index)
                if next < string.endIndex {
                    let escaped = string[next]
                    switch escaped {
                    case "\\", ";", ",", ":":
                        result.append(escaped)
                        index = string.index(after: next)
                        continue
                    case "n", "N":
                        result.append(contentsOf: newlineReplacement)
                        index = string.index(after: next)
                        continue
                    default:
                        break
                    }
                }
            }
            result.append(ch)
            index = string.index(after: index)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func unescapeVCardSingleLine(
        _ string: String,
        newlineReplacement: String = " "
    ) -> String {
        unescapeVCardText(string, newlineReplacement: newlineReplacement)
    }
}
