//
//  QREventDateTimePickerSheet.swift
//  PocketKit
//
//  Spacious centered Date & Time picker sheet for the Event QR template.
//  Custom SwiftUI month calendar grid + roomy Hour / Minute / AM-PM controls
//  (time controls are hidden for All-Day events). Edits are staged locally and
//  only committed on `Done`; `Cancel` discards them. `End >= Start` is preserved
//  both by the calendar minimum-date guard and by the view model's date guards.
//

import SwiftUI

enum QREventDateField: String, Identifiable, Sendable {
    case start
    case end

    var id: String { rawValue }

    var sheetTitle: String {
        switch self {
        case .start: return "Select Start Date & Time"
        case .end: return "Select End Date & Time"
        }
    }
}

struct QREventDateTimePickerSheet: View {
    let field: QREventDateField
    let isAllDay: Bool
    /// Earliest selectable moment (the event `Start`) when picking `End`; `nil` for `Start`.
    let minimumDate: Date?
    let onCommit: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var draft: Date

    private let calendar = Calendar.current

    init(
        field: QREventDateField,
        initialDate: Date,
        isAllDay: Bool,
        minimumDate: Date?,
        onCommit: @escaping (Date) -> Void
    ) {
        self.field = field
        self.isAllDay = isAllDay
        self.minimumDate = minimumDate
        self.onCommit = onCommit
        let lowerBound = minimumDate.map { isAllDay ? Calendar.current.startOfDay(for: $0) : $0 }
        _draft = State(initialValue: Self.clampedEndDate(initialDate, minimumDate: lowerBound))
    }

    private var sheetSize: CGSize {
        isAllDay ? CGSize(width: 350, height: 420) : CGSize(width: 520, height: 420)
    }

