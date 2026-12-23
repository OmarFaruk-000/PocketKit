//
//  MenuBarQuickAccessView.swift
//  PocketKit
//

import SwiftUI
import AppKit

enum QuickAccessTab: String, CaseIterable, Identifiable {
    case convert = "Convert"
    case qr = "QR Code"
    case dev = "Dev Tools"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .convert: return "arrow.left.arrow.right"
        case .qr: return "qrcode"
        case .dev: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var toolSection: ToolSection {
        switch self {
        case .convert: return .unitConverter
        case .qr: return .qrCode
        case .dev: return .textTools
        }
    }
}

enum QuickDevMode: String, CaseIterable, Identifiable {
    case json = "JSON"
    case base64 = "Base64"
    case url = "URL"

    var id: String { rawValue }
}

struct MenuBarQuickAccessView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: QuickAccessTab = .convert
    @State private var copyFeedbackText: String?
    @State private var copyFeedbackTask: Task<Void, Never>?

    // MARK: - Quick Convert State
    @State private var convertCategory: ConversionCategory = .length
    @State private var digitalStorageMode: DigitalStorageMode = .siDecimal
    @State private var fromUnitIndex: Int = 4 // Meters
    @State private var toUnitIndex: Int = 7   // Feet
    @State private var fromValueText: String = "1"
    @State private var pinnedPairs: [PinnedConversionPair] = []
    @State private var preferredDecimalPrecision: Int = 2
    @State private var preferredTypographyBasePx: Double = 16.0

    // MARK: - Quick QR State
    @State private var qrInputText: String = "https://apple.com"
    @State private var qrImage: NSImage?
    @State private var qrErrorMessage: String?
    @State private var qrGenerationCounter: UInt64 = 0
    @State private var qrRenderTask: Task<Void, Never>?

    // MARK: - Quick Dev State
    @State private var devMode: QuickDevMode = .json
    @State private var devInputText: String = "{\"app\":\"PocketKit\",\"offline\":true}"
    @State private var devOutputText: String = ""
    @State private var devErrorMessage: String?
    @State private var devGenerationCounter: UInt64 = 0

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Picker("Quick Tool", selection: $selectedTab) {
                ForEach(QuickAccessTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.icon)
                        .tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider()

            Group {
                switch selectedTab {
                case .convert:
                    quickConvertView
                case .qr:
                    quickQRView
                case .dev:
                    quickDevView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(14)

            Divider()

            footerBar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 364, height: 468)
        .onAppear {
            reloadPinnedPairs()
            reloadConverterPreferences()
            regenerateQRCode()
        }
        .onDisappear {
            qrRenderTask?.cancel()
            qrRenderTask = nil
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .convert {
                reloadPinnedPairs()
                reloadConverterPreferences()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: HistoryStorageService.favoritesDidChangeNotification)
        ) { notification in
            guard notification.userInfo?[HistoryStorageService.storePathUserInfoKey] as? String
                    == HistoryStorageService.shared.baseDirectoryURL.path else {
                return
            }
            reloadPinnedPairs()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: HistoryStorageService.preferencesDidChangeNotification)
        ) { notification in
            guard notification.userInfo?[HistoryStorageService.storePathUserInfoKey] as? String
                    == HistoryStorageService.shared.baseDirectoryURL.path else {
                return
            }
            reloadConverterPreferences()
        }
    }

    // MARK: - Header & Footer

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentColor, .accentColor.opacity(0.8)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 26)

                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text("PocketKit")
                    .font(.system(size: 13, weight: .semibold))
                Text("Quick Access • Offline")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let feedback = copyFeedbackText {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                    Text(feedback)
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.green.opacity(0.12), in: Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                openFullWindow()
            } label: {
                Label("Open Full Window", systemImage: "macwindow")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Quit PocketKit")
            .accessibilityLabel("Quit PocketKit")
        }
    }

    // MARK: - Mode 1: Quick Convert

    private struct QuickConvertResolution {
        let category: ConversionCategory
        let storageMode: DigitalStorageMode
        let inputValue: Double
        let fromUnit: NamedDimension
        let toUnit: NamedDimension
        let convertedValue: Double
        let smartQueryMatch: UnitQueryMatch?
    }

    private var currentUnits: [NamedDimension] {
        convertCategory.crossStandardUnits(primaryMode: digitalStorageMode)
    }

    private var safeFromUnit: NamedDimension {
        guard !currentUnits.isEmpty else {
            return NamedDimension(name: "Unit", symbol: "", baseValue: 1.0)
        }
        let clampedIndex = min(max(fromUnitIndex, 0), currentUnits.count - 1)
        return currentUnits[clampedIndex]
    }

    private var safeToUnit: NamedDimension {
        guard !currentUnits.isEmpty else {
            return NamedDimension(name: "Unit", symbol: "", baseValue: 1.0)
        }
        let clampedIndex = min(max(toUnitIndex, 0), currentUnits.count - 1)
        return currentUnits[clampedIndex]
    }

    private var categoryPickerBinding: Binding<ConversionCategory> {
        Binding(
            get: { convertCategory },
            set: { newCategory in
                guard newCategory != convertCategory else { return }
                if convertCategory == .length && newCategory != .length {
                    let trimmed = fromValueText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let normalized = Self.normalizeFeetInchesQuotes(trimmed)
                    if let feetValue = UnitExpressionParser.parseFeetAndInches(normalized),
                       feetValue.isFinite {
                        fromValueText = formatEditableNumericValue(feetValue)
                    }
                }
                convertCategory = newCategory
                let units = newCategory.crossStandardUnits(primaryMode: digitalStorageMode)
                fromUnitIndex = 0
                toUnitIndex = units.count > 1 ? 1 : 0
            }
        )
    }

    private var storageModePickerBinding: Binding<DigitalStorageMode> {
        Binding(
            get: { digitalStorageMode },
            set: { newMode in
                guard newMode != digitalStorageMode else { return }
                let previousFromID = safeFromUnit.id
                let previousToID = safeToUnit.id
                digitalStorageMode = newMode
                let units = convertCategory.crossStandardUnits(primaryMode: newMode)
                if !units.isEmpty {
                    fromUnitIndex = units.firstIndex(where: { $0.id == previousFromID }) ?? 0
                    let fallbackTo = units.count > 1 ? 1 : 0
                    toUnitIndex = units.firstIndex(where: { $0.id == previousToID }) ?? fallbackTo
                }
            }
        )
    }

    private var fromUnitPickerBinding: Binding<Int> {
        Binding(
            get: { fromUnitIndex },
            set: { newIndex in
                guard newIndex != fromUnitIndex else { return }
                let units = currentUnits
                let wasLengthFeet = (convertCategory == .length && safeFromUnit.symbol == "ft")
                let nextIsFeet = units.indices.contains(newIndex) && units[newIndex].symbol == "ft"
                if wasLengthFeet && !nextIsFeet {
                    let trimmed = fromValueText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let normalized = Self.normalizeFeetInchesQuotes(trimmed)
                    if let feetValue = UnitExpressionParser.parseFeetAndInches(normalized),
                       feetValue.isFinite {
                        fromValueText = formatEditableNumericValue(feetValue)
                    }
                }
                fromUnitIndex = newIndex
            }
        )
    }

    private var smartQueryMatch: UnitQueryMatch? {
        UnitQueryParser.shared.parse(
            fromValueText,
            preferredStorageMode: digitalStorageMode,
            typographyBasePx: preferredTypographyBasePx
        )
    }

    private var parsedFallbackInputValue: Double? {
        let trimmed = fromValueText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if convertCategory == .length && safeFromUnit.symbol == "ft" {
            let normalized = Self.normalizeFeetInchesQuotes(trimmed)
            if let feetValue = UnitExpressionParser.parseFeetAndInches(normalized),
               feetValue.isFinite {
                return feetValue
            }
        }

        if let evaluated = UnitExpressionParser.parseValue(trimmed),
           evaluated.isFinite {
            return evaluated
        }

        return nil
    }

    private var activeConversionResolution: QuickConvertResolution? {
        if let match = smartQueryMatch {
            if let targetUnit = match.toUnit,
               let converted = match.convertedValue,
               converted.isFinite {
                return QuickConvertResolution(
                    category: match.category,
                    storageMode: match.storageMode,
                    inputValue: match.value,
                    fromUnit: match.fromUnit,
                    toUnit: targetUnit,
                    convertedValue: converted,
                    smartQueryMatch: match
                )
            }

            if match.toUnit == nil {
                let isAlreadyActiveFeetInchesInput =
                    match.category == convertCategory
                    && match.fromUnit.id == safeFromUnit.id
                    && match.rawValueExpression.trimmingCharacters(in: .whitespacesAndNewlines)
                        == fromValueText.trimmingCharacters(in: .whitespacesAndNewlines)

                if !isAlreadyActiveFeetInchesInput {
                    let targetUnits = match.category.crossStandardUnits(primaryMode: match.storageMode)
                    let resolvedTarget: NamedDimension
                    if match.category == convertCategory,
                       safeToUnit.id != match.fromUnit.id,
                       targetUnits.contains(where: { $0.id == safeToUnit.id }) {
                        resolvedTarget = safeToUnit
                    } else {
                        resolvedTarget = targetUnits.first(where: { $0.id != match.fromUnit.id }) ?? match.fromUnit
                    }

                    let converted = UnitConversionService.shared.convert(
                        value: match.value,
                        from: match.fromUnit,
                        to: resolvedTarget,
                        typographyBasePx: preferredTypographyBasePx
                    )
                    if converted.isFinite {
                        return QuickConvertResolution(
                            category: match.category,
                            storageMode: match.storageMode,
                            inputValue: match.value,
                            fromUnit: match.fromUnit,
                            toUnit: resolvedTarget,
                            convertedValue: converted,
                            smartQueryMatch: match
                        )
                    }
                }
            }
        }

        guard let inputValue = parsedFallbackInputValue else {
            return nil
        }

        let result = UnitConversionService.shared.convert(
            value: inputValue,
            from: safeFromUnit,
            to: safeToUnit,
            typographyBasePx: preferredTypographyBasePx
        )
        guard result.isFinite else {
            return nil
        }

        return QuickConvertResolution(
            category: convertCategory,
            storageMode: digitalStorageMode,
            inputValue: inputValue,
            fromUnit: safeFromUnit,
            toUnit: safeToUnit,
            convertedValue: result,
            smartQueryMatch: nil
        )
    }

    private var activeFullSmartQueryMatch: UnitQueryMatch? {
        activeConversionResolution?.smartQueryMatch
    }

    private var activeTargetSymbol: String {
        activeConversionResolution?.toUnit.symbol ?? safeToUnit.symbol
    }

    private var convertedNumericResult: Double? {
        activeConversionResolution?.convertedValue
    }

    private var formattedConversionResult: String {
        guard let result = convertedNumericResult else { return "—" }
        return formatNumericValue(result)
    }

    private var activeCompoundReadout: CompoundMeasurement? {
        guard let resolved = activeConversionResolution else {
            return nil
        }
        return UnitFormulaAndCompoundService.shared.compoundReadout(
            value: resolved.convertedValue,
            unit: resolved.toUnit,
            category: resolved.category
        )
    }

    private var isTemperatureBelowAbsoluteZero: Bool {
        guard let resolved = activeConversionResolution else {
            return false
        }
        return UnitConversionService.shared.isBelowAbsoluteZero(
            value: resolved.inputValue,
            unit: resolved.fromUnit
        )
    }

    private var quickConvertView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !pinnedPairs.isEmpty {
                quickConvertPinnedStrip
            }

            quickConvertCategoryRow
            quickConvertInputSection
            quickConvertResultCard

            Spacer(minLength: 0)

            quickConvertActionRow
        }
    }

    @ViewBuilder
    private var quickConvertCategoryRow: some View {
        HStack {
            Text("Category")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            Picker("Category", selection: categoryPickerBinding) {
                ForEach(ConversionCategory.allCases) { category in
                    Text(category.rawValue).tag(category)
                }
            }
            .labelsHidden()
            .frame(width: 176)
        }

        if convertCategory == .digitalStorage {
            HStack(spacing: 8) {
                Text("Standard")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Storage Standard", selection: storageModePickerBinding) {
                    ForEach(DigitalStorageMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 176)
            }
        }
    }

    private var quickConvertPinnedStrip: some View {
        let displayedPairs = Array(pinnedPairs.prefix(6))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(displayedPairs) { pair in
                    pinnedPairChip(pair)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private func pinnedPairChip(_ pair: PinnedConversionPair) -> some View {
        let isActive = isPinnedPairActive(pair)
        let label = "\(pair.fromSymbol) ⇄ \(pair.toSymbol)"
        let helpText = "\(pair.fromUnitName) ⇄ \(pair.toUnitName)"
        let accessibilityText = "\(pair.fromUnitName) to \(pair.toUnitName)"

        return Button {
            applyPinnedPair(pair)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.orange)
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background {
                if isActive {
                    Capsule()
                        .fill(Color.accentColor.opacity(0.14))
                } else {
                    Capsule()
                        .fill(AdaptiveCardBackground())
                }
            }
            .overlay {
                if isActive {
                    Capsule()
                        .stroke(Color.accentColor.opacity(0.45), lineWidth: 1)
                } else {
                    Capsule()
                        .stroke(AdaptiveBorderColor(), lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(accessibilityText)
    }

    private var quickConvertInputSection: some View {
        let indexedUnits = Array(currentUnits.enumerated())

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("Value, math, or e.g. 180 cm to ft", text: $fromValueText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .onSubmit {
                        applySmartQueryIfMatched()
                    }

                if !fromValueText.isEmpty {
                    Button {
                        fromValueText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear Input")
                    .accessibilityLabel("Clear Input")
                }

                Button {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        fromValueText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .help("Paste value from Clipboard")
                .accessibilityLabel("Paste value from Clipboard")
            }

            HStack(spacing: 8) {
                Picker("From", selection: fromUnitPickerBinding) {
                    quickConvertUnitPickerOptions(indexedUnits: indexedUnits)
                }
                .labelsHidden()

                Button {
                    if convertCategory == .length && safeFromUnit.symbol == "ft" && safeToUnit.symbol != "ft" {
                        let trimmed = fromValueText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let normalized = Self.normalizeFeetInchesQuotes(trimmed)
                        if let feetValue = UnitExpressionParser.parseFeetAndInches(normalized),
                           feetValue.isFinite {
                            fromValueText = formatEditableNumericValue(feetValue)
                        }
                    }
                    let previousFrom = fromUnitIndex
                    fromUnitIndex = toUnitIndex
                    toUnitIndex = previousFrom
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .disabled(fromUnitIndex == toUnitIndex)
                .help("Swap Units")
                .accessibilityLabel("Swap Units")

                Picker("To", selection: $toUnitIndex) {
                    quickConvertUnitPickerOptions(indexedUnits: indexedUnits)
                }
                .labelsHidden()
            }
        }
    }

    @ViewBuilder
    private func quickConvertUnitPickerOptions(
        indexedUnits: [(offset: Int, element: NamedDimension)]
    ) -> some View {
        if convertCategory == .digitalStorage, indexedUnits.count > 7 {
            let primaryTitle = digitalStorageMode.rawValue
            let alternateTitle = (digitalStorageMode == .siDecimal
                ? DigitalStorageMode.binaryIEC
                : DigitalStorageMode.siDecimal).rawValue

            Section(primaryTitle) {
                ForEach(0..<7, id: \.self) { index in
                    Text(indexedUnits[index].element.name).tag(index)
                }
            }

            Section(alternateTitle) {
                ForEach(7..<indexedUnits.count, id: \.self) { index in
                    Text(indexedUnits[index].element.name).tag(index)
                }
            }
        } else {
            ForEach(indexedUnits, id: \.offset) { index, unit in
                Text(unit.name).tag(index)
            }
        }
    }

    private var quickConvertResultHeader: some View {
        let activeBadgeMatch = activeConversionResolution?.smartQueryMatch
        let badgeText = activeBadgeMatch.map { "Smart Query • \($0.category.rawValue)" }
        let applyHelpText: String = {
            guard let match = activeBadgeMatch else { return "" }
            return match.toUnit == nil
                ? "Jump pickers to \(match.fromUnit.name)"
                : "Apply smart query to pickers"
        }()

        return HStack(spacing: 6) {
            Text("Result")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            if let match = activeBadgeMatch, let badgeText {
                Text(badgeText)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button("Apply") {
                    applySmartQuery(match)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help(applyHelpText)
            } else {
                Spacer()
            }
        }
    }

    private var quickConvertResultCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            quickConvertResultHeader

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formattedConversionResult)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .textSelection(.enabled)

                Text(activeTargetSymbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()
            }

            if let compound = activeCompoundReadout {
                HStack(spacing: 5) {
                    Text(compound.label)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Text(compound.formatted)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
            }

            if isTemperatureBelowAbsoluteZero {
                Label("Below absolute zero", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AdaptiveCardBackground(), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AdaptiveBorderColor(), lineWidth: 1)
        )
    }

    private var quickConvertActionRow: some View {
        let isDisabled = (convertedNumericResult == nil)

        return HStack(spacing: 8) {
            Button {
                let copyValue = "\(formattedConversionResult) \(activeTargetSymbol)"
                PasteboardHelper.copy(text: copyValue)
                showCopyFeedback("Copied!")
            } label: {
                Label("Copy Result", systemImage: "doc.on.doc")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isDisabled)

            Button {
                saveCurrentConversionToHistory()
            } label: {
                Label("Save", systemImage: "bookmark")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isDisabled)
        }
    }

    private func reloadPinnedPairs() {
        pinnedPairs = HistoryStorageService.shared.loadFavorites()
    }

    private func reloadConverterPreferences() {
        let prefs = HistoryStorageService.shared.loadPreferences()
        preferredDecimalPrecision = max(0, prefs.decimalPrecision)
        preferredTypographyBasePx = prefs.typographyBasePx.isFinite
            ? max(1.0, prefs.typographyBasePx)
            : 16.0
    }

    private func isPinnedPairActive(_ pair: PinnedConversionPair) -> Bool {
        guard activeFullSmartQueryMatch == nil,
              pair.categoryRawValue == convertCategory.rawValue,
              pair.fromUnitID == safeFromUnit.id,
              pair.toUnitID == safeToUnit.id else {
            return false
        }
        if convertCategory == .digitalStorage {
            return pair.storageModeRawValue == digitalStorageMode.rawValue
        }
        return true
    }

    private func applyPinnedPair(_ pair: PinnedConversionPair) {
        guard let category = ConversionCategory(rawValue: pair.categoryRawValue) else {
            return
        }

        let resolvedStorageMode: DigitalStorageMode
        if category == .digitalStorage {
            resolvedStorageMode = DigitalStorageMode(rawValue: pair.storageModeRawValue) ?? digitalStorageMode
        } else {
            resolvedStorageMode = digitalStorageMode
        }

        let units = category.crossStandardUnits(primaryMode: resolvedStorageMode)
        guard !units.isEmpty else { return }

        let resolvedFromIndex =
            units.firstIndex(where: { $0.id == pair.fromUnitID })
            ?? category.unitIndex(
                matchingStoredName: pair.fromUnitName,
                mode: resolvedStorageMode,
                includeCrossStandard: true
            )
            ?? 0

        let fallbackToIndex = resolvedFromIndex == 0 ? (units.count > 1 ? 1 : 0) : 0
        let resolvedToIndex =
            units.firstIndex(where: { $0.id == pair.toUnitID })
            ?? category.unitIndex(
                matchingStoredName: pair.toUnitName,
                mode: resolvedStorageMode,
                includeCrossStandard: true
            )
            ?? fallbackToIndex

        let clampedFrom = min(max(resolvedFromIndex, 0), units.count - 1)
        let clampedTo = min(max(resolvedToIndex, 0), units.count - 1)

        let existingSmartMatch = smartQueryMatch

        convertCategory = category
        if category == .digitalStorage {
            digitalStorageMode = resolvedStorageMode
        }
        fromUnitIndex = clampedFrom
        toUnitIndex = clampedTo

        // Replace an active natural query with its numeric portion so the selected pinned pair takes effect immediately.
        if let match = existingSmartMatch {
            let trimmedRaw = match.rawValueExpression.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedRaw.isEmpty,
               (UnitExpressionParser.parseValue(trimmedRaw) != nil
                || (category == .length && units[clampedFrom].symbol == "ft")) {
                fromValueText = trimmedRaw
            } else {
                fromValueText = formatEditableNumericValue(match.value)
            }
        }
    }

    private func applySmartQueryIfMatched() {
        guard let match = smartQueryMatch else { return }
        applySmartQuery(match)
    }

    private func applySmartQuery(_ match: UnitQueryMatch) {
        let targetCategory = match.category
        let targetStorageMode = (targetCategory == .digitalStorage) ? match.storageMode : digitalStorageMode
        let targetUnits = targetCategory.crossStandardUnits(primaryMode: targetStorageMode)
        guard !targetUnits.isEmpty else { return }

        let resolvedFromIndex =
            targetUnits.firstIndex(where: { $0.id == match.fromUnit.id })
            ?? targetCategory.unitIndex(
                matchingStoredName: match.fromUnit.name,
                mode: targetStorageMode,
                includeCrossStandard: true
            )
            ?? 0

        let resolvedToIndex: Int
        if let toUnit = match.toUnit,
           let matchedToIndex = targetUnits.firstIndex(where: { $0.id == toUnit.id })
            ?? targetCategory.unitIndex(
                matchingStoredName: toUnit.name,
                mode: targetStorageMode,
                includeCrossStandard: true
            ) {
            resolvedToIndex = matchedToIndex
        } else if targetCategory == convertCategory,
                  let preservedTargetIndex = targetUnits.firstIndex(where: { $0.id == safeToUnit.id }),
                  preservedTargetIndex != resolvedFromIndex {
            resolvedToIndex = preservedTargetIndex
        } else {
            resolvedToIndex = resolvedFromIndex == 0 ? (targetUnits.count > 1 ? 1 : 0) : 0
        }

        convertCategory = targetCategory
        if targetCategory == .digitalStorage {
            digitalStorageMode = targetStorageMode
        }
        fromUnitIndex = min(max(resolvedFromIndex, 0), targetUnits.count - 1)
        toUnitIndex = min(max(resolvedToIndex, 0), targetUnits.count - 1)

        let trimmedRaw = match.rawValueExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedRaw.isEmpty {
            if targetCategory == .length && targetUnits[fromUnitIndex].symbol == "ft",
               trimmedRaw.contains(where: \.isLetter),
               let canonicalQuote = UnitExpressionParser.canonicalFeetAndInchesQuoteString(trimmedRaw) {
                fromValueText = canonicalQuote
            } else {
                fromValueText = trimmedRaw
            }
        } else {
            fromValueText = formatEditableNumericValue(match.value)
        }
    }

    private func saveCurrentConversionToHistory() {
        guard let resolved = activeConversionResolution else { return }

        let rawEnteredFrom: String
        if let match = resolved.smartQueryMatch {
            rawEnteredFrom = match.rawValueExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            rawEnteredFrom = fromValueText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let normalizedEnteredFrom: String
        if resolved.category == .length && resolved.fromUnit.symbol == "ft",
           rawEnteredFrom.contains(where: \.isLetter),
           let canonicalQuote = UnitExpressionParser.canonicalFeetAndInchesQuoteString(rawEnteredFrom) {
            normalizedEnteredFrom = canonicalQuote
        } else {
            normalizedEnteredFrom = rawEnteredFrom
        }
        let formattedFrom = (!normalizedEnteredFrom.isEmpty && resolved.inputValue.isFinite)
            ? normalizedEnteredFrom
            : formatNumericValue(resolved.inputValue)
        let formattedTo = formatNumericValue(resolved.convertedValue)
        let newRecord = ConversionRecord(
            category: resolved.category.rawValue,
            fromValue: formattedFrom,
            fromUnit: resolved.fromUnit.name,
            toValue: formattedTo,
            toUnit: resolved.toUnit.name,
            timestamp: Date(),
            fromUnitID: resolved.fromUnit.id,
            toUnitID: resolved.toUnit.id,
            storageModeRawValue: resolved.category == .digitalStorage ? resolved.storageMode.rawValue : nil
        )

        let result = HistoryStorageService.shared.appendHistoryRecord(newRecord)
        showCopyFeedback(result.didInsert ? "Saved!" : "Already saved!")
    }

    private func formatNumericValue(_ rawValue: Double) -> String {
        UnitConversionService.shared.formatValue(rawValue, decimalPrecision: preferredDecimalPrecision)
    }

    private func formatEditableNumericValue(_ rawValue: Double) -> String {
        guard rawValue.isFinite else { return "" }

        let cleaned = UnitConversionService.shared.cleanFloatingPointNoise(rawValue)
        let value = (cleaned == 0.0) ? 0.0 : cleaned
        let posixLocale = Locale(identifier: "en_US_POSIX")

        if abs(value) >= 1e12 || (abs(value) > 0 && abs(value) < 1e-6) {
            let raw = String(format: "%.8e", locale: posixLocale, value).lowercased()
            guard let eIndex = raw.firstIndex(of: "e") else { return raw }
            var mantissa = String(raw[..<eIndex])
            let exponent = raw[raw.index(after: eIndex)...]
            if mantissa.contains(".") {
                while mantissa.hasSuffix("0") {
                    mantissa.removeLast()
                }
                if mantissa.hasSuffix(".") {
                    mantissa.removeLast()
                }
            }
            return "\(mantissa)e\(exponent)"
        }

        let formatter = NumberFormatter()
        formatter.locale = posixLocale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.decimalSeparator = "."
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 8

        let formatted = formatter.string(from: NSNumber(value: value)) ?? String(value)
        if formatted.hasSuffix(".0") {
            return String(formatted.dropLast(2))
        }
        return formatted
    }

    private static func normalizeFeetInchesQuotes(_ input: String) -> String {
        input
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "′", with: "'")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "″", with: "\"")
    }

    // MARK: - Mode 2: Quick QR

    private var quickQRView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                TextField("Enter URL or text...", text: $qrInputText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onChange(of: qrInputText) { _, _ in
                        regenerateQRCode()
                    }

                if !qrInputText.isEmpty {
                    Button {
                        qrInputText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear Input")
                    .accessibilityLabel("Clear Input")
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AdaptiveCardBackground())
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AdaptiveBorderColor(), lineWidth: 1)
                    )

                if let image = qrImage {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(12)
                } else if let error = qrErrorMessage {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 20))
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("Enter text or paste from clipboard")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 8) {
                Button {
                    if let string = NSPasteboard.general.string(forType: .string) {
                        qrInputText = string
                    }
                } label: {
                    Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    guard let image = qrImage else { return }
                    PasteboardHelper.copy(image: image)
                    showCopyFeedback("Copied QR!")
                } label: {
                    Label("Copy QR Image", systemImage: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(qrImage == nil)
            }
        }
    }

    // MARK: - Mode 3: Quick Dev

    private var quickDevView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Picker("Dev Tool", selection: $devMode) {
                    ForEach(QuickDevMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: devMode) { _, _ in
                    devErrorMessage = nil
                    devOutputText = ""
                }

                Button {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        devInputText = text
                        devErrorMessage = nil
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .help("Paste from Clipboard")
                .accessibilityLabel("Paste from Clipboard")

                Button {
                    devGenerationCounter += 1
                    devInputText = ""
                    devOutputText = ""
                    devErrorMessage = nil
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .help("Clear")
                .accessibilityLabel("Clear")
            }

            TextEditor(text: $devInputText)
                .font(.system(size: 11, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 82)
                .background(AdaptiveCardBackground(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(AdaptiveBorderColor(), lineWidth: 1)
                )

            HStack(spacing: 8) {
                switch devMode {
                case .json:
                    Button {
                        runQuickJSON(minify: false)
                    } label: {
                        Label("Format", systemImage: "wand.and.rays")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        runQuickJSON(minify: true)
                    } label: {
                        Label("Minify", systemImage: "scissors")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                case .base64:
                    Button {
                        runQuickBase64(decode: false)
                    } label: {
                        Label("Encode", systemImage: "lock.doc")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        runQuickBase64(decode: true)
                    } label: {
                        Label("Decode", systemImage: "lock.open.doc")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                case .url:
                    Button {
                        runQuickURL(decode: false)
                    } label: {
                        Label("Encode", systemImage: "link")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        runQuickURL(decode: true)
                    } label: {
                        Label("Decode", systemImage: "link.badge.plus")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }

            ScrollView {
                if let error = devErrorMessage {
                    Text(error)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                } else if devOutputText.isEmpty {
                    Text("Output will appear here")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(devOutputText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AdaptiveCardBackground(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AdaptiveBorderColor(), lineWidth: 1)
            )

            Button {
                PasteboardHelper.copy(text: devOutputText)
                showCopyFeedback("Copied!")
            } label: {
                Label("Copy Output", systemImage: "doc.on.doc")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(devOutputText.isEmpty)
        }
    }

    // MARK: - Actions

    private func regenerateQRCode() {
        qrRenderTask?.cancel()
        qrRenderTask = nil

        qrGenerationCounter += 1
        let currentGeneration = qrGenerationCounter

        let trimmed = qrInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            qrImage = nil
            qrErrorMessage = nil
            return
        }

        let capacity = QRCodeService.byteCapacity(for: .medium, hasLogo: false)
        guard qrInputText.utf8.count <= capacity else {
            qrImage = nil
            qrErrorMessage = "Input exceeds QR capacity (\(capacity) bytes)"
            return
        }

        guard let job = QRCodeService.shared.prepareRenderJob(
            payload: qrInputText,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            logo: nil
        ) else {
            qrImage = nil
            qrErrorMessage = "Unable to generate QR code for current input"
            return
        }

        qrErrorMessage = nil

        qrRenderTask = Task { @MainActor in
            let workerTask = Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard !Task.isCancelled else { return nil }
                let matrix = QRCodeService.extractPDFQRMatrix(
                    payload: job.payload,
                    correctionLevel: job.correctionLevel,
                    hasCenterMark: job.centerMark != nil,
                    autoBoostErrorCorrection: job.autoBoostErrorCorrection
                )
                guard !Task.isCancelled, !matrix.isEmpty else { return nil }
                return QRCodeService.renderCGImageCore(
                    matrix: matrix,
                    foregroundRGBA: job.foregroundRGBA,
                    backgroundRGBA: job.backgroundRGBA,
                    gradientEndRGBA: job.gradientEndRGBA,
                    captionRGBA: job.captionRGBA,
                    pixelDimension: job.pixelDimension,
                    margin: job.margin,
                    centerMark: job.centerMark,
                    caption: job.caption,
                    style: job.style,
                    geometry: job.geometry
                )
            }

            let cgImage = await withTaskCancellationHandler {
                await workerTask.value
            } onCancel: {
                workerTask.cancel()
            }

            guard !Task.isCancelled, qrGenerationCounter == currentGeneration else { return }

            if let cgImage {
                qrImage = NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: cgImage.width, height: cgImage.height)
                )
                qrErrorMessage = nil
            } else {
                qrImage = nil
                qrErrorMessage = "Unable to generate QR code for current input"
            }
        }
    }

    private func runQuickJSON(minify: Bool) {
        devGenerationCounter += 1
        let generation = devGenerationCounter
        let input = devInputText

        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            devOutputText = ""
            devErrorMessage = "Enter JSON input first."
            return
        }

        let service = DeveloperToolService.shared
        Task.detached(priority: .userInitiated) {
            do {
                let output = minify ? try service.minifyJSON(input) : try service.formatJSON(input)
                await MainActor.run {
                    guard devGenerationCounter == generation else { return }
                    devOutputText = output
                    devErrorMessage = nil
                }
            } catch {
                await MainActor.run {
                    guard devGenerationCounter == generation else { return }
                    devOutputText = ""
                    devErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func runQuickBase64(decode: Bool) {
        let input = devInputText
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            devOutputText = ""
            devErrorMessage = "Enter text input first."
            return
        }

        if decode {
            if let decoded = DeveloperToolService.shared.decodeBase64(input) {
                devOutputText = decoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Invalid Base64 string."
            }
        } else {
            if let encoded = DeveloperToolService.shared.encodeBase64(input) {
                devOutputText = encoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Unable to encode input as Base64."
            }
        }
    }

    private func runQuickURL(decode: Bool) {
        let input = devInputText
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            devOutputText = ""
            devErrorMessage = "Enter URL or text input first."
            return
        }

        if decode {
            if let decoded = DeveloperToolService.shared.urlDecode(input) {
                devOutputText = decoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Invalid percent-encoded URL string."
            }
        } else {
            if let encoded = DeveloperToolService.shared.urlEncode(input, mode: .full) {
                devOutputText = encoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Unable to URL-encode input."
            }
        }
    }

    private func showCopyFeedback(_ message: String) {
        copyFeedbackTask?.cancel()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            copyFeedbackText = message
        }
        copyFeedbackTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    copyFeedbackText = nil
                }
            }
        }
    }

    private func openFullWindow() {
        let targetTool = selectedTab.toolSection
        NSApp.activate(ignoringOtherApps: true)

        let existingMainWindow = NSApp.windows.first { window in
            !(window is NSPanel) &&
            window.canBecomeMain &&
            (window.isVisible || window.isMiniaturized)
        }

        if let existingMainWindow {
            if existingMainWindow.isMiniaturized {
                existingMainWindow.deminiaturize(nil)
            }
            existingMainWindow.makeKeyAndOrderFront(nil)
            NotificationCenter.default.post(
                name: Notification.Name("NavigateToTool"),
                object: nil,
                userInfo: ["tool": targetTool]
            )
        } else {
            openWindow(id: "main")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                NotificationCenter.default.post(
                    name: Notification.Name("NavigateToTool"),
                    object: nil,
                    userInfo: ["tool": targetTool]
                )
            }
        }

        dismiss()
    }
}

#Preview {
    MenuBarQuickAccessView()
}
