import Foundation

enum UnixTimestampUnit: String, CaseIterable, Identifiable, Codable, Sendable {
    case seconds = "Seconds (s)"
    case milliseconds = "Milliseconds (ms)"
    case microseconds = "Microseconds (µs)"
    case nanoseconds = "Nanoseconds (ns)"

    nonisolated var id: String { rawValue }
}

struct TimestampZoneOutput: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let abbreviation: String
    let offsetString: String
    let formattedISO8601: String
    let formattedReadable: String

    nonisolated init(
        id: String,
        label: String,
        abbreviation: String,
        offsetString: String,
        formattedISO8601: String,
        formattedReadable: String
    ) {
        self.id = id
        self.label = label
        self.abbreviation = abbreviation
        self.offsetString = offsetString
        self.formattedISO8601 = formattedISO8601
        self.formattedReadable = formattedReadable
    }
}

struct TimestampConversionResult: Equatable, Sendable {
    let date: Date
    let detectedUnit: UnixTimestampUnit?
    let unixSeconds: Int64
    let unixMilliseconds: Int64
    let unixMicroseconds: Int64
    let unixNanoseconds: Int64
    let iso8601UTC: String
    let iso8601Local: String
    let rfc2822UTC: String
    let relativeDescription: String
    let zones: [TimestampZoneOutput]

    nonisolated init(
        date: Date,
        detectedUnit: UnixTimestampUnit?,
        unixSeconds: Int64,
        unixMilliseconds: Int64,
        unixMicroseconds: Int64,
        unixNanoseconds: Int64,
        iso8601UTC: String,
        iso8601Local: String,
        rfc2822UTC: String,
        relativeDescription: String,
        zones: [TimestampZoneOutput]
    ) {
        self.date = date
        self.detectedUnit = detectedUnit
        self.unixSeconds = unixSeconds
        self.unixMilliseconds = unixMilliseconds
        self.unixMicroseconds = unixMicroseconds
        self.unixNanoseconds = unixNanoseconds
        self.iso8601UTC = iso8601UTC
        self.iso8601Local = iso8601Local
        self.rfc2822UTC = rfc2822UTC
        self.relativeDescription = relativeDescription
        self.zones = zones
    }
}

struct CronFieldSpec: Equatable, Sendable {
    let raw: String
    let values: [Int]

    nonisolated init(raw: String, values: [Int]) {
        self.raw = raw
        self.values = values
    }
}

struct ParsedCronExpression: Equatable, Sendable {
    let rawExpression: String
    let normalizedExpression: String
    let minute: CronFieldSpec
    let hour: CronFieldSpec
    let dayOfMonth: CronFieldSpec
    let month: CronFieldSpec
    let dayOfWeek: CronFieldSpec
    let isDayOfMonthRestricted: Bool
    let isDayOfWeekRestricted: Bool
    let humanDescription: String

    nonisolated init(
        rawExpression: String,
        normalizedExpression: String,
        minute: CronFieldSpec,
        hour: CronFieldSpec,
        dayOfMonth: CronFieldSpec,
        month: CronFieldSpec,
        dayOfWeek: CronFieldSpec,
        isDayOfMonthRestricted: Bool,
        isDayOfWeekRestricted: Bool,
        humanDescription: String
    ) {
        self.rawExpression = rawExpression
        self.normalizedExpression = normalizedExpression
        self.minute = minute
        self.hour = hour
        self.dayOfMonth = dayOfMonth
        self.month = month
        self.dayOfWeek = dayOfWeek
        self.isDayOfMonthRestricted = isDayOfMonthRestricted
        self.isDayOfWeekRestricted = isDayOfWeekRestricted
        self.humanDescription = humanDescription
    }
}

enum DevTimeCronError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case invalidTimestamp(String)
    case invalidTimeZone(String)
    case invalidCronExpression(String)
    case noMatchingRunDate

    nonisolated var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Input cannot be empty."
        case .invalidTimestamp(let input):
            return "Unable to parse timestamp: \(input)"
        case .invalidTimeZone(let identifier):
            return "Unknown time zone identifier: \(identifier)"
        case .invalidCronExpression(let reason):
            return "Invalid cron expression: \(reason)"
        case .noMatchingRunDate:
            return "No matching run date was found within the search window."
        }
    }
}

final class DevTimeCronService: Sendable {
    nonisolated static let shared = DevTimeCronService()