    private var subtleSurfaceBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.045)
    }

    private var subtleSurfaceBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.14) : Color.white.opacity(0.12)
    }

    private var dividerColor: Color {
        colorScheme == .light ? Color.black.opacity(0.12) : Color.white.opacity(0.12)
    }

    private var summaryText: String {
        clampedDate(draft).formatted(date: .complete, time: isAllDay ? .omitted : .shortened)
    }

    private var clampedDraftBinding: Binding<Date> {
        Binding(
            get: { draft },
            set: { newValue in
                draft = clampedDate(newValue)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(field.sheetTitle)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Divider()

            VStack(spacing: 10) {
                if isAllDay {
                    calendarPicker
                        .frame(maxWidth: .infinity)
                } else {
                    HStack(alignment: .center, spacing: 14) {
                        calendarPicker
                            .frame(width: 282)

                        Rectangle()
                            .fill(dividerColor)
                            .frame(width: 1)
                            .padding(.vertical, 6)

                        timeControls
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                HStack(spacing: 6) {
                    Image(systemName: isAllDay ? "calendar" : "calendar.badge.clock")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text(summaryText)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(subtleSurfaceBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(subtleSurfaceBorder, lineWidth: 1)
                )
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Selected \(summaryText)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack(spacing: 10) {
                Button("Now") {
                    setNow()
                }
                .accessibilityLabel("Set to current date and time")

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Done") {
                    onCommit(clampedDate(draft))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .frame(width: sheetSize.width, height: sheetSize.height)
        .onChange(of: draft) { _, newValue in
            let clamped = clampedDate(newValue)
            if clamped != newValue {
                draft = clamped
            }
        }
    }

    // MARK: - Calendar

    private var calendarPicker: some View {
        EventCalendarMonthGrid(
            selection: clampedDraftBinding,
            minimumDate: minimumDate,
            calendar: calendar,
            accessibilityLabel: field == .start ? "Event start date" : "Event end date"
        )
    }

    // MARK: - Time Controls

    private var timeControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Time")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Picker("Hour", selection: hourBinding) {
                    ForEach(1...12, id: \.self) { hour in
                        Text("\(hour)").tag(hour)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 72)
                .accessibilityLabel("Hour")

                Text(":")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("Minute", selection: minuteBinding) {
                    ForEach(0..<60, id: \.self) { minute in
                        Text(String(format: "%02d", locale: Locale(identifier: "en_US_POSIX"), minute)).tag(minute)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 72)
                .accessibilityLabel("Minute")
            }

            Picker("AM/PM", selection: isPMBinding) {
                Text("AM").tag(false)
                Text("PM").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 162)
            .accessibilityLabel("AM or PM")
        }
    }

    private var hourBinding: Binding<Int> {
        Binding(
            get: {
                let hour = calendar.component(.hour, from: draft) % 12
                return hour == 0 ? 12 : hour
            },
            set: { newHour in
                updateTime(hour12: newHour, minute: nil, isPM: nil)
            }
        )
    }

    private var minuteBinding: Binding<Int> {
        Binding(
            get: { calendar.component(.minute, from: draft) },
            set: { newMinute in
                updateTime(hour12: nil, minute: newMinute, isPM: nil)
            }
        )
    }

    private var isPMBinding: Binding<Bool> {
        Binding(
            get: { calendar.component(.hour, from: draft) >= 12 },
            set: { newValue in
                updateTime(hour12: nil, minute: nil, isPM: newValue)
            }
        )
    }

    /// Recomposes the draft's time-of-day from 12-hour components while keeping its date.
    private func updateTime(hour12: Int?, minute: Int?, isPM: Bool?) {
        let currentHour24 = calendar.component(.hour, from: draft)
        let currentHour12 = currentHour24 % 12 == 0 ? 12 : currentHour24 % 12
        let resolvedHour12 = hour12 ?? currentHour12
        let resolvedMinute = minute ?? calendar.component(.minute, from: draft)
        let resolvedIsPM = isPM ?? (currentHour24 >= 12)
        let hour24 = (resolvedHour12 % 12) + (resolvedIsPM ? 12 : 0)

        if let updated = calendar.date(
            bySettingHour: hour24,
            minute: resolvedMinute,
            second: 0,
            of: draft
        ) {
            draft = clampedDate(updated)
        }
    }

    /// Clamps a candidate end date so it never falls earlier than `minimumDate`.
    nonisolated static func clampedEndDate(_ candidate: Date, minimumDate: Date?) -> Date {
        guard let minimumDate else { return candidate }
        return max(candidate, minimumDate)
    }

    private func clampedDate(_ candidate: Date) -> Date {
        let lowerBound = minimumDate.map { isAllDay ? calendar.startOfDay(for: $0) : $0 }
        return Self.clampedEndDate(candidate, minimumDate: lowerBound)
    }

    private func setNow() {
        draft = clampedDate(Date())
    }
}

// MARK: - Spacious Custom Month Calendar Grid

private struct EventCalendarMonthGrid: View {
    @Binding var selection: Date
    let minimumDate: Date?
    let calendar: Calendar
    let accessibilityLabel: String

    @Environment(\.colorScheme) private var colorScheme
    @State private var displayedMonth: Date

    private let columns = Array(
        repeating: GridItem(.flexible(minimum: 34), spacing: 3),
        count: 7
    )

    init(
        selection: Binding<Date>,
        minimumDate: Date?,
        calendar: Calendar,
        accessibilityLabel: String
    ) {
        _selection = selection
        self.minimumDate = minimumDate
        self.calendar = calendar
        self.accessibilityLabel = accessibilityLabel
        _displayedMonth = State(
            initialValue: Self.startOfMonth(for: selection.wrappedValue, using: calendar)
        )
    }

    private var surfaceBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.025) : Color.white.opacity(0.035)
    }

    private var surfaceBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.14) : Color.white.opacity(0.11)
    }

    private var minimumDayStart: Date? {
        minimumDate.map { calendar.startOfDay(for: $0) }
    }

    private var displayedYear: Int {
        calendar.component(.year, from: displayedMonth)
    }

    private var displayedMonthNumber: Int {
        calendar.component(.month, from: displayedMonth)
    }

    private var monthSymbols: [String] {
        calendar.monthSymbols
    }

    private var yearRange: ClosedRange<Int> {
        let currentYear = calendar.component(.year, from: Date())
        let lower = min(currentYear - 5, displayedYear)
        let upper = max(currentYear + 15, displayedYear)
        return lower...upper
    }

    private var orderedWeekdaySymbols: [String] {
        let symbols = calendar.shortWeekdaySymbols
        guard !symbols.isEmpty else { return [] }
        let startIndex = max(0, (calendar.firstWeekday - 1) % symbols.count)
        return Array(symbols[startIndex...] + symbols[..<startIndex])
    }

    /// Always renders 6 full weeks (42 day cells) so the grid height never jumps between months.
    private var gridDays: [Date] {
        let monthStart = Self.startOfMonth(for: displayedMonth, using: calendar)
        let firstWeekdayOfMonth = calendar.component(.weekday, from: monthStart)
        let leadingDays = (firstWeekdayOfMonth - calendar.firstWeekday + 7) % 7

        return (0..<42).compactMap { offset in
            calendar.date(byAdding: .day, value: offset - leadingDays, to: monthStart)
        }
    }

    private var canNavigateToPreviousMonth: Bool {
        guard let minimumDayStart else { return true }
        let minimumMonth = Self.startOfMonth(for: minimumDayStart, using: calendar)
        return displayedMonth > minimumMonth
    }

    private var monthBinding: Binding<Int> {
        Binding(
            get: { displayedMonthNumber },
            set: { newMonth in
                setDisplayedMonth(year: displayedYear, month: newMonth)
            }
        )
    }

    private var yearBinding: Binding<Int> {
        Binding(
            get: { displayedYear },
            set: { newYear in
                setDisplayedMonth(year: newYear, month: displayedMonthNumber)
            }
        )
    }

    var body: some View {
        VStack(spacing: 8) {
            navigationRow
            weekdayHeaderRow
            dayGrid
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(surfaceBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
        .onChange(of: selection) { _, newValue in
            let targetMonth = Self.startOfMonth(for: newValue, using: calendar)
            if targetMonth != displayedMonth {
                displayedMonth = targetMonth
            }
        }
    }

    private var navigationRow: some View {
        HStack(spacing: 6) {
            Picker("Month", selection: monthBinding) {
                ForEach(1...max(1, monthSymbols.count), id: \.self) { month in
                    Text(monthSymbols[month - 1]).tag(month)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(minWidth: 96, idealWidth: 112, maxWidth: 128)
            .accessibilityLabel("Month")

            Picker("Year", selection: yearBinding) {
                ForEach(yearRange, id: \.self) { year in
                    Text(String(year)).tag(year)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 72)
            .accessibilityLabel("Year")

            Spacer(minLength: 2)

            HStack(spacing: 2) {
                CalendarNavButton(
                    systemImage: "chevron.left",
                    accessibilityLabel: "Previous month",
                    isDisabled: !canNavigateToPreviousMonth
                ) {
                    shiftMonth(by: -1)
                }

                CalendarNavButton(
                    systemImage: "chevron.right",
                    accessibilityLabel: "Next month",
                    isDisabled: false
                ) {
                    shiftMonth(by: 1)
                }
            }
        }
        .frame(height: 28)
    }

    private var weekdayHeaderRow: some View {
        LazyVGrid(columns: columns, spacing: 0) {
            ForEach(Array(orderedWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 16)
            }
        }
    }

    private var dayGrid: some View {
        let today = calendar.startOfDay(for: Date())

        return LazyVGrid(columns: columns, spacing: 2) {
            ForEach(gridDays, id: \.self) { day in
                let isSelected = calendar.isDate(day, inSameDayAs: selection)
                let isToday = calendar.isDate(day, inSameDayAs: today)
                let isInDisplayedMonth = calendar.isDate(
                    day,
                    equalTo: displayedMonth,
                    toGranularity: .month
                )
                let isDisabled = minimumDayStart.map { day < $0 } ?? false

                CalendarDayCell(
                    dayNumber: calendar.component(.day, from: day),
                    fullDateLabel: day.formatted(date: .complete, time: .omitted),
                    isSelected: isSelected,
                    isToday: isToday,
                    isInDisplayedMonth: isInDisplayedMonth,
                    isDisabled: isDisabled
                ) {
                    selectDay(day)
                }
            }
        }
    }

    private func setDisplayedMonth(year: Int, month: Int) {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        if let updated = calendar.date(from: components) {
            displayedMonth = Self.startOfMonth(for: updated, using: calendar)
        }
    }

    private func shiftMonth(by delta: Int) {
        if let shifted = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = Self.startOfMonth(for: shifted, using: calendar)
        }
    }

    /// Selects a calendar day while preserving the currently selected hour and minute.
    private func selectDay(_ day: Date) {
        let timeComponents = calendar.dateComponents([.hour, .minute], from: selection)
        var targetComponents = calendar.dateComponents([.year, .month, .day], from: day)
        targetComponents.hour = timeComponents.hour ?? 0
        targetComponents.minute = timeComponents.minute ?? 0
        targetComponents.second = 0

        if let updated = calendar.date(from: targetComponents) {
            selection = updated
        } else if let fallback = calendar.date(
            bySettingHour: timeComponents.hour ?? 0,
            minute: timeComponents.minute ?? 0,
            second: 0,
            of: day
        ) {
            selection = fallback
        }

        if !calendar.isDate(day, equalTo: displayedMonth, toGranularity: .month) {
            displayedMonth = Self.startOfMonth(for: day, using: calendar)
        }
    }

    private static func startOfMonth(for date: Date, using calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        let firstOfMonth = calendar.date(from: components) ?? date
        return calendar.startOfDay(for: firstOfMonth)
    }
}

// MARK: - Calendar Subcomponents

private struct CalendarNavButton: View {
    let systemImage: String
    let accessibilityLabel: String
    let isDisabled: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var hoverBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.08) : Color.white.opacity(0.12)
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isDisabled ? .tertiary : .primary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered && !isDisabled ? hoverBackground : .clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct CalendarDayCell: View {
    let dayNumber: Int
    let fullDateLabel: String
    let isSelected: Bool
    let isToday: Bool
    let isInDisplayedMonth: Bool
    let isDisabled: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var hoverFill: Color {
        colorScheme == .light ? Color.black.opacity(0.075) : Color.white.opacity(0.12)
    }

    private var todaySubtleFill: Color {
        colorScheme == .light ? Color.accentColor.opacity(0.07) : Color.accentColor.opacity(0.14)
    }

    private var backgroundColor: Color {
        if isSelected {
            return Color.accentColor
        }
        if isDisabled {
            return .clear
        }
        if isHovered {
            return hoverFill
        }
        if isToday {
            return todaySubtleFill
        }
        return .clear
    }

    private var foregroundColor: Color {
        if isSelected {
            return .white
        }
        if isDisabled {
            return .secondary.opacity(0.32)
        }
        if isToday {
            return isInDisplayedMonth ? Color.accentColor : Color.accentColor.opacity(0.65)
        }
        if isInDisplayedMonth {
            return .primary
        }
        return .secondary.opacity(colorScheme == .light ? 0.55 : 0.45)
    }

    var body: some View {
        Button(action: action) {
            Text("\(dayNumber)")
                .font(.system(size: 13.5, weight: isSelected || isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(foregroundColor)
                .frame(minWidth: 34, maxWidth: .infinity, minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(backgroundColor)
                )
                .overlay {
                    if isToday && !isSelected && !isDisabled {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 1)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel(fullDateLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
