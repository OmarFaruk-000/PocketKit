import Foundation
import Testing
@testable import PocketKitCore

// MARK: - 1. DevRegexService Tests (17 tests)

@Suite("DevRegexService")
struct DevRegexServiceTests {
    private let service = DevRegexService()

    @Test("RegexFlags maps empty, individual, and combined flags to flagString and nsOptions")
    func regexFlagsMapping() {
        let empty = RegexFlags()
        #expect(empty.flagString == "")
        #expect(empty.nsOptions == [])

        let all = RegexFlags(
            caseInsensitive: true,
            multiline: true,
            dotMatchesNewlines: true,
            allowCommentsAndWhitespace: true
        )
        #expect(all.flagString == "imsx")
        let expectedAllOptions: NSRegularExpression.Options = [
            .caseInsensitive,
            .anchorsMatchLines,
            .dotMatchesLineSeparators,
            .allowCommentsAndWhitespace
        ]
        #expect(all.nsOptions == expectedAllOptions)

        let partial = RegexFlags(caseInsensitive: true, dotMatchesNewlines: true)
        #expect(partial.flagString == "is")
        let expectedPartialOptions: NSRegularExpression.Options = [
            .caseInsensitive,
            .dotMatchesLineSeparators
        ]
        #expect(partial.nsOptions == expectedPartialOptions)
    }