    nonisolated static let defaultTimeZoneIdentifiers: [String] = [
        "UTC",
        "Asia/Dhaka",
        "America/New_York",
        "America/Los_Angeles",
        "Europe/London",
        "Asia/Tokyo"
    ]

    nonisolated init() {}

    // MARK: - Timestamp Conversion

    nonisolated func detectUnixUnit(for numericText: String) -> UnixTimestampUnit {
        var trimmed = numericText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("+") || trimmed.hasPrefix("-") {
            trimmed.removeFirst()
        }
        let integerPart = trimmed.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let digitCount = integerPart.filter(\.isASCII).filter(\.isNumber).count

        switch digitCount {
        case ...11:
            return .seconds
        case 12...14:
            return .milliseconds
        case 15...17:
            return .microseconds
        default:
            return .nanoseconds
        }
    }

    nonisolated func convertTimestamp(
        _ input: String,
        unitOverride: UnixTimestampUnit? = nil,
        timeZoneIdentifiers: [String] = DevTimeCronService.defaultTimeZoneIdentifiers,
        referenceDate: Date = Date()
    ) throws -> TimestampConversionResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DevTimeCronError.emptyInput
        }

        for identifier in timeZoneIdentifiers {
            guard resolveTimeZone(identifier) != nil else {
                throw DevTimeCronError.invalidTimeZone(identifier)
            }
        }

        if trimmed.caseInsensitiveCompare("now") == .orderedSame {
            return convertDate(
                referenceDate,
                detectedUnit: nil,
                timeZoneIdentifiers: timeZoneIdentifiers,
                referenceDate: referenceDate
            )
        }

        if isNumericTimestamp(trimmed) {
            let unit = unitOverride ?? detectUnixUnit(for: trimmed)
            guard let rawNumber = Double(trimmed), rawNumber.isFinite else {
                throw DevTimeCronError.invalidTimestamp(trimmed)
            }

            let seconds: TimeInterval
            switch unit {
            case .seconds:
                seconds = rawNumber
            case .milliseconds:
                seconds = rawNumber / 1_000.0
            case .microseconds:
                seconds = rawNumber / 1_000_000.0
            case .nanoseconds:
                seconds = rawNumber / 1_000_000_000.0
            }

            guard seconds.isFinite else {
                throw DevTimeCronError.invalidTimestamp(trimmed)
            }

            return convertDate(
                Date(timeIntervalSince1970: seconds),
                detectedUnit: unit,
                timeZoneIdentifiers: timeZoneIdentifiers,
                referenceDate: referenceDate
            )
        }

        if let parsedDate = parseFormattedDate(trimmed) {
            return convertDate(
                parsedDate,
                detectedUnit: nil,
                timeZoneIdentifiers: timeZoneIdentifiers,
                referenceDate: referenceDate
            )
        }

        throw DevTimeCronError.invalidTimestamp(trimmed)
    }

    nonisolated func convertDate(
        _ date: Date,
        detectedUnit: UnixTimestampUnit? = nil,
        timeZoneIdentifiers: [String] = DevTimeCronService.defaultTimeZoneIdentifiers,
        referenceDate: Date = Date()
    ) -> TimestampConversionResult {
        let secondsInterval = date.timeIntervalSince1970
        let utcTimeZone = TimeZone(secondsFromGMT: 0) ?? .current

        let unixSeconds = safeInt64(secondsInterval.rounded(.towardZero))
        let unixMilliseconds = safeScaledInt64(seconds: secondsInterval, multiplier: 1_000.0)
        let unixMicroseconds = safeScaledInt64(seconds: secondsInterval, multiplier: 1_000_000.0)
        let unixNanoseconds = safeScaledInt64(seconds: secondsInterval, multiplier: 1_000_000_000.0)

        let iso8601UTC = formatISO8601(date, in: utcTimeZone)
        let iso8601Local = formatISO8601(date, in: TimeZone.current)
        let rfc2822UTC = formatRFC2822UTC(date)
        let relativeDescription = formatRelativeDescription(from: referenceDate, to: date)

        let zones: [TimestampZoneOutput] = timeZoneIdentifiers.compactMap { identifier in
            guard let tz = resolveTimeZone(identifier) else {
                return nil
            }
            let offsetString = formatUTCOffset(seconds: tz.secondsFromGMT(for: date))
            let abbreviation = tz.abbreviation(for: date) ?? offsetString
            return TimestampZoneOutput(
                id: identifier,
                label: zoneLabel(for: identifier),
                abbreviation: abbreviation,
                offsetString: offsetString,
                formattedISO8601: formatISO8601(date, in: tz),
                formattedReadable: formatReadable(date, in: tz)
            )
        }

        return TimestampConversionResult(
            date: date,
            detectedUnit: detectedUnit,
            unixSeconds: unixSeconds,
            unixMilliseconds: unixMilliseconds,
            unixMicroseconds: unixMicroseconds,
            unixNanoseconds: unixNanoseconds,
            iso8601UTC: iso8601UTC,
            iso8601Local: iso8601Local,
            rfc2822UTC: rfc2822UTC,
            relativeDescription: relativeDescription,
            zones: zones
        )
    }

    // MARK: - 5-Field Cron Parsing & Scheduling

    nonisolated func parseCron(_ expression: String) throws -> ParsedCronExpression {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DevTimeCronError.invalidCronExpression("Cron expression cannot be empty.")
        }

        let expanded: String
        if trimmed.hasPrefix("@") {
            switch trimmed.lowercased() {
            case "@yearly", "@annually":
                expanded = "0 0 1 1 *"
            case "@monthly":
                expanded = "0 0 1 * *"
            case "@weekly":
                expanded = "0 0 * * 0"
            case "@daily", "@midnight":
                expanded = "0 0 * * *"
            case "@hourly":
                expanded = "0 * * * *"
            default:
                throw DevTimeCronError.invalidCronExpression("Unsupported cron macro '\(trimmed)'.")
            }
        } else {
            expanded = trimmed
        }

        let fields = expanded.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 5 else {
            throw DevTimeCronError.invalidCronExpression(
                "Expected 5 fields (minute hour day-of-month month day-of-week), found \(fields.count)."
            )
        }

        let minuteValues = try parseCronField(
            fields[0],
            fieldName: "minute",
            domain: 0...59,
            aliases: [:],
            allowSevenAsSunday: false
        )
        let hourValues = try parseCronField(
            fields[1],
            fieldName: "hour",
            domain: 0...23,
            aliases: [:],
            allowSevenAsSunday: false
        )
        let domValues = try parseCronField(
            fields[2],
            fieldName: "day-of-month",
            domain: 1...31,
            aliases: [:],
            allowSevenAsSunday: false
        )
        let monthValues = try parseCronField(
            fields[3],
            fieldName: "month",
            domain: 1...12,
            aliases: Self.monthAliases,
            allowSevenAsSunday: false
        )
        let dowValues = try parseCronField(
            fields[4],
            fieldName: "day-of-week",
            domain: 0...6,
            aliases: Self.weekdayAliases,
            allowSevenAsSunday: true
        )

        let minuteSpec = CronFieldSpec(raw: fields[0], values: minuteValues)
        let hourSpec = CronFieldSpec(raw: fields[1], values: hourValues)
        let domSpec = CronFieldSpec(raw: fields[2], values: domValues)
        let monthSpec = CronFieldSpec(raw: fields[3], values: monthValues)
        let dowSpec = CronFieldSpec(raw: fields[4], values: dowValues)

        let isDayOfMonthRestricted = !(fields[2] == "*" || fields[2] == "*/1")
        let isDayOfWeekRestricted = !(fields[4] == "*" || fields[4] == "*/1")

        let description = buildHumanDescription(
            minute: minuteSpec,
            hour: hourSpec,
            dayOfMonth: domSpec,
            month: monthSpec,
            dayOfWeek: dowSpec,
            isDayOfMonthRestricted: isDayOfMonthRestricted,
            isDayOfWeekRestricted: isDayOfWeekRestricted
        )

        return ParsedCronExpression(
            rawExpression: expression,
            normalizedExpression: fields.joined(separator: " "),
            minute: minuteSpec,
            hour: hourSpec,
            dayOfMonth: domSpec,
            month: monthSpec,
            dayOfWeek: dowSpec,
            isDayOfMonthRestricted: isDayOfMonthRestricted,
            isDayOfWeekRestricted: isDayOfWeekRestricted,
            humanDescription: description
        )
    }

    nonisolated func nextRuns(
        for expression: String,
        count: Int = 10,
        after startDate: Date = Date(),
        timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!
    ) throws -> [Date] {
        let parsed = try parseCron(expression)

        guard count > 0 else {
            return []
        }

        let targetCount = min(count, 100)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        // Start strictly after startDate, rounded up to the next whole minute (0 seconds)
        let nextWholeMinuteSeconds = (floor(startDate.timeIntervalSince1970 / 60.0) + 1.0) * 60.0
        var candidate = Date(timeIntervalSince1970: nextWholeMinuteSeconds)

        var anchor = startDate
        guard var searchLimit = calendar.date(byAdding: .year, value: 8, to: anchor) else {
            throw DevTimeCronError.noMatchingRunDate
        }

        let minuteSet = Set(parsed.minute.values)
        let hourSet = Set(parsed.hour.values)
        let domSet = Set(parsed.dayOfMonth.values)
        let monthSet = Set(parsed.month.values)
        let dowSet = Set(parsed.dayOfWeek.values)

        var results: [Date] = []
        results.reserveCapacity(targetCount)

        var iterations = 0
        let maxIterations = 50_000

        while results.count < targetCount {
            iterations += 1
            if iterations > maxIterations || candidate > searchLimit {
                throw DevTimeCronError.noMatchingRunDate
            }

            let comps = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .weekday],
                from: candidate
            )
            guard
                let year = comps.year,
                let month = comps.month,
                let day = comps.day,
                let hour = comps.hour,
                let minute = comps.minute,
                let weekday = comps.weekday
            else {
                throw DevTimeCronError.noMatchingRunDate
            }

            // 1. Month jump
            if !monthSet.contains(month) {
                let targetYear: Int
                let targetMonth: Int
                if let nextMonth = parsed.month.values.first(where: { $0 > month }) {
                    targetYear = year
                    targetMonth = nextMonth
                } else {
                    targetYear = year + 1
                    targetMonth = parsed.month.values[0]
                }

                guard let jumped = makeMonthStart(year: targetYear, month: targetMonth, calendar: calendar),
                      jumped > candidate else {
                    throw DevTimeCronError.noMatchingRunDate
                }
                candidate = jumped
                continue
            }

            // 2. Day jump (Vixie cron semantics: OR if both DOM & DOW restricted, else AND)
            let cronWeekday = weekday - 1 // Calendar Sunday=1 -> Cron Sunday=0
            let dayMatches: Bool
            if parsed.isDayOfMonthRestricted && parsed.isDayOfWeekRestricted {
                dayMatches = domSet.contains(day) || dowSet.contains(cronWeekday)
            } else {
                dayMatches = domSet.contains(day) && dowSet.contains(cronWeekday)
            }

            if !dayMatches {
                candidate = try advanceToNextDayStart(from: candidate, calendar: calendar)
                continue
            }

            // 3. Hour jump
            if !hourSet.contains(hour) {
                if let nextHour = parsed.hour.values.first(where: { $0 > hour }) {
                    let targetMinute = parsed.minute.values[0]
                    var targetComps = DateComponents()
                    targetComps.year = year
                    targetComps.month = month
                    targetComps.day = day
                    targetComps.hour = nextHour
                    targetComps.minute = targetMinute
                    targetComps.second = 0

                    if let jumped = calendar.date(from: targetComps), jumped > candidate {
                        candidate = jumped
                    } else {
                        // Monotonic fallback across DST fall-back ambiguity
                        let minutesToNextHour = 60 - minute
                        candidate = candidate.addingTimeInterval(Double(minutesToNextHour * 60))
                    }
                } else {
                    candidate = try advanceToNextDayStart(from: candidate, calendar: calendar)
                }
                continue
            }

            // 4. Minute jump
            if !minuteSet.contains(minute) {
                if let nextMinute = parsed.minute.values.first(where: { $0 > minute }) {
                    candidate = candidate.addingTimeInterval(Double((nextMinute - minute) * 60))
                } else {
                    candidate = candidate.addingTimeInterval(Double((60 - minute) * 60))
                }
                continue
            }

            // Match found
            results.append(candidate)
            if results.count == targetCount {
                break
            }

            anchor = candidate
            guard let nextLimit = calendar.date(byAdding: .year, value: 8, to: anchor) else {
                throw DevTimeCronError.noMatchingRunDate
            }
            searchLimit = nextLimit
            candidate = candidate.addingTimeInterval(60.0)
        }

        return results
    }

    nonisolated func describeCron(_ expression: String) throws -> String {
        try parseCron(expression).humanDescription
    }

    // MARK: - Private Timestamp Helpers

    private nonisolated func isNumericTimestamp(_ text: String) -> Bool {
        var index = text.startIndex
        if index < text.endIndex, text[index] == "+" || text[index] == "-" {
            index = text.index(after: index)
        }

        var hasDigits = false
        var hasDecimalPoint = false

        while index < text.endIndex {
            let ch = text[index]
            if ch.isASCII && ch.isNumber {
                hasDigits = true
            } else if ch == "." && !hasDecimalPoint {
                hasDecimalPoint = true
            } else {
                return false
            }
            index = text.index(after: index)
        }

        return hasDigits
    }

    private nonisolated func parseFormattedDate(_ text: String) -> Date? {
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFractional.date(from: text) {
            return date
        }

        let isoStandard = ISO8601DateFormatter()
        isoStandard.formatOptions = [.withInternetDateTime]
        if let date = isoStandard.date(from: text) {
            return date
        }

        let posixLocale = Locale(identifier: "en_US_POSIX")
        let gregorianCalendar = Calendar(identifier: .gregorian)
        let utcTimeZone = TimeZone(secondsFromGMT: 0) ?? .current

        let formats: [String] = [
            // ISO-8601 variants with space separator and timezone
            "yyyy-MM-dd HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd HH:mm:ssXXXXX",
            "yyyy-MM-dd HH:mm:ss.SSSZZZZZ",
            "yyyy-MM-dd HH:mm:ssZZZZZ",
            // RFC-2822 formats
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, d MMM yyyy HH:mm:ss zzz",
            "dd MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm:ss Z",
            // Common UTC date/time formats
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss.SSS",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd"
        ]

        let formatter = DateFormatter()
        formatter.locale = posixLocale
        formatter.calendar = gregorianCalendar
        formatter.timeZone = utcTimeZone
        formatter.isLenient = false

        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                return date
            }
        }

        return nil
    }

    private nonisolated func resolveTimeZone(_ identifier: String) -> TimeZone? {
        if identifier == "UTC" {
            return TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)
        }
        return TimeZone(identifier: identifier)
    }

    private nonisolated func zoneLabel(for identifier: String) -> String {
        if identifier == "UTC" || identifier == "GMT" {
            return identifier
        }
        let lastComponent = identifier.split(separator: "/").last.map(String.init) ?? identifier
        return lastComponent.replacingOccurrences(of: "_", with: " ")
    }

    private nonisolated func formatUTCOffset(seconds: Int) -> String {
        let sign = seconds >= 0 ? "+" : "-"
        let absSeconds = abs(seconds)
        let hours = absSeconds / 3_600
        let minutes = (absSeconds % 3_600) / 60
        return String(format: "UTC%@%02d:%02d", sign, hours, minutes)
    }

    private nonisolated func formatISO8601(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private nonisolated func formatRFC2822UTC(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss +0000"
        return formatter.string(from: date)
    }

    private nonisolated func formatReadable(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private nonisolated func formatRelativeDescription(from referenceDate: Date, to targetDate: Date) -> String {
        let delta = targetDate.timeIntervalSince(referenceDate)
        let absDelta = abs(delta)

        if absDelta < 1.0 {
            return "just now"
        }

        let totalSeconds = safeInt64(absDelta.rounded())
        let days = totalSeconds / 86_400
        let hours = (totalSeconds % 86_400) / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60

        let span: String
        if days > 0 {
            span = hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        } else if hours > 0 {
            span = minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        } else if minutes > 0 {
            span = seconds > 0 ? "\(minutes)m \(seconds)s" : "\(minutes)m"
        } else {
            span = "\(seconds)s"
        }

        return delta > 0 ? "in \(span)" : "\(span) ago"
    }

    private nonisolated func safeInt64(_ value: Double) -> Int64 {
        guard value.isFinite else {
            return value.sign == .minus ? Int64.min : Int64.max
        }
        let maxSafe = Double(Int64.max).nextDown
        let minSafe = Double(Int64.min)
        if value >= maxSafe {
            return Int64.max
        }
        if value <= minSafe {
            return Int64.min
        }
        return Int64(value)
    }

    private nonisolated func safeScaledInt64(seconds: TimeInterval, multiplier: Double) -> Int64 {
        guard seconds.isFinite else {
            return seconds.sign == .minus ? Int64.min : Int64.max
        }
        return safeInt64((seconds * multiplier).rounded())
    }

    // MARK: - Private Cron Parsing Helpers

    private nonisolated static let monthAliases: [String: Int] = [
        "JAN": 1, "FEB": 2, "MAR": 3, "APR": 4,
        "MAY": 5, "JUN": 6, "JUL": 7, "AUG": 8,
        "SEP": 9, "OCT": 10, "NOV": 11, "DEC": 12
    ]

    private nonisolated static let weekdayAliases: [String: Int] = [
        "SUN": 0, "MON": 1, "TUE": 2, "WED": 3,
        "THU": 4, "FRI": 5, "SAT": 6
    ]

    private nonisolated static let monthNames: [Int: String] = [
        1: "January", 2: "February", 3: "March", 4: "April",
        5: "May", 6: "June", 7: "July", 8: "August",
        9: "September", 10: "October", 11: "November", 12: "December"
    ]

    private nonisolated static let weekdayNames: [Int: String] = [
        0: "Sunday", 1: "Monday", 2: "Tuesday", 3: "Wednesday",
        4: "Thursday", 5: "Friday", 6: "Saturday"
    ]

    private nonisolated func parseCronField(
        _ raw: String,
        fieldName: String,
        domain: ClosedRange<Int>,
        aliases: [String: Int],
        allowSevenAsSunday: Bool
    ) throws -> [Int] {
        let segments = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard !segments.isEmpty else {
            throw DevTimeCronError.invalidCronExpression("Empty \(fieldName) field.")
        }

        var resultSet: Set<Int> = []
        let upperInputBound = allowSevenAsSunday ? 7 : domain.upperBound

        for segmentSubstring in segments {
            let segment = String(segmentSubstring)
            guard !segment.isEmpty else {
                throw DevTimeCronError.invalidCronExpression(
                    "Empty list item in \(fieldName) field '\(raw)'."
                )
            }

            let slashParts = segment.split(separator: "/", omittingEmptySubsequences: false)
            guard slashParts.count <= 2 else {
                throw DevTimeCronError.invalidCronExpression(
                    "Invalid step syntax '\(segment)' in \(fieldName) field."
                )
            }

            let base = String(slashParts[0])
            let hasStep = slashParts.count == 2
            let step: Int

            if hasStep {
                let stepToken = String(slashParts[1])
                guard !stepToken.isEmpty,
                      stepToken.allSatisfy({ $0.isASCII && $0.isNumber }),
                      let parsedStep = Int(stepToken),
                      parsedStep > 0 else {
                    throw DevTimeCronError.invalidCronExpression(
                        "Invalid step value '\(stepToken)' in \(fieldName) field."
                    )
                }
                step = parsedStep
            } else {
                step = 1
            }

            if base == "*" {
                for value in stride(from: domain.lowerBound, through: domain.upperBound, by: step) {
                    resultSet.insert(value)
                }
            } else if base.contains("-") {
                let rangeParts = base.split(separator: "-", omittingEmptySubsequences: false)
                guard rangeParts.count == 2 else {
                    throw DevTimeCronError.invalidCronExpression(
                        "Invalid range '\(base)' in \(fieldName) field."
                    )
                }

                let startValue = try parseCronToken(
                    String(rangeParts[0]),
                    fieldName: fieldName,
                    allowedRange: domain.lowerBound...upperInputBound,
                    aliases: aliases
                )
                let endValue = try parseCronToken(
                    String(rangeParts[1]),
                    fieldName: fieldName,
                    allowedRange: domain.lowerBound...upperInputBound,
                    aliases: aliases
                )

                guard startValue <= endValue else {
                    throw DevTimeCronError.invalidCronExpression(
                        "Reversed range '\(base)' in \(fieldName) field."
                    )
                }

                for value in stride(from: startValue, through: endValue, by: step) {
                    let normalized = (allowSevenAsSunday && value == 7) ? 0 : value
                    resultSet.insert(normalized)
                }
            } else {
                let rawValue = try parseCronToken(
                    base,
                    fieldName: fieldName,
                    allowedRange: domain.lowerBound...upperInputBound,
                    aliases: aliases
                )
                let normalized = (allowSevenAsSunday && rawValue == 7) ? 0 : rawValue

                if hasStep {
                    for value in stride(from: normalized, through: domain.upperBound, by: step) {
                        resultSet.insert(value)
                    }
                } else {
                    resultSet.insert(normalized)
                }
            }
        }

        let sorted = resultSet.sorted()
        guard !sorted.isEmpty else {
            throw DevTimeCronError.invalidCronExpression("No valid values in \(fieldName) field.")
        }
        return sorted
    }

    private nonisolated func parseCronToken(
        _ token: String,
        fieldName: String,
        allowedRange: ClosedRange<Int>,
        aliases: [String: Int]
    ) throws -> Int {
        guard !token.isEmpty else {
            throw DevTimeCronError.invalidCronExpression("Missing value in \(fieldName) field.")
        }

        let upper = token.uppercased()
        if let mapped = aliases[upper] {
            return mapped
        }

        guard token.allSatisfy({ $0.isASCII && $0.isNumber }), let numeric = Int(token) else {
            throw DevTimeCronError.invalidCronExpression(
                "Unrecognized token '\(token)' in \(fieldName) field."
            )
        }

        guard allowedRange.contains(numeric) else {
            throw DevTimeCronError.invalidCronExpression(
                "Value \(numeric) out of range \(allowedRange.lowerBound)...\(allowedRange.upperBound) in \(fieldName) field."
            )
        }

        return numeric
    }

    // MARK: - Private Cron Scheduling Helpers

    private nonisolated func makeMonthStart(year: Int, month: Int, calendar: Calendar) -> Date? {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        return calendar.date(from: comps)
    }

    private nonisolated func advanceToNextDayStart(from date: Date, calendar: Calendar) throws -> Date {
        let currentDayStart = calendar.startOfDay(for: date)
        guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: currentDayStart),
              nextDayStart > date else {
            throw DevTimeCronError.noMatchingRunDate
        }
        return nextDayStart
    }

    // MARK: - Private Cron Description Helpers

    private nonisolated func buildHumanDescription(
        minute: CronFieldSpec,
        hour: CronFieldSpec,
        dayOfMonth: CronFieldSpec,
        month: CronFieldSpec,
        dayOfWeek: CronFieldSpec,
        isDayOfMonthRestricted: Bool,
        isDayOfWeekRestricted: Bool
    ) -> String {
        let allMinutes = minute.values.count == 60
        let allHours = hour.values.count == 24
        let allMonths = month.values.count == 12
        let minuteStep = extractWildcardStep(from: minute.raw)
        let hourStep = extractWildcardStep(from: hour.raw)

        // Common clean fast paths
        if !isDayOfMonthRestricted && !isDayOfWeekRestricted && allMonths {
            if allMinutes && allHours {
                return "Every minute"
            }
            if let step = minuteStep, step > 1, allHours {
                return "Every \(step) minutes"
            }
            if minute.values.count == 1 && allHours {
                let m = minute.values[0]
                return m == 0 ? "Every hour" : "Every hour at minute \(m)"
            }
            if minute.values.count == 1 && hour.values.count == 1 {
                return "Every day at \(formatClockTime(hour: hour.values[0], minute: minute.values[0]))"
            }
        }

        // Single fixed time of day with date/weekday filters
        if minute.values.count == 1 && hour.values.count == 1 {
            let clockTime = formatClockTime(hour: hour.values[0], minute: minute.values[0])

            if isDayOfMonthRestricted && !isDayOfWeekRestricted {
                let dayPhrase = formatIntegerList(dayOfMonth.values)
                if allMonths {
                    return "On day \(dayPhrase) of every month at \(clockTime)"
                } else {
                    let monthPhrase = formatNamedList(month.values, lookup: Self.monthNames)
                    return "On day \(dayPhrase) of \(monthPhrase) at \(clockTime)"
                }
            }

            if !isDayOfMonthRestricted && isDayOfWeekRestricted {
                let weekdayPhrase = formatWeekdayList(dayOfWeek.values)
                if allMonths {
                    return "At \(clockTime), \(weekdayPhrase)"
                } else {
                    let monthPhrase = formatNamedList(month.values, lookup: Self.monthNames)
                    return "At \(clockTime), \(weekdayPhrase), in \(monthPhrase)"
                }
            }

            if isDayOfMonthRestricted && isDayOfWeekRestricted {
                let dayPhrase = formatIntegerList(dayOfMonth.values)
                let weekdayPhrase = formatWeekdayList(dayOfWeek.values)
                if allMonths {
                    return "At \(clockTime), on day \(dayPhrase) of the month or \(weekdayPhrase)"
                } else {
                    let monthPhrase = formatNamedList(month.values, lookup: Self.monthNames)
                    return "At \(clockTime), on day \(dayPhrase) or \(weekdayPhrase), in \(monthPhrase)"
                }
            }

            if !allMonths {
                let monthPhrase = formatNamedList(month.values, lookup: Self.monthNames)
                return "Every day at \(clockTime) in \(monthPhrase)"
            }
        }

        // General multi-clause builder
        var clauses: [String] = []

        if allMinutes {
            clauses.append("Every minute")
        } else if let step = minuteStep, step > 1 {
            clauses.append("Every \(step) minutes")
        } else if minute.values.count == 1 {
            clauses.append("At minute \(minute.values[0])")
        } else {
            clauses.append("At minutes \(formatIntegerList(minute.values))")
        }

        if !allHours {
            if let step = hourStep, step > 1 {
                clauses.append("every \(step) hours")
            } else if hour.values.count == 1 {
                clauses.append("past hour \(hour.values[0])")
            } else if isContiguous(hour.values), let first = hour.values.first, let last = hour.values.last {
                clauses.append("from \(formatClockTime(hour: first, minute: 0)) through \(formatClockTime(hour: last, minute: 59))")
            } else {
                clauses.append("past hours \(formatIntegerList(hour.values))")
            }
        }

        if isDayOfMonthRestricted && isDayOfWeekRestricted {
            let dayPhrase = formatIntegerList(dayOfMonth.values)
            let weekdayPhrase = formatWeekdayList(dayOfWeek.values)
            clauses.append("on day \(dayPhrase) of the month or \(weekdayPhrase)")
        } else if isDayOfMonthRestricted {
            clauses.append("on day \(formatIntegerList(dayOfMonth.values)) of the month")
        } else if isDayOfWeekRestricted {
            clauses.append("on \(formatWeekdayList(dayOfWeek.values))")
        }

        if !allMonths {
            clauses.append("in \(formatNamedList(month.values, lookup: Self.monthNames))")
        }

        return clauses.joined(separator: ", ")
    }

    private nonisolated func extractWildcardStep(from raw: String) -> Int? {
        guard raw.hasPrefix("*/") else {
            return nil
        }
        return Int(raw.dropFirst(2))
    }

    private nonisolated func formatClockTime(hour: Int, minute: Int) -> String {
        String(format: "%02d:%02d", hour, minute)
    }

    private nonisolated func isContiguous(_ values: [Int]) -> Bool {
        guard values.count >= 2 else {
            return false
        }
        for idx in 1..<values.count where values[idx] != values[idx - 1] + 1 {
            return false
        }
        return true
    }

    private nonisolated func formatIntegerList(_ values: [Int]) -> String {
        if values.count == 1 {
            return "\(values[0])"
        }
        if values.count == 2 {
            return "\(values[0]) and \(values[1])"
        }
        if isContiguous(values), let first = values.first, let last = values.last {
            return "\(first) through \(last)"
        }
        let head = values.dropLast().map(String.init).joined(separator: ", ")
        return "\(head), and \(values[values.count - 1])"
    }

    private nonisolated func formatWeekdayList(_ values: [Int]) -> String {
        if values.count >= 3 && isContiguous(values),
           let first = values.first,
           let last = values.last,
           let firstName = Self.weekdayNames[first],
           let lastName = Self.weekdayNames[last] {
            return "\(firstName) through \(lastName)"
        }
        return formatNamedList(values, lookup: Self.weekdayNames)
    }

    private nonisolated func formatNamedList(_ values: [Int], lookup: [Int: String]) -> String {
        let names = values.compactMap { lookup[$0] }
        if names.count <= 1 {
            return names.first ?? ""
        }
        if names.count == 2 {
            return "\(names[0]) and \(names[1])"
        }
        if values.count >= 3 && isContiguous(values),
           let first = names.first,
           let last = names.last {
            return "\(first) through \(last)"
        }
        let head = names.dropLast().joined(separator: ", ")
        return "\(head), and \(names[names.count - 1])"
    }
}