    @Test("validatePattern handles valid, empty, and malformed patterns")
    func validatePatternCases() {
        let validResult = service.validatePattern(#"\d{4}-\d{2}-\d{2}"#)
        switch validResult {
        case .success:
            break
        case .failure(let error):
            Issue.record("Expected valid pattern to succeed, got \(error)")
        }

        let emptyResult = service.validatePattern("")
        switch emptyResult {
        case .failure(.emptyPattern):
            break
        default:
            Issue.record("Expected .emptyPattern failure for empty pattern")
        }

        let invalidResult = service.validatePattern("(abc")
        switch invalidResult {
        case .failure(.invalidPattern(let reason)):
            #expect(!reason.isEmpty)
        default:
            Issue.record("Expected .invalidPattern failure for unclosed group")
        }
    }

    @Test("extractNamedGroupOrder maps 1-based indices across mixed unnamed and named groups")
    func extractNamedGroupOrderMixed() {
        let pattern = #"(\w+)-(?<year>\d{4})-(?<month>\d{2})"#
        let actual = service.extractNamedGroupOrder(from: pattern)
        let expected: [Int: String] = [2: "year", 3: "month"]
        #expect(actual == expected)
    }

    @Test("extractNamedGroupOrder ignores non-capturing, lookarounds, escapes, char classes, literal spans, and comments")
    func extractNamedGroupOrderIgnoresNonCapturingConstructs() {
        let pattern = #"(?:skip)(?=ahead)(?!neg)(?<=back)(?<!nback)\([(]\Q(\E(?#comment)(?<first>\d+)(?<second>[a-z]+)"#
        let actual = service.extractNamedGroupOrder(from: pattern)
        let expected: [Int: String] = [1: "first", 2: "second"]
        #expect(actual == expected)
    }

    @Test("evaluate reports exact UTF-16 ranges and 1-based line/column across emoji and Bengali lines")
    func evaluateMultiLineUnicodeLocations() throws {
        let text = "😀 alpha\nবাংলা beta\ngamma"
        let result = try service.evaluate(pattern: "[a-z]+", in: text)

        #expect(result.matchCount == 3)
        #expect(result.matches.count == 3)
        #expect(result.isTruncated == false)
        #expect(result.replacedText == nil)
        #expect(result.elapsedMilliseconds >= 0.0)

        let first = result.matches[0]
        #expect(first.matchIndex == 0)
        #expect(first.fullMatch == "alpha")
        #expect(first.utf16Location == 3)
        #expect(first.utf16Length == 5)
        #expect(first.nsRange == NSRange(location: 3, length: 5))
        #expect(first.line == 1)
        #expect(first.column == 4)

        let second = result.matches[1]
        #expect(second.matchIndex == 1)
        #expect(second.fullMatch == "beta")
        #expect(second.utf16Location == 15)
        #expect(second.utf16Length == 4)
        #expect(second.nsRange == NSRange(location: 15, length: 4))
        #expect(second.line == 2)
        #expect(second.column == 7)

        let third = result.matches[2]
        #expect(third.matchIndex == 2)
        #expect(third.fullMatch == "gamma")
        #expect(third.utf16Location == 20)
        #expect(third.utf16Length == 5)
        #expect(third.nsRange == NSRange(location: 20, length: 5))
        #expect(third.line == 3)
        #expect(third.column == 1)
    }

    @Test("evaluate tracks line numbers accurately with CRLF and standalone CR line endings")
    func evaluateCRLFAndCRLineTracking() throws {
        let text = "one\r\ntwo\rthree"
        let result = try service.evaluate(pattern: "[a-z]+", in: text)

        #expect(result.matchCount == 3)
        #expect(result.matches[0].line == 1)
        #expect(result.matches[0].column == 1)
        #expect(result.matches[1].line == 2)
        #expect(result.matches[1].column == 1)
        #expect(result.matches[2].line == 3)
        #expect(result.matches[2].column == 1)
    }

    @Test("evaluate extracts participating numbered and named capture groups")
    func evaluateParticipatingCaptureGroups() throws {
        let pattern = #"(\w+)-(?<year>\d{4})-(?<month>\d{2})"#
        let result = try service.evaluate(pattern: pattern, in: "rel-2026-12")

        #expect(result.matchCount == 1)
        let groups = result.matches[0].groups
        #expect(groups.count == 3)

        #expect(groups[0].index == 1)
        #expect(groups[0].name == nil)
        #expect(groups[0].text == "rel")
        #expect(groups[0].nsRange == NSRange(location: 0, length: 3))

        #expect(groups[1].index == 2)
        #expect(groups[1].name == "year")
        #expect(groups[1].text == "2026")
        #expect(groups[1].nsRange == NSRange(location: 4, length: 4))

        #expect(groups[2].index == 3)
        #expect(groups[2].name == "month")
        #expect(groups[2].text == "12")
        #expect(groups[2].nsRange == NSRange(location: 9, length: 2))
    }

    @Test("evaluate marks optional non-participating capture groups with nil text and nil nsRange")
    func evaluateOptionalNonParticipatingGroup() throws {
        let pattern = #"v(?<major>\d+)(?:-(?<tag>[a-z]+))?"#
        let result = try service.evaluate(pattern: pattern, in: "v2")

        #expect(result.matchCount == 1)
        let groups = result.matches[0].groups
        #expect(groups.count == 2)

        #expect(groups[0].index == 1)
        #expect(groups[0].name == "major")
        #expect(groups[0].text == "2")
        #expect(groups[0].nsRange == NSRange(location: 1, length: 1))

        #expect(groups[1].index == 2)
        #expect(groups[1].name == "tag")
        #expect(groups[1].text == nil)
        #expect(groups[1].utf16Location == nil)
        #expect(groups[1].utf16Length == nil)
        #expect(groups[1].nsRange == nil)
    }

    @Test("evaluate respects caseInsensitive flag")
    func evaluateCaseInsensitiveFlag() throws {
        let text = "PocketKit pocketkit POCKETKIT"
        let sensitive = try service.evaluate(pattern: "pocketkit", in: text, flags: RegexFlags())
        #expect(sensitive.matchCount == 1)

        let insensitive = try service.evaluate(
            pattern: "pocketkit",
            in: text,
            flags: RegexFlags(caseInsensitive: true)
        )
        #expect(insensitive.matchCount == 3)
    }

    @Test("evaluate respects multiline flag for ^ and $ anchors")
    func evaluateMultilineFlag() throws {
        let text = "first\nsecond\nthird"
        let singleLine = try service.evaluate(pattern: #"^[a-z]+$"#, in: text, flags: RegexFlags())
        #expect(singleLine.matchCount == 0)

        let multiLine = try service.evaluate(
            pattern: #"^[a-z]+$"#,
            in: text,
            flags: RegexFlags(multiline: true)
        )
        #expect(multiLine.matchCount == 3)
        let matchedWords = multiLine.matches.map(\.fullMatch)
        #expect(matchedWords == ["first", "second", "third"])
    }

    @Test("evaluate respects dotMatchesNewlines flag")
    func evaluateDotMatchesNewlinesFlag() throws {
        let text = "start\nmiddle\nend"
        let withoutDotAll = try service.evaluate(pattern: "start.*end", in: text, flags: RegexFlags())
        #expect(withoutDotAll.matchCount == 0)

        let withDotAll = try service.evaluate(
            pattern: "start.*end",
            in: text,
            flags: RegexFlags(dotMatchesNewlines: true)
        )
        #expect(withDotAll.matchCount == 1)
        #expect(withDotAll.matches[0].fullMatch == text)
    }

    @Test("evaluate respects allowCommentsAndWhitespace flag")
    func evaluateAllowCommentsAndWhitespaceFlag() throws {
        let verbosePattern = """
        (?<prefix> [a-z]+ ) # alphabetic prefix
        -
        (?<num> \\d+ )      # numeric suffix
        """

        let withoutX = try service.evaluate(pattern: verbosePattern, in: "item-42", flags: RegexFlags())
        #expect(withoutX.matchCount == 0)

        let withX = try service.evaluate(
            pattern: verbosePattern,
            in: "item-42",
            flags: RegexFlags(allowCommentsAndWhitespace: true)
        )
        #expect(withX.matchCount == 1)
        #expect(withX.matches[0].fullMatch == "item-42")
        #expect(withX.matches[0].groups[0].name == "prefix")
        #expect(withX.matches[0].groups[0].text == "item")
        #expect(withX.matches[0].groups[1].name == "num")
        #expect(withX.matches[0].groups[1].text == "42")
    }

    @Test("evaluate applies replacementTemplate with $0, $1, and $2")
    func evaluateReplacementTemplate() throws {
        let result = try service.evaluate(
            pattern: #"(\w+)=(\d+)"#,
            in: "a=10, b=20",
            replacementTemplate: "$2:$1 [$0]"
        )

        #expect(result.matchCount == 2)
        #expect(result.replacedText == "10:a [a=10], 20:b [b=20]")
    }

    @Test("evaluate enforces maxMatches truncation guard")
    func evaluateMaxMatchesTruncation() throws {
        let text = "1 2 3 4 5 6 7"

        let truncated = try service.evaluate(pattern: #"\d+"#, in: text, maxMatches: 3)
        #expect(truncated.matchCount == 3)
        #expect(truncated.matches.count == 3)
        #expect(truncated.isTruncated == true)
        let truncatedValues = truncated.matches.map(\.fullMatch)
        #expect(truncatedValues == ["1", "2", "3"])

        let complete = try service.evaluate(pattern: #"\d+"#, in: text, maxMatches: 10)
        #expect(complete.matchCount == 7)
        #expect(complete.isTruncated == false)
    }

    @Test("evaluate throws DevRegexError on empty or invalid patterns")
    func evaluateThrowsErrors() {
        #expect(throws: DevRegexError.emptyPattern) {
            _ = try service.evaluate(pattern: "", in: "abc")
        }

        do {
            _ = try service.evaluate(pattern: "[unclosed", in: "abc")
            Issue.record("Expected DevRegexError.invalidPattern")
        } catch DevRegexError.invalidPattern(let reason) {
            #expect(!reason.isEmpty)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("evaluateAsync produces identical results to synchronous evaluate")
    func evaluateAsyncMatchesSync() async throws {
        let pattern = #"(?<key>[a-z]+):(?<val>\d+)"#
        let text = "cpu:80 mem:64 disk:42"
        let flags = RegexFlags(caseInsensitive: true)

        let syncResult = try service.evaluate(
            pattern: pattern,
            in: text,
            flags: flags,
            replacementTemplate: "$1=$2%",
            maxMatches: 10
        )
        let asyncResult = try await service.evaluateAsync(
            pattern: pattern,
            in: text,
            flags: flags,
            replacementTemplate: "$1=$2%",
            maxMatches: 10
        )

        #expect(asyncResult.pattern == syncResult.pattern)
        #expect(asyncResult.flags == syncResult.flags)
        #expect(asyncResult.matchCount == syncResult.matchCount)
        #expect(asyncResult.isTruncated == syncResult.isTruncated)
        #expect(asyncResult.matches == syncResult.matches)
        #expect(asyncResult.replacedText == syncResult.replacedText)
    }

    @Test("all 10 built-in presets have unique IDs and match their own sampleText")
    func presetsUniqueIDsAndMatchSamples() throws {
        let presets = DevRegexService.presets
        #expect(presets.count == 10)

        let uniqueIDs = Set(presets.map(\.id))
        #expect(uniqueIDs.count == presets.count)

        for preset in presets {
            let result = try service.evaluate(
                pattern: preset.pattern,
                in: preset.sampleText,
                flags: preset.flags
            )
            #expect(result.matchCount >= 1, "Preset '\(preset.id)' did not match its sampleText")
        }
    }
}

// MARK: - 2. DevTimeCronService Tests (18 tests)

@Suite("DevTimeCronService")
struct DevTimeCronServiceTests {
    private let service = DevTimeCronService()

    private func makeUTCDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 0,
        minute: Int = 0,
        second: Int = 0
    ) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.gmt
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return try #require(calendar.date(from: components))
    }

    @Test("detectUnixUnit distinguishes seconds, milliseconds, microseconds, and nanoseconds including negative inputs")
    func detectUnixUnitAllScales() {
        #expect(service.detectUnixUnit(for: "1704067200") == .seconds)
        #expect(service.detectUnixUnit(for: "-86400") == .seconds)
        #expect(service.detectUnixUnit(for: "1704067200.5") == .seconds)
        #expect(service.detectUnixUnit(for: "1704067200000") == .milliseconds)
        #expect(service.detectUnixUnit(for: "-864000000000") == .milliseconds)
        #expect(service.detectUnixUnit(for: "1704067200000000") == .microseconds)
        #expect(service.detectUnixUnit(for: "-1704067200000000") == .microseconds)
        #expect(service.detectUnixUnit(for: "1704067200000000000") == .nanoseconds)
        #expect(service.detectUnixUnit(for: "-1704067200000000000") == .nanoseconds)
    }

    @Test("convertTimestamp parses 'now' deterministically against referenceDate")
    func convertTimestampNow() throws {
        let reference = try makeUTCDate(year: 2024, month: 1, day: 1, hour: 12, minute: 30, second: 0)
        let result = try service.convertTimestamp(
            "  NoW  ",
            timeZoneIdentifiers: ["UTC"],
            referenceDate: reference
        )

        #expect(result.date == reference)
        #expect(result.detectedUnit == nil)
        #expect(result.iso8601UTC == "2024-01-01T12:30:00Z")
        #expect(result.relativeDescription == "just now")
    }

    @Test("convertTimestamp parses integer and decimal Unix timestamps across all 4 units")
    func convertTimestampAllUnixUnits() throws {
        let reference = try makeUTCDate(year: 2024, month: 1, day: 1)

        let secResult = try service.convertTimestamp("1704067200", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(secResult.detectedUnit == .seconds)
        #expect(secResult.unixSeconds == 1_704_067_200)
        #expect(secResult.iso8601UTC == "2024-01-01T00:00:00Z")

        let decimalSecResult = try service.convertTimestamp("1704067200.5", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(decimalSecResult.detectedUnit == .seconds)
        #expect(decimalSecResult.unixSeconds == 1_704_067_200)
        #expect(decimalSecResult.unixMilliseconds == 1_704_067_200_500)
        #expect(decimalSecResult.unixMicroseconds == 1_704_067_200_500_000)

        let msResult = try service.convertTimestamp("1704067200000", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(msResult.detectedUnit == .milliseconds)
        #expect(msResult.unixSeconds == 1_704_067_200)

        let usResult = try service.convertTimestamp("1704067200000000", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(usResult.detectedUnit == .microseconds)
        #expect(usResult.unixSeconds == 1_704_067_200)

        let nsResult = try service.convertTimestamp("1704067200000000000", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(nsResult.detectedUnit == .nanoseconds)
        #expect(nsResult.unixSeconds == 1_704_067_200)

        let negativeResult = try service.convertTimestamp("-86400", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(negativeResult.detectedUnit == .seconds)
        #expect(negativeResult.iso8601UTC == "1969-12-31T00:00:00Z")
    }

    @Test("convertTimestamp honors explicit unitOverride")
    func convertTimestampUnitOverride() throws {
        let reference = Date(timeIntervalSince1970: 0)
        let result = try service.convertTimestamp(
            "5000",
            unitOverride: .milliseconds,
            timeZoneIdentifiers: ["UTC"],
            referenceDate: reference
        )

        #expect(result.detectedUnit == .milliseconds)
        #expect(result.unixSeconds == 5)
        #expect(result.unixMilliseconds == 5_000)
        #expect(result.iso8601UTC == "1970-01-01T00:00:05Z")
    }

    @Test("convertTimestamp parses ISO-8601 with and without fractional seconds, Z, and timezone offsets")
    func convertTimestampISO8601Variants() throws {
        let reference = try makeUTCDate(year: 2024, month: 1, day: 1)

        let plainUTC = try service.convertTimestamp("2024-01-01T00:00:00Z", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(plainUTC.detectedUnit == nil)
        #expect(plainUTC.unixSeconds == 1_704_067_200)

        let fractionalUTC = try service.convertTimestamp("2024-01-01T00:00:00.500Z", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(fractionalUTC.unixMilliseconds == 1_704_067_200_500)

        let positiveOffset = try service.convertTimestamp("2024-01-01T06:00:00+06:00", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(positiveOffset.unixSeconds == 1_704_067_200)

        let negativeOffset = try service.convertTimestamp("2023-12-31T19:00:00-05:00", timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(negativeOffset.unixSeconds == 1_704_067_200)
    }

    @Test("convertTimestamp parses RFC-2822, yyyy-MM-dd HH:mm:ss, and yyyy-MM-dd")
    func convertTimestampRFC2822AndCommonFormats() throws {
        let reference = try makeUTCDate(year: 2024, month: 1, day: 1)

        let rfc2822 = try service.convertTimestamp(
            "Mon, 01 Jan 2024 00:00:00 +0000",
            timeZoneIdentifiers: ["UTC"],
            referenceDate: reference
        )
        #expect(rfc2822.unixSeconds == 1_704_067_200)

        let spaceDateTime = try service.convertTimestamp(
            "2024-01-01 00:00:00",
            timeZoneIdentifiers: ["UTC"],
            referenceDate: reference
        )
        #expect(spaceDateTime.unixSeconds == 1_704_067_200)

        let dateOnly = try service.convertTimestamp(
            "2024-01-01",
            timeZoneIdentifiers: ["UTC"],
            referenceDate: reference
        )
        #expect(dateOnly.unixSeconds == 1_704_067_200)
    }

    @Test("convertTimestamp throws on empty input, garbage timestamp, and unknown timezone")
    func convertTimestampErrorHandling() {
        #expect(throws: DevTimeCronError.emptyInput) {
            _ = try service.convertTimestamp("   ")
        }

        #expect(throws: DevTimeCronError.invalidTimestamp("not-a-date")) {
            _ = try service.convertTimestamp("not-a-date")
        }

        #expect(throws: DevTimeCronError.invalidTimeZone("Mars/Olympus_Mons")) {
            _ = try service.convertTimestamp("1704067200", timeZoneIdentifiers: ["Mars/Olympus_Mons"])
        }
    }

    @Test("convertDate formats UTC, Asia/Dhaka zones, ISO-8601 UTC, and RFC-2822 UTC")
    func convertDateMultiTimezoneOutputs() throws {
        let date = try makeUTCDate(year: 2024, month: 1, day: 1, hour: 0, minute: 0, second: 0)
        let result = service.convertDate(
            date,
            timeZoneIdentifiers: ["UTC", "Asia/Dhaka"],
            referenceDate: date
        )

        #expect(result.iso8601UTC == "2024-01-01T00:00:00Z")
        #expect(result.rfc2822UTC == "Mon, 01 Jan 2024 00:00:00 +0000")
        #expect(result.zones.count == 2)

        let utcZone = result.zones[0]
        #expect(utcZone.id == "UTC")
        #expect(utcZone.label == "UTC")
        #expect(utcZone.offsetString == "UTC+00:00")
        #expect(utcZone.formattedISO8601 == "2024-01-01T00:00:00Z")
        #expect(utcZone.formattedReadable == "2024-01-01 00:00:00")

        let dhakaZone = result.zones[1]
        #expect(dhakaZone.id == "Asia/Dhaka")
        #expect(dhakaZone.label == "Dhaka")
        #expect(dhakaZone.offsetString == "UTC+06:00")
        #expect(dhakaZone.formattedISO8601 == "2024-01-01T06:00:00+06:00")
        #expect(dhakaZone.formattedReadable == "2024-01-01 06:00:00")
    }

    @Test("convertDate produces deterministic relative descriptions for now, future, and past")
    func convertDateRelativeDescriptions() throws {
        let reference = try makeUTCDate(year: 2026, month: 6, day: 15, hour: 12, minute: 0, second: 0)

        let exactNow = service.convertDate(reference, timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(exactNow.relativeDescription == "just now")

        let future90s = service.convertDate(reference.addingTimeInterval(90), timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(future90s.relativeDescription == "in 1m 30s")

        let future2h = service.convertDate(reference.addingTimeInterval(7_200), timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(future2h.relativeDescription == "in 2h")

        let past45s = service.convertDate(reference.addingTimeInterval(-45), timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(past45s.relativeDescription == "45s ago")

        let past1d1h = service.convertDate(reference.addingTimeInterval(-90_000), timeZoneIdentifiers: ["UTC"], referenceDate: reference)
        #expect(past1d1h.relativeDescription == "1d 1h ago")
    }

    @Test("parseCron expands all standard macros")
    func parseCronStandardMacros() throws {
        let yearly = try service.parseCron("@yearly")
        #expect(yearly.normalizedExpression == "0 0 1 1 *")

        let annually = try service.parseCron("@ANNUALLY")
        #expect(annually.normalizedExpression == "0 0 1 1 *")

        let monthly = try service.parseCron("@monthly")
        #expect(monthly.normalizedExpression == "0 0 1 * *")

        let weekly = try service.parseCron("@weekly")
        #expect(weekly.normalizedExpression == "0 0 * * 0")

        let daily = try service.parseCron("@daily")
        #expect(daily.normalizedExpression == "0 0 * * *")

        let midnight = try service.parseCron("@midnight")
        #expect(midnight.normalizedExpression == "0 0 * * *")

        let hourly = try service.parseCron("@hourly")
        #expect(hourly.normalizedExpression == "0 * * * *")
    }

    @Test("parseCron handles wildcards, steps, ranges, stepped ranges, and comma lists")
    func parseCronRangesStepsAndLists() throws {
        let stepped = try service.parseCron("10-30/5 */6 1-5 * *")
        #expect(stepped.minute.values == [10, 15, 20, 25, 30])
        #expect(stepped.hour.values == [0, 6, 12, 18])
        #expect(stepped.dayOfMonth.values == [1, 2, 3, 4, 5])
        #expect(stepped.month.values == Array(1...12))
        #expect(stepped.dayOfWeek.values == Array(0...6))
        #expect(stepped.isDayOfMonthRestricted == true)
        #expect(stepped.isDayOfWeekRestricted == false)

        let listed = try service.parseCron("0,15,30,45 * * * */2")
        #expect(listed.minute.values == [0, 15, 30, 45])
        #expect(listed.hour.values == Array(0...23))
        #expect(listed.dayOfWeek.values == [0, 2, 4, 6])
        #expect(listed.isDayOfMonthRestricted == false)
        #expect(listed.isDayOfWeekRestricted == true)
    }

    @Test("parseCron handles case-insensitive month/weekday names and normalizes Sunday 7 to 0")
    func parseCronAliasesAndSundayNormalization() throws {
        let parsed = try service.parseCron("0 9 * JAN-MAR,dec MON-FRI,7")
        #expect(parsed.month.values == [1, 2, 3, 12])
        #expect(parsed.dayOfWeek.values == [0, 1, 2, 3, 4, 5])

        let sundayOnly = try service.parseCron("0 0 * * 7")
        #expect(sundayOnly.dayOfWeek.values == [0])
    }

    @Test("parseCron rejects malformed, out-of-range, reversed-range, and invalid-step expressions")
    func parseCronRejections() {
        let invalidExpressions: [String] = [
            "",
            "@unknown",
            "* * * *",
            "* * * * * *",
            "*/0 * * * *",
            "60 * * * *",
            "0 24 * * *",
            "0 0 32 * *",
            "0 0 * 13 *",
            "0 0 * * 8",
            "10-5 * * * *",
            "abc * * * *"
        ]

        for expression in invalidExpressions {
            do {
                _ = try service.parseCron(expression)
                Issue.record("Expected invalidCronExpression for '\(expression)'")
            } catch DevTimeCronError.invalidCronExpression(let reason) {
                #expect(!reason.isEmpty)
            } catch {
                Issue.record("Unexpected error for '\(expression)': \(error)")
            }
        }
    }

    @Test("describeCron produces readable English schedules for common expressions")
    func describeCronCommonSchedules() throws {
        let everyMinute = try service.describeCron("* * * * *")
        #expect(everyMinute == "Every minute")

        let everyFive = try service.describeCron("*/5 * * * *")
        #expect(everyFive == "Every 5 minutes")

        let weekdayNine = try service.describeCron("0 9 * * 1-5")
        #expect(weekdayNine == "At 09:00, Monday through Friday")

        let daily = try service.describeCron("@daily")
        #expect(daily == "Every day at 00:00")

        let hourly = try service.describeCron("@hourly")
        #expect(hourly == "Every hour")
    }

    @Test("nextRuns computes exact UTC dates and returns empty array for count == 0")
    func nextRunsUTCAndZeroCount() throws {
        let utc = TimeZone.gmt
        let start = try makeUTCDate(year: 2026, month: 1, day: 1, hour: 10, minute: 0, second: 0)

        let zeroRuns = try service.nextRuns(for: "*/15 * * * *", count: 0, after: start, timeZone: utc)
        #expect(zeroRuns.isEmpty)

        let runs = try service.nextRuns(for: "*/15 * * * *", count: 4, after: start, timeZone: utc)
        let expected: [Date] = [
            try makeUTCDate(year: 2026, month: 1, day: 1, hour: 10, minute: 15),
            try makeUTCDate(year: 2026, month: 1, day: 1, hour: 10, minute: 30),
            try makeUTCDate(year: 2026, month: 1, day: 1, hour: 10, minute: 45),
            try makeUTCDate(year: 2026, month: 1, day: 1, hour: 11, minute: 0)
        ]
        #expect(runs == expected)
    }

    @Test("nextRuns evaluates local schedule times accurately in Asia/Dhaka timezone")
    func nextRunsAsiaDhakaTimezone() throws {
        let dhaka = try #require(TimeZone(identifier: "Asia/Dhaka"))
        // 2026-01-01T00:00:00Z is 2026-01-01 06:00:00 in Asia/Dhaka (UTC+06:00)
        let start = try makeUTCDate(year: 2026, month: 1, day: 1, hour: 0, minute: 0, second: 0)

        let runs = try service.nextRuns(for: "30 9 * * *", count: 2, after: start, timeZone: dhaka)
        let expected: [Date] = [
            // 09:30 +06:00 == 03:30 UTC
            try makeUTCDate(year: 2026, month: 1, day: 1, hour: 3, minute: 30),
            try makeUTCDate(year: 2026, month: 1, day: 2, hour: 3, minute: 30)
        ]
        #expect(runs == expected)
    }

    @Test("nextRuns implements Vixie cron OR-rule when both DOM and DOW are restricted vs single restriction")
    func nextRunsVixieORRuleVsSingleRestriction() throws {
        let utc = TimeZone.gmt
        // 2026-01-01 is Thursday; Mondays in Jan 2026 are 5, 12, 19; 15th is Thursday.
        let start = try makeUTCDate(year: 2026, month: 1, day: 1, hour: 0, minute: 0, second: 0)

        let bothRestricted = try service.nextRuns(for: "0 9 15 * 1", count: 4, after: start, timeZone: utc)
        let expectedBoth: [Date] = [
            try makeUTCDate(year: 2026, month: 1, day: 5, hour: 9, minute: 0),
            try makeUTCDate(year: 2026, month: 1, day: 12, hour: 9, minute: 0),
            try makeUTCDate(year: 2026, month: 1, day: 15, hour: 9, minute: 0),
            try makeUTCDate(year: 2026, month: 1, day: 19, hour: 9, minute: 0)
        ]
        #expect(bothRestricted == expectedBoth)

        let domOnly = try service.nextRuns(for: "0 9 15 * *", count: 2, after: start, timeZone: utc)
        let expectedDomOnly: [Date] = [
            try makeUTCDate(year: 2026, month: 1, day: 15, hour: 9, minute: 0),
            try makeUTCDate(year: 2026, month: 2, day: 15, hour: 9, minute: 0)
        ]
        #expect(domOnly == expectedDomOnly)

        let dowOnly = try service.nextRuns(for: "0 9 * * 1", count: 3, after: start, timeZone: utc)
        let expectedDowOnly: [Date] = [
            try makeUTCDate(year: 2026, month: 1, day: 5, hour: 9, minute: 0),
            try makeUTCDate(year: 2026, month: 1, day: 12, hour: 9, minute: 0),
            try makeUTCDate(year: 2026, month: 1, day: 19, hour: 9, minute: 0)
        ]
        #expect(dowOnly == expectedDowOnly)
    }

    @Test("nextRuns finds leap-day 2028-02-29 and throws noMatchingRunDate on impossible Feb 31")
    func nextRunsLeapDayAndImpossibleDate() throws {
        let utc = TimeZone.gmt
        let start = try makeUTCDate(year: 2026, month: 1, day: 1, hour: 0, minute: 0, second: 0)

        let leapRuns = try service.nextRuns(for: "0 0 29 2 *", count: 2, after: start, timeZone: utc)
        let expectedLeapRuns: [Date] = [
            try makeUTCDate(year: 2028, month: 2, day: 29, hour: 0, minute: 0),
            try makeUTCDate(year: 2032, month: 2, day: 29, hour: 0, minute: 0)
        ]
        #expect(leapRuns == expectedLeapRuns)

        #expect(throws: DevTimeCronError.noMatchingRunDate) {
            _ = try service.nextRuns(for: "0 0 31 2 *", count: 1, after: start, timeZone: utc)
        }
    }
}

// MARK: - 3. DevNumberBaseService Tests (17 tests)

@Suite("DevNumberBaseService")
struct DevNumberBaseServiceTests {
    private let service = DevNumberBaseService()

    @Test("parse detects 0b, 0o, 0x, and decimal prefixes with underscore and space separators")
    func parseAutoPrefixAndSeparators() throws {
        let bin = try service.parse("0b1010_1100", bitWidth: .bits8)
        #expect(bin.unsignedValue == 0xAC)

        let oct = try service.parse("0o755", bitWidth: .bits16)
        #expect(oct.unsignedValue == 493)

        let hex = try service.parse("0xDEADBEEF", bitWidth: .bits32)
        #expect(hex.unsignedValue == 0xDEADBEEF)

        let spacedHex = try service.parse("0xDE AD_BE EF", bitWidth: .bits32)
        #expect(spacedHex.unsignedValue == 0xDEADBEEF)

        let dec = try service.parse("42", bitWidth: .bits8)
        #expect(dec.unsignedValue == 42)
    }

    @Test("parse respects explicit base with optional matching prefix")
    func parseExplicitBaseWithOptionalPrefix() throws {
        let binBare = try service.parse("1111_0000", base: .binary, bitWidth: .bits8)
        let binPrefixed = try service.parse("0B11110000", base: .binary, bitWidth: .bits8)
        #expect(binBare.unsignedValue == 0xF0)
        #expect(binPrefixed.unsignedValue == 0xF0)

        let octBare = try service.parse("77", base: .octal, bitWidth: .bits8)
        let octPrefixed = try service.parse("0o77", base: .octal, bitWidth: .bits8)
        #expect(octBare.unsignedValue == 63)
        #expect(octPrefixed.unsignedValue == 63)

        let hexBare = try service.parse("cafe", base: .hexadecimal, bitWidth: .bits16)
        let hexPrefixed = try service.parse("0xCAFE", base: .hexadecimal, bitWidth: .bits16)
        #expect(hexBare.unsignedValue == 0xCAFE)
        #expect(hexPrefixed.unsignedValue == 0xCAFE)
    }

    @Test("format populates all representations across 8-bit, 16-bit, 32-bit, and 64-bit modes")
    func formatAllBitWidths() {
        let res8 = service.format(0x41, bitWidth: .bits8)
        #expect(res8.bitWidth == .bits8)
        #expect(res8.unsignedValue == 65)
        #expect(res8.signedValue == 65)
        #expect(res8.binary == "1000001")
        #expect(res8.binaryPadded == "01000001")
        #expect(res8.binaryGrouped == "0100 0001")
        #expect(res8.octal == "101")
        #expect(res8.decimalUnsigned == "65")
        #expect(res8.decimalSigned == "65")
        #expect(res8.hexLower == "41")
        #expect(res8.hexUpper == "41")
        #expect(res8.hexPaddedUpper == "41")
        #expect(res8.bytesBigEndian == [0x41])
        #expect(res8.asciiPreview == "A")
        #expect(res8.setBitCount == 2)
        let expectedBits8: [Bool] = [true, false, false, false, false, false, true, false]
        #expect(res8.bitsLSBFirst == expectedBits8)

        let res16 = service.format(0x4142, bitWidth: .bits16)
        #expect(res16.hexPaddedUpper == "4142")
        #expect(res16.bytesBigEndian == [0x41, 0x42])
        #expect(res16.asciiPreview == "AB")
        #expect(res16.bitsLSBFirst.count == 16)

        let res32 = service.format(0x4869_0021, bitWidth: .bits32)
        #expect(res32.hexPaddedUpper == "48690021")
        #expect(res32.bytesBigEndian == [0x48, 0x69, 0x00, 0x21])
        #expect(res32.asciiPreview == "Hi.!")
        #expect(res32.bitsLSBFirst.count == 32)

        let res64 = service.format(0x00FF, bitWidth: .bits64)
        #expect(res64.hexPaddedUpper == "00000000000000FF")
        #expect(res64.bytesBigEndian == [0, 0, 0, 0, 0, 0, 0, 0xFF])
        #expect(res64.setBitCount == 8)
        #expect(res64.bitsLSBFirst.count == 64)
    }

    @Test("parse maintains two's complement consistency for 8-bit boundary values")
    func twosComplementBits8Boundaries() throws {
        let hexFF = try service.parse("0xFF", bitWidth: .bits8)
        #expect(hexFF.unsignedValue == 255)
        #expect(hexFF.signedValue == -1)
        #expect(hexFF.decimalUnsigned == "255")
        #expect(hexFF.decimalSigned == "-1")

        let minusOne = try service.parse("-1", bitWidth: .bits8)
        #expect(minusOne.unsignedValue == 255)
        #expect(minusOne.signedValue == -1)
        #expect(minusOne.binaryPadded == "11111111")

        let minInt8 = try service.parse("-128", bitWidth: .bits8)
        #expect(minInt8.unsignedValue == 128)
        #expect(minInt8.signedValue == -128)
        #expect(minInt8.hexPaddedUpper == "80")

        let negZero = try service.parse("-0", bitWidth: .bits8)
        #expect(negZero.unsignedValue == 0)
        #expect(negZero.signedValue == 0)
    }

    @Test("parse handles two's complement across 16-bit, 32-bit, and 64-bit widths including Int64.min")
    func twosComplementWiderBitWidths() throws {
        let minusOne16 = try service.parse("-1", bitWidth: .bits16)
        #expect(minusOne16.unsignedValue == 0xFFFF)
        #expect(minusOne16.signedValue == -1)

        let minusOne32 = try service.parse("-1", bitWidth: .bits32)
        #expect(minusOne32.unsignedValue == 0xFFFF_FFFF)
        #expect(minusOne32.signedValue == -1)

        let int64Min = try service.parse("-9223372036854775808", bitWidth: .bits64)
        #expect(int64Min.unsignedValue == (UInt64(1) << 63))
        #expect(int64Min.signedValue == Int64.min)
    }

    @Test("parse throws overflow for values outside active bit width bounds")
    func parseOverflowErrors() {
        let cases: [(String, BitWidthMode)] = [
            ("-129", .bits8),
            ("256", .bits8),
            ("-32769", .bits16),
            ("65536", .bits16),
            ("99999999999999999999999999", .bits64)
        ]

        for entry in cases {
            let input = entry.0
            let width = entry.1
            do {
                _ = try service.parse(input, bitWidth: width)
                Issue.record("Expected overflow for '\(input)' in \(width.label)")
            } catch DevNumberBaseError.overflow(let message) {
                #expect(!message.isEmpty)
            } catch {
                Issue.record("Unexpected error for '\(input)': \(error)")
            }
        }
    }

    @Test("parse throws emptyInput and invalidFormat for invalid digits or missing payloads")
    func parseEmptyAndInvalidFormatErrors() {
        #expect(throws: DevNumberBaseError.emptyInput) {
            _ = try service.parse("   ")
        }

        let malformed: [String] = ["0b102", "0o89", "0xZZ", "0x", "-", "12A"]
        for input in malformed {
            do {
                _ = try service.parse(input, bitWidth: .bits64)
                Issue.record("Expected invalidFormat for '\(input)'")
            } catch DevNumberBaseError.invalidFormat(let message) {
                #expect(!message.isEmpty)
            } catch {
                Issue.record("Unexpected error for '\(input)': \(error)")
            }
        }
    }

    @Test("toggleBit flips LSB and MSB cleanly and rejects out-of-range bit indices")
    func toggleBitAndBoundsValidation() throws {
        let toggledLSB = try service.toggleBit(at: 0, in: 0b0010_0100, bitWidth: .bits8)
        #expect(toggledLSB.unsignedValue == 0b0010_0101)

        let toggledMSB = try service.toggleBit(at: 7, in: toggledLSB.unsignedValue, bitWidth: .bits8)
        #expect(toggledMSB.unsignedValue == 0b1010_0101)

        let toggledMSBBack = try service.toggleBit(at: 7, in: toggledMSB.unsignedValue, bitWidth: .bits8)
        #expect(toggledMSBBack.unsignedValue == 0b0010_0101)

        #expect(throws: DevNumberBaseError.invalidBitIndex(index: -1, bitWidth: 8)) {
            _ = try service.toggleBit(at: -1, in: 0, bitWidth: .bits8)
        }
        #expect(throws: DevNumberBaseError.invalidBitIndex(index: 8, bitWidth: 8)) {
            _ = try service.toggleBit(at: 8, in: 0, bitWidth: .bits8)
        }
    }

    @Test("setBit sets and clears individual bits without disturbing neighbors and checks bounds")
    func setBitAndBoundsValidation() throws {
        let initial: UInt64 = 0b0000_1111
        let setMSB = try service.setBit(at: 7, to: true, in: initial, bitWidth: .bits8)
        #expect(setMSB.unsignedValue == 0b1000_1111)

        let setMSBAgain = try service.setBit(at: 7, to: true, in: setMSB.unsignedValue, bitWidth: .bits8)
        #expect(setMSBAgain.unsignedValue == 0b1000_1111)

        let clearLSB = try service.setBit(at: 0, to: false, in: setMSBAgain.unsignedValue, bitWidth: .bits8)
        #expect(clearLSB.unsignedValue == 0b1000_1110)

        #expect(throws: DevNumberBaseError.invalidBitIndex(index: -2, bitWidth: 16)) {
            _ = try service.setBit(at: -2, to: true, in: 0, bitWidth: .bits16)
        }
        #expect(throws: DevNumberBaseError.invalidBitIndex(index: 16, bitWidth: 16)) {
            _ = try service.setBit(at: 16, to: false, in: 0, bitWidth: .bits16)
        }
    }

    @Test("applyBitwise computes AND, OR, XOR, and NOT accurately within active bit width")
    func bitwiseLogicOperators() {
        let a: UInt64 = 0b1100_1010
        let b: UInt64 = 0b1010_1100

        let andRes = service.applyBitwise(.and, lhs: a, rhs: b, bitWidth: .bits8)
        #expect(andRes.unsignedValue == 0b1000_1000)

        let orRes = service.applyBitwise(.or, lhs: a, rhs: b, bitWidth: .bits8)
        #expect(orRes.unsignedValue == 0b1110_1110)

        let xorRes = service.applyBitwise(.xor, lhs: a, rhs: b, bitWidth: .bits8)
        #expect(xorRes.unsignedValue == 0b0110_0110)

        let notRes = service.applyBitwise(.not, lhs: 0b1010_0101, bitWidth: .bits8)
        #expect(notRes.unsignedValue == 0b0101_1010)
    }

    @Test("applyBitwise computes shiftLeft and logicalShiftRight including shifts >= bitWidth")
    func bitwiseShiftLeftAndLogicalRight() {
        let shl = service.applyBitwise(.shiftLeft, lhs: 0b0000_0101, rhs: 2, bitWidth: .bits8)
        #expect(shl.unsignedValue == 0b0001_0100)

        let shlOverflow = service.applyBitwise(.shiftLeft, lhs: 0xFF, rhs: 8, bitWidth: .bits8)
        #expect(shlOverflow.unsignedValue == 0)

        let lsr = service.applyBitwise(.logicalShiftRight, lhs: 0x80, rhs: 1, bitWidth: .bits8)
        #expect(lsr.unsignedValue == 0x40)

        let lsrOverflow = service.applyBitwise(.logicalShiftRight, lhs: 0xFF, rhs: 12, bitWidth: .bits8)
        #expect(lsrOverflow.unsignedValue == 0)
    }

    @Test("applyBitwise arithmeticShiftRight preserves sign bit for negative and positive values")
    func bitwiseArithmeticShiftRight() {
        let negShift1 = service.applyBitwise(.arithmeticShiftRight, lhs: 0x80, rhs: 1, bitWidth: .bits8)
        #expect(negShift1.unsignedValue == 0xC0)

        let negShift0 = service.applyBitwise(.arithmeticShiftRight, lhs: 0x80, rhs: 0, bitWidth: .bits8)
        #expect(negShift0.unsignedValue == 0x80)

        let negShiftWide = service.applyBitwise(.arithmeticShiftRight, lhs: 0x80, rhs: 8, bitWidth: .bits8)
        #expect(negShiftWide.unsignedValue == 0xFF)

        let posShift1 = service.applyBitwise(.arithmeticShiftRight, lhs: 0x40, rhs: 1, bitWidth: .bits8)
        #expect(posShift1.unsignedValue == 0x20)

        let posShiftWide = service.applyBitwise(.arithmeticShiftRight, lhs: 0x40, rhs: 8, bitWidth: .bits8)
        #expect(posShiftWide.unsignedValue == 0x00)
    }

    @Test("applyBitwise computes rotateLeft and rotateRight including wraparound shifts")
    func bitwiseRotateLeftAndRight() {
        let rol1 = service.applyBitwise(.rotateLeft, lhs: 0b1000_0001, rhs: 1, bitWidth: .bits8)
        #expect(rol1.unsignedValue == 0b0000_0011)

        let rol8 = service.applyBitwise(.rotateLeft, lhs: 0b1000_0001, rhs: 8, bitWidth: .bits8)
        #expect(rol8.unsignedValue == 0b1000_0001)

        let rol9 = service.applyBitwise(.rotateLeft, lhs: 0b1000_0001, rhs: 9, bitWidth: .bits8)
        #expect(rol9.unsignedValue == 0b0000_0011)

        let ror1 = service.applyBitwise(.rotateRight, lhs: 0b1000_0001, rhs: 1, bitWidth: .bits8)
        #expect(ror1.unsignedValue == 0b1100_0000)

        let ror8 = service.applyBitwise(.rotateRight, lhs: 0b1000_0001, rhs: 8, bitWidth: .bits8)
        #expect(ror8.unsignedValue == 0b1000_0001)

        let ror9 = service.applyBitwise(.rotateRight, lhs: 0b1000_0001, rhs: 9, bitWidth: .bits8)
        #expect(ror9.unsignedValue == 0b1100_0000)
    }

    @Test("textToASCIIBytes emits exact character, decimal, padded hex, and 8-bit binary fields")
    func textToASCIIBytesInspectsPrintableAndControl() {
        let entries = service.textToASCIIBytes("A\n!")
        #expect(entries.count == 3)

        let firstChar = entries[0].character
        let firstDec = entries[0].decimal
        let firstHex = entries[0].hex
        let firstBin = entries[0].binary
        #expect(firstChar == "A")
        #expect(firstDec == 65)
        #expect(firstHex == "41")
        #expect(firstBin == "01000001")

        let secondChar = entries[1].character
        let secondDec = entries[1].decimal
        let secondHex = entries[1].hex
        let secondBin = entries[1].binary
        #expect(secondChar == ".")
        #expect(secondDec == 10)
        #expect(secondHex == "0A")
        #expect(secondBin == "00001010")

        let thirdChar = entries[2].character
        let thirdDec = entries[2].decimal
        let thirdHex = entries[2].hex
        let thirdBin = entries[2].binary
        #expect(thirdChar == "!")
        #expect(thirdDec == 33)
        #expect(thirdHex == "21")
        #expect(thirdBin == "00100001")
    }

    @Test("textToASCIIBytes and asciiBytesToText round-trip across hexadecimal, decimal, and binary")
    func asciiBytesRoundTripAllBases() throws {
        let original = "PocketKit!"
        let entries = service.textToASCIIBytes(original)

        let hexString = entries.map(\.hex).joined(separator: " ")
        let fromHex = try service.asciiBytesToText(hexString, base: .hexadecimal)
        #expect(fromHex == original)

        let decString = entries.map { String($0.decimal) }.joined(separator: ", ")
        let fromDec = try service.asciiBytesToText(decString, base: .decimal)
        #expect(fromDec == original)

        let binString = entries.map { "0b\($0.binary)" }.joined(separator: ";")
        let fromBin = try service.asciiBytesToText(binString, base: .binary)
        #expect(fromBin == original)
    }

    @Test("asciiBytesToText rejects empty input, bytes > 255, and invalid UTF-8 sequences")
    func asciiBytesToTextErrors() {
        #expect(throws: DevNumberBaseError.emptyInput) {
            _ = try service.asciiBytesToText("   ", base: .hexadecimal)
        }

        do {
            _ = try service.asciiBytesToText("65 256", base: .decimal)
            Issue.record("Expected overflow for byte value 256")
        } catch DevNumberBaseError.overflow(let message) {
            #expect(!message.isEmpty)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        do {
            _ = try service.asciiBytesToText("FF FE", base: .hexadecimal)
            Issue.record("Expected invalidFormat for invalid UTF-8 byte sequence")
        } catch DevNumberBaseError.invalidFormat(let message) {
            #expect(!message.isEmpty)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("NumberBase, BitWidthMode, and BitwiseOperator metadata properties are consistent")
    func metadataPropertiesConsistency() {
        #expect(NumberBase.binary.prefix == "0b")
        #expect(NumberBase.octal.prefix == "0o")
        #expect(NumberBase.decimal.prefix == "")
        #expect(NumberBase.hexadecimal.prefix == "0x")

        #expect(BitWidthMode.bits8.mask == 0xFF)
        #expect(BitWidthMode.bits8.signBitMask == 0x80)
        #expect(BitWidthMode.bits8.byteCount == 1)
        #expect(BitWidthMode.bits64.mask == UInt64.max)
        #expect(BitWidthMode.bits64.byteCount == 8)

        #expect(BitwiseOperator.not.isUnary == true)
        #expect(BitwiseOperator.and.isUnary == false)
        #expect(BitwiseOperator.allCases.count == 9)
    }
}

// MARK: - 4. DevColorService Tests (17 tests)

@Suite("DevColorService")
struct DevColorServiceTests {
    private let service = DevColorService()

    private func isClose(_ lhs: Double, _ rhs: Double, tolerance: Double = 1e-4) -> Bool {
        abs(lhs - rhs) <= tolerance
    }

    @Test("parse decodes #RGB, #RGBA, #RRGGBB, and #RRGGBBAA with or without # and mixed case")
    func parseHexFormats() throws {
        let rgb3 = try service.parse("#f80")
        #expect(rgb3.redByte == 0xFF)
        #expect(rgb3.greenByte == 0x88)
        #expect(rgb3.blueByte == 0x00)
        #expect(rgb3.alphaByte == 0xFF)

        let rgba4 = try service.parse("0f8c")
        #expect(rgba4.redByte == 0x00)
        #expect(rgba4.greenByte == 0xFF)
        #expect(rgba4.blueByte == 0x88)
        #expect(rgba4.alphaByte == 0xCC)

        let rgb6 = try service.parse("#0A84ff")
        #expect(rgb6.redByte == 10)
        #expect(rgb6.greenByte == 132)
        #expect(rgb6.blueByte == 255)
        #expect(rgb6.alphaByte == 255)

        let rgba8 = try service.parse("1C2d3E80")
        #expect(rgba8.redByte == 0x1C)
        #expect(rgba8.greenByte == 0x2D)
        #expect(rgba8.blueByte == 0x3E)
        #expect(rgba8.alphaByte == 0x80)
    }

    @Test("parse decodes CSS RGB/RGBA comma, CSS Color 4 space/slash, and percentage syntaxes")
    func parseCSSRGBFormats() throws {
        let commaRGB = try service.parse("rgb(255, 87, 51)")
        #expect(commaRGB.redByte == 255)
        #expect(commaRGB.greenByte == 87)
        #expect(commaRGB.blueByte == 51)
        #expect(isClose(commaRGB.alpha, 1.0))

        let commaRGBA = try service.parse("rgba(255, 87, 51, 0.5)")
        #expect(commaRGBA.redByte == 255)
        #expect(commaRGBA.greenByte == 87)
        #expect(commaRGBA.blueByte == 51)
        #expect(isClose(commaRGBA.alpha, 0.5))

        let css4Slash = try service.parse("rgb(255 87 51 / 50%)")
        #expect(css4Slash.redByte == 255)
        #expect(css4Slash.greenByte == 87)
        #expect(css4Slash.blueByte == 51)
        #expect(isClose(css4Slash.alpha, 0.5))

        let percentRGB = try service.parse("rgb(100% 0% 50%)")
        #expect(isClose(percentRGB.red, 1.0))
        #expect(isClose(percentRGB.green, 0.0))
        #expect(isClose(percentRGB.blue, 0.5))
        #expect(isClose(percentRGB.alpha, 1.0))
    }

    @Test("parse decodes HSL, HSLA, CSS Color 4 slash syntax, and angle units")
    func parseHSLAndHSLAFormats() throws {
        let hsl = try service.parse("hsl(210, 50%, 40%)")
        #expect(hsl.redByte == 51)
        #expect(hsl.greenByte == 102)
        #expect(hsl.blueByte == 153)
        #expect(isClose(hsl.alpha, 1.0))

        let hsla = try service.parse("hsla(210, 50%, 40%, 0.8)")
        #expect(hsla.redByte == 51)
        #expect(hsla.greenByte == 102)
        #expect(hsla.blueByte == 153)
        #expect(isClose(hsla.alpha, 0.8))

        let css4HSL = try service.parse("hsl(210 50% 40% / 80%)")
        #expect(css4HSL.redByte == 51)
        #expect(css4HSL.greenByte == 102)
        #expect(css4HSL.blueByte == 153)
        #expect(isClose(css4HSL.alpha, 0.8))

        let turnHSL = try service.parse("hsl(0.5turn, 100%, 50%)")
        #expect(turnHSL.redByte == 0)
        #expect(turnHSL.greenByte == 255)
        #expect(turnHSL.blueByte == 255)
    }

    @Test("parse decodes HSB/HSV and wraps negative or overflowing hues")
    func parseHSBHSVAndWrappedHues() throws {
        let hsb = try service.parse("hsb(120, 100%, 50%)")
        #expect(isClose(hsb.red, 0.0))
        #expect(isClose(hsb.green, 0.5))
        #expect(isClose(hsb.blue, 0.0))
        #expect(isClose(hsb.alpha, 1.0))

        let hsv = try service.parse("hsv(0, 100%, 100%)")
        #expect(isClose(hsv.red, 1.0))
        #expect(isClose(hsv.green, 0.0))
        #expect(isClose(hsv.blue, 0.0))

        let negHue = try service.parse("hsl(-60, 100%, 50%)")
        let posHue = try service.parse("hsl(300, 100%, 50%)")
        #expect(isClose(negHue.red, posHue.red))
        #expect(isClose(negHue.green, posHue.green))
        #expect(isClose(negHue.blue, posHue.blue))
        #expect(negHue.redByte == 255)
        #expect(negHue.greenByte == 0)
        #expect(negHue.blueByte == 255)
    }

    @Test("parse decodes CSS named colors case-insensitively")
    func parseCSSNamedColors() throws {
        let black = try service.parse("black")
        #expect(black == .black)

        let white = try service.parse("  WHITE  ")
        #expect(white == .white)

        let coral = try service.parse("Coral")
        #expect(coral.redByte == 255)
        #expect(coral.greenByte == 127)
        #expect(coral.blueByte == 80)

        let transparent = try service.parse("transparent")
        #expect(transparent == .clear)
    }

    @Test("parse throws emptyInput, invalidFormat, and outOfRange errors")
    func parseErrorCases() {
        #expect(throws: DevColorError.emptyInput) {
            _ = try service.parse("   ")
        }

        let invalidInputs: [String] = ["#12345", "#GGGGGG", "rgb(1, 2", "cmyk(0, 0, 0, 1)", "rgb(10, 20 / 0.5)"]
        for input in invalidInputs {
            do {
                _ = try service.parse(input)
                Issue.record("Expected invalidFormat for '\(input)'")
            } catch DevColorError.invalidFormat(let message) {
                #expect(!message.isEmpty)
            } catch {
                Issue.record("Unexpected error for '\(input)': \(error)")
            }
        }

        let outOfRangeInputs: [String] = ["rgb(300, 0, 0)", "hsl(120, 150%, 50%)", "rgba(0, 0, 0, 1.5)"]
        for input in outOfRangeInputs {
            do {
                _ = try service.parse(input)
                Issue.record("Expected outOfRange for '\(input)'")
            } catch DevColorError.outOfRange(let message) {
                #expect(!message.isEmpty)
            } catch {
                Issue.record("Unexpected error for '\(input)': \(error)")
            }
        }
    }

    @Test("toHSL and fromHSL round-trip primaries, achromatic gray, and mid-tone colors")
    func hslRoundTrip() {
        let samples: [DevRGBAColor] = [
            DevRGBAColor(red: 1.0, green: 0.0, blue: 0.0),
            DevRGBAColor(red: 0.0, green: 1.0, blue: 0.0),
            DevRGBAColor(red: 0.0, green: 0.0, blue: 1.0),
            DevRGBAColor(red: 0.5, green: 0.5, blue: 0.5),
            DevRGBAColor(redByte: 42, greenByte: 157, blueByte: 143, alpha: 0.75)
        ]

        for original in samples {
            let hsl = service.toHSL(original)
            let roundTripped = service.fromHSL(hsl)
            #expect(isClose(roundTripped.red, original.red, tolerance: 1e-6))
            #expect(isClose(roundTripped.green, original.green, tolerance: 1e-6))
            #expect(isClose(roundTripped.blue, original.blue, tolerance: 1e-6))
            #expect(isClose(roundTripped.alpha, original.alpha, tolerance: 1e-6))
        }

        let grayHSL = service.toHSL(DevRGBAColor(red: 0.5, green: 0.5, blue: 0.5))
        #expect(isClose(grayHSL.hue, 0.0))
        #expect(isClose(grayHSL.saturation, 0.0))
        #expect(isClose(grayHSL.lightness, 50.0))
    }

    @Test("toHSB and fromHSB round-trip primaries, achromatic tones, and mid-tone colors")
    func hsbRoundTrip() {
        let samples: [DevRGBAColor] = [
            DevRGBAColor(red: 1.0, green: 0.0, blue: 0.0),
            DevRGBAColor(red: 0.0, green: 1.0, blue: 0.0),
            DevRGBAColor(red: 0.0, green: 0.0, blue: 1.0),
            .black,
            .white,
            DevRGBAColor(red: 0.4, green: 0.4, blue: 0.4),
            DevRGBAColor(redByte: 231, greenByte: 111, blueByte: 81, alpha: 0.6)
        ]

        for original in samples {
            let hsb = service.toHSB(original)
            let roundTripped = service.fromHSB(hsb)
            #expect(isClose(roundTripped.red, original.red, tolerance: 1e-6))
            #expect(isClose(roundTripped.green, original.green, tolerance: 1e-6))
            #expect(isClose(roundTripped.blue, original.blue, tolerance: 1e-6))
            #expect(isClose(roundTripped.alpha, original.alpha, tolerance: 1e-6))
        }
    }

    @Test("snippets formats opaque colors in uppercase and lowercase HEX, CSS, SwiftUI, and NSColor")
    func snippetsOpaqueColor() {
        let pureBlue = DevRGBAColor(redByte: 0, greenByte: 0, blueByte: 255)

        let upper = service.snippets(for: pureBlue, uppercaseHex: true)
        #expect(upper.hex == "#0000FF")
        #expect(upper.hexWithAlpha == "#0000FFFF")
        #expect(upper.cssRGB == "rgb(0, 0, 255)")
        #expect(upper.cssHSL == "hsl(240, 100%, 50%)")
        #expect(upper.swiftUIColor == "Color(red: 0.000, green: 0.000, blue: 1.000)")
        #expect(upper.nsColor == "NSColor(srgbRed: 0.000, green: 0.000, blue: 1.000, alpha: 1.000)")

        let lower = service.snippets(for: pureBlue, uppercaseHex: false)
        #expect(lower.hex == "#0000ff")
        #expect(lower.hexWithAlpha == "#0000ffff")
    }

    @Test("snippets includes alpha channels for translucent colors")
    func snippetsTranslucentColor() {
        let halfRed = DevRGBAColor(redByte: 255, greenByte: 0, blueByte: 0, alpha: 0.5)
        let snippets = service.snippets(for: halfRed, uppercaseHex: true)

        #expect(snippets.hex == "#FF000080")
        #expect(snippets.hexWithAlpha == "#FF000080")
        #expect(snippets.cssRGB == "rgba(255, 0, 0, 0.5)")
        #expect(snippets.cssHSL == "hsla(0, 100%, 50%, 0.5)")
        #expect(snippets.swiftUIColor == "Color(red: 1.000, green: 0.000, blue: 0.000, opacity: 0.500)")
        #expect(snippets.nsColor == "NSColor(srgbRed: 1.000, green: 0.000, blue: 0.000, alpha: 0.500)")
    }

    @Test("WCAG relativeLuminance and contrastRatio evaluate black/white (21:1) and identical colors (1:1)")
    func wcagExtremeContrastRatios() {
        #expect(isClose(service.relativeLuminance(of: .black), 0.0, tolerance: 1e-6))
        #expect(isClose(service.relativeLuminance(of: .white), 1.0, tolerance: 1e-6))

        let blackOnWhite = service.contrastRatio(foreground: .black, background: .white)
        #expect(isClose(blackOnWhite.ratio, 21.0, tolerance: 1e-6))
        #expect(blackOnWhite.formattedRatio == "21.00:1")
        #expect(blackOnWhite.passesAANormal == true)
        #expect(blackOnWhite.passesAALarge == true)
        #expect(blackOnWhite.passesAAANormal == true)
        #expect(blackOnWhite.passesAAALarge == true)
        #expect(blackOnWhite.passesUIComponents == true)
        #expect(blackOnWhite.ratingLabel == "AAA")

        let sameColor = service.contrastRatio(foreground: .white, background: .white)
        #expect(isClose(sameColor.ratio, 1.0, tolerance: 1e-6))
        #expect(sameColor.formattedRatio == "1.00:1")
        #expect(sameColor.passesAANormal == false)
        #expect(sameColor.passesAALarge == false)
        #expect(sameColor.passesAAANormal == false)
        #expect(sameColor.passesAAALarge == false)
        #expect(sameColor.passesUIComponents == false)
        #expect(sameColor.ratingLabel == "Fail")
    }

    @Test("WCAG contrastRatio classifies intermediate AA, AA Large, and Fail thresholds")
    func wcagIntermediateThresholds() throws {
        // #707070 on white ≈ 4.95:1 (AA)
        let aaGray = try service.parse("#707070")
        let aaResult = service.contrastRatio(foreground: aaGray, background: .white)
        #expect(aaResult.ratio >= 4.5 && aaResult.ratio < 7.0)
        #expect(aaResult.passesAANormal == true)
        #expect(aaResult.passesAALarge == true)
        #expect(aaResult.passesAAANormal == false)
        #expect(aaResult.passesAAALarge == true)
        #expect(aaResult.passesUIComponents == true)
        #expect(aaResult.ratingLabel == "AA")

        // #8E8E8E on white ≈ 3.28:1 (AA Large)
        let aaLargeGray = try service.parse("#8E8E8E")
        let aaLargeResult = service.contrastRatio(foreground: aaLargeGray, background: .white)
        #expect(aaLargeResult.ratio >= 3.0 && aaLargeResult.ratio < 4.5)
        #expect(aaLargeResult.passesAANormal == false)
        #expect(aaLargeResult.passesAALarge == true)
        #expect(aaLargeResult.passesAAANormal == false)
        #expect(aaLargeResult.passesAAALarge == false)
        #expect(aaLargeResult.passesUIComponents == true)
        #expect(aaLargeResult.ratingLabel == "AA Large")

        // #CCCCCC on white ≈ 1.61:1 (Fail)
        let failGray = try service.parse("#CCCCCC")
        let failResult = service.contrastRatio(foreground: failGray, background: .white)
        #expect(failResult.ratio < 3.0)
        #expect(failResult.passesAALarge == false)
        #expect(failResult.ratingLabel == "Fail")
    }

    @Test("WCAG contrastRatio composites translucent foreground over background")
    func wcagTranslucentForegroundCompositing() {
        let opaqueResult = service.contrastRatio(foreground: .black, background: .white)
        let halfBlack = DevRGBAColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.5)
        let translucentResult = service.contrastRatio(foreground: halfBlack, background: .white)

        #expect(isClose(translucentResult.effectiveForeground.red, 0.5, tolerance: 1e-6))
        #expect(isClose(translucentResult.effectiveForeground.green, 0.5, tolerance: 1e-6))
        #expect(isClose(translucentResult.effectiveForeground.blue, 0.5, tolerance: 1e-6))
        #expect(isClose(translucentResult.effectiveForeground.alpha, 1.0, tolerance: 1e-6))
        #expect(translucentResult.ratio < opaqueResult.ratio)
        #expect(translucentResult.ratio > 3.5 && translucentResult.ratio < 4.5)
    }

    @Test("recommendedTextColor picks black on light backgrounds and white on dark backgrounds")
    func recommendedTextColorLightAndDark() throws {
        let yellow = try service.parse("yellow")
        let navy = try service.parse("navy")

        #expect(service.recommendedTextColor(on: .white) == .black)
        #expect(service.recommendedTextColor(on: yellow) == .black)
        #expect(service.recommendedTextColor(on: .black) == .white)
        #expect(service.recommendedTextColor(on: navy) == .white)
    }

    @Test("mix interpolates endpoints, midpoint, alpha, and clamps out-of-range ratios")
    func mixColorsAndClamping() {
        let a = DevRGBAColor(red: 0.0, green: 0.0, blue: 1.0, alpha: 0.2)
        let b = DevRGBAColor(red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0)

        let atZero = service.mix(a, with: b, ratio: 0.0)
        #expect(atZero == a)

        let atHalf = service.mix(a, with: b, ratio: 0.5)
        #expect(isClose(atHalf.red, 0.5))
        #expect(isClose(atHalf.green, 0.0))
        #expect(isClose(atHalf.blue, 0.5))
        #expect(isClose(atHalf.alpha, 0.6))

        let atOne = service.mix(a, with: b, ratio: 1.0)
        #expect(atOne == b)

        let clampedLow = service.mix(a, with: b, ratio: -2.0)
        #expect(clampedLow == a)

        let clampedHigh = service.mix(a, with: b, ratio: 3.5)
        #expect(clampedHigh == b)
    }

    @Test("generateTintsAndShades produces monotonic luminance progressions and valid contrast ratios")
    func generateTintsAndShadesMonotonicity() {
        let base = DevRGBAColor(redByte: 10, greenByte: 132, blueByte: 255)
        let baseLuminance = service.relativeLuminance(of: base)
        let palette = service.generateTintsAndShades(for: base, steps: 5)

        let tints = palette.tints
        let shades = palette.shades
        #expect(tints.count == 5)
        #expect(shades.count == 5)

        var previousTintLum = baseLuminance
        for swatch in tints {
            let lum = service.relativeLuminance(of: swatch.color)
            #expect(lum > previousTintLum)
            #expect(swatch.contrastOnWhite >= 1.0 && swatch.contrastOnWhite <= 21.0)
            #expect(swatch.contrastOnBlack >= 1.0 && swatch.contrastOnBlack <= 21.0)
            #expect(swatch.hex.hasPrefix("#"))
            previousTintLum = lum
        }

        var previousShadeLum = baseLuminance
        for swatch in shades {
            let lum = service.relativeLuminance(of: swatch.color)
            #expect(lum < previousShadeLum)
            #expect(swatch.contrastOnWhite >= 1.0 && swatch.contrastOnWhite <= 21.0)
            #expect(swatch.contrastOnBlack >= 1.0 && swatch.contrastOnBlack <= 21.0)
            #expect(swatch.hex.hasPrefix("#"))
            previousShadeLum = lum
        }
    }

    @Test("generateTintsAndShades returns empty arrays when steps <= 0")
    func generateTintsAndShadesZeroSteps() {
        let palette = service.generateTintsAndShades(for: .black, steps: 0)
        #expect(palette.tints.isEmpty)
        #expect(palette.shades.isEmpty)
    }
}
