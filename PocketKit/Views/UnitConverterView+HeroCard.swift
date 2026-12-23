//
//  UnitConverterView+HeroCard.swift
//  PocketKit
//

import AppKit
import SwiftUI

struct UnitConverterHeroCard: View {
    @Bindable var viewModel: UnitConverterViewModel
    let onCopyValue: (String, String) -> Void
    let onSaveToHistory: () -> Void
    let onTogglePin: () -> Void
    let onInvalidInput: () -> Void
    var onSwapUnits: (() -> Void)? = nil

    @State private var fromText: String = ""
    @State private var lastValidFromText: String = ""
    @State private var toText: String = ""
    @State private var lastValidToText: String = ""
    @State private var isSwapHovered: Bool = false

    private static let standardTypographyBases: [Double] = [12, 14, 16, 18, 20, 24]

    private var fromAllowsFeetInches: Bool {
        viewModel.selectedCategory == .length && viewModel.fromUnit.symbol == "ft"
    }

    private var toAllowsFeetInches: Bool {
        viewModel.selectedCategory == .length && viewModel.toUnit.symbol == "ft"
    }

    private var precisionBinding: Binding<DecimalPrecisionOption> {
        Binding(
            get: { DecimalPrecisionOption.closest(to: viewModel.decimalPrecision) },
            set: { viewModel.decimalPrecision = $0.rawValue }
        )
    }

    private var typographyBaseOptions: [Double] {
        let current = viewModel.typographyBasePx
        if Self.standardTypographyBases.contains(current) {
            return Self.standardTypographyBases
        }
        return (Self.standardTypographyBases + [current]).sorted()
    }

    private var canSaveToHistory: Bool {
        !viewModel.fromValueString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !viewModel.toValueString.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerRow
            bidirectionalSplit

            if viewModel.isBelowAbsoluteZero {
                absoluteZeroWarningBanner
            }

            footerStrip
                .padding(.top, 2)
        }
        .padding(20)
        .background(
            AdaptiveCardBackground(),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AdaptiveBorderColor(), lineWidth: 1)
        )
        .onAppear {
            syncBuffersFromModel()
        }
        .onChange(of: viewModel.fromValueString) { _, newValue in
            if fromText != newValue {
                lastValidFromText = newValue
                fromText = newValue
            }
        }
        .onChange(of: viewModel.toValueString) { _, newValue in
            if toText != newValue {
                lastValidToText = newValue
                toText = newValue
            }
        }
        .onChange(of: fromText) { _, newValue in
            handleFromTextChange(newValue)
        }
        .onChange(of: toText) { _, newValue in
            handleToTextChange(newValue)
        }
    }

    // MARK: - Card Header Row

    private var headerRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: viewModel.selectedCategory.icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(viewModel.selectedCategory.rawValue)
                    .font(PocketTypography.sectionTitle)

                if viewModel.isExpressionInput {
                    Text("Expression")
                        .font(PocketTypography.monoMeta)
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if viewModel.selectedCategory == .digitalStorage {
                    LiquidGlassSegmentedControl(
                        selection: $viewModel.digitalStorageMode,
                        items: DigitalStorageMode.allCases,
                        controlSize: .regular,
                        label: { $0.rawValue }
                    )
                    .fixedSize()
                }

                if viewModel.selectedCategory == .typography {
                    HStack(spacing: 6) {
                        Text("1 rem =")
                            .font(PocketTypography.fieldLabel)
                            .foregroundStyle(.secondary)

                        Picker("Base Font Size", selection: $viewModel.typographyBasePx) {
                            ForEach(typographyBaseOptions, id: \.self) { basePx in
                                Text(typographyBaseLabel(basePx)).tag(basePx)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .controlSize(.regular)
                        .frame(width: 86)
                    }
                }

                Button(action: onTogglePin) {
                    Image(systemName: viewModel.isCurrentPairPinned ? "star.fill" : "star")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(viewModel.isCurrentPairPinned ? Color.orange : Color.secondary)
                        .frame(minWidth: 16)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help(viewModel.isCurrentPairPinned ? "Unpin current pair" : "Pin current pair")
                .accessibilityLabel(viewModel.isCurrentPairPinned ? "Unpin Pair" : "Pin Pair")

                Button(action: onSaveToHistory) {
                    Label("Save", systemImage: "bookmark")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(!canSaveToHistory)
                .help("Save conversion to history")
            }
        }
    }

    // MARK: - Bidirectional From ⇄ To Split

    private var bidirectionalSplit: some View {
        HStack(alignment: .center, spacing: 14) {
            sourcePanel
            swapButton
            targetPanel
        }
    }

    private var sourcePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("FROM")
                    .font(PocketTypography.meta)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 4)

                Picker("From Unit", selection: $viewModel.fromUnitIndex) {
                    unitPickerOptions
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.regular)
                .frame(maxWidth: 240, alignment: .trailing)
            }

            HStack(spacing: 8) {
                TextField("Enter value or math (e.g. 1920 / 2)", text: $fromText)
                    .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                    .textFieldStyle(.plain)

                if (!viewModel.fromValueString.isEmpty && viewModel.fromValueString != "0") || viewModel.activeInputSide == .target {
                    Button {
                        viewModel.clearSourceToZero()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Reset value to 0")
                    .accessibilityLabel("Clear source value")
                }

                Button {
                    onCopyValue(viewModel.fromValueString, viewModel.fromUnit.name)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.fromValueString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("Copy source value")
                .accessibilityLabel("Copy source value")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(AdaptiveBorderColor(), lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity)
    }

    private var swapButton: some View {
        let isDisabled = viewModel.fromUnitIndex == viewModel.toUnitIndex
        return Button {
            if let onSwapUnits {
                onSwapUnits()
            } else {
                viewModel.swapUnits()
            }
        } label: {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isSwapHovered && !isDisabled ? Color.accentColor : Color.primary)
                .frame(width: 42, height: 42)
                .background(
                    isSwapHovered && !isDisabled ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.06),
                    in: Circle()
                )
                .overlay {
                    if isSwapHovered && !isDisabled {
                        Circle()
                            .stroke(Color.accentColor.opacity(0.45), lineWidth: 1)
                    } else {
                        Circle()
                            .stroke(AdaptiveBorderColor(), lineWidth: 1)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isSwapHovered = hovering
            }
        }
        .help("Swap units (⌘⇧S)")
        .accessibilityLabel("Swap units")
        .padding(.top, 30)
    }

    private var targetPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("TO")
                    .font(PocketTypography.meta)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 4)

                Picker("To Unit", selection: $viewModel.toUnitIndex) {
                    unitPickerOptions
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.regular)
                .frame(maxWidth: 240, alignment: .trailing)
            }

            HStack(spacing: 8) {
                TextField("Result", text: $toText)
                    .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                    .textFieldStyle(.plain)

                Button {
                    onCopyValue(viewModel.toValueString, viewModel.toUnit.name)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.toValueString.isEmpty)
                .help("Copy converted value")
                .accessibilityLabel("Copy converted value")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background {
                ZStack {
                    Color(nsColor: .textBackgroundColor)
                    Color.accentColor.opacity(0.05)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.accentColor.opacity(0.45), lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Below Absolute Zero Warning

    private var absoluteZeroWarningBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12.5))
                .foregroundStyle(.orange)

            Text("Below absolute zero (-273.15 °C / 0 K) — physically impossible temperature")
                .font(PocketTypography.helper)
                .foregroundStyle(.orange)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Color.orange.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - Footer Strip

    private var footerStrip: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                formulaAndCompoundGroup(fixedWidth: true)
                Spacer(minLength: 8)
                precisionControl
            }

            VStack(alignment: .leading, spacing: 8) {
                formulaAndCompoundGroup(fixedWidth: false)
                HStack {
                    Spacer(minLength: 0)
                    precisionControl
                }
            }
        }
    }

    private func formulaAndCompoundGroup(fixedWidth: Bool) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "function")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text("\(viewModel.activeFormula.equivalence) • \(viewModel.activeFormula.formula)")
                    .font(PocketTypography.monoMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .fixedSize(horizontal: fixedWidth, vertical: false)

            if let compound = viewModel.activeCompoundReadout {
                Button {
                    onCopyValue(compound.formatted, compound.label)
                } label: {
                    HStack(spacing: 5) {
                        Text("\(compound.label): \(compound.formatted)")
                            .font(PocketTypography.monoMeta)
                            .lineLimit(1)
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Color.accentColor.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.accentColor.opacity(0.28), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
                .help("Copy \(compound.label)")
                .fixedSize(horizontal: fixedWidth, vertical: false)
            }
        }
    }

    private var precisionControl: some View {
        HStack(spacing: 6) {
            Text("Precision")
                .font(PocketTypography.fieldLabel)
                .foregroundStyle(.secondary)

            LiquidGlassSegmentedControl(
                selection: precisionBinding,
                items: DecimalPrecisionOption.allCases,
                controlSize: .regular,
                label: { $0.label }
            )
            .fixedSize()
        }
    }

    @ViewBuilder
    private var unitPickerOptions: some View {
        let units = viewModel.currentUnits
        if viewModel.selectedCategory == .digitalStorage, units.count > 7 {
            let primaryTitle = viewModel.digitalStorageMode.rawValue
            let alternateTitle = (viewModel.digitalStorageMode == .siDecimal
                ? DigitalStorageMode.binaryIEC
                : DigitalStorageMode.siDecimal).rawValue

            Section(primaryTitle) {
                ForEach(0..<7, id: \.self) { index in
                    Text(units[index].name).tag(index)
                }
            }

            Section(alternateTitle) {
                ForEach(7..<units.count, id: \.self) { index in
                    Text(units[index].name).tag(index)
                }
            }
        } else {
            ForEach(Array(units.enumerated()), id: \.offset) { index, unit in
                Text(unit.name).tag(index)
            }
        }
    }

    private func typographyBaseLabel(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1.0) == 0 {
            return "\(Int(value)) px"
        }
        return String(format: "%.1f px", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    // MARK: - Live Input Buffering & Validation

    private func syncBuffersFromModel() {
        lastValidFromText = viewModel.fromValueString
        fromText = viewModel.fromValueString
        lastValidToText = viewModel.toValueString
        toText = viewModel.toValueString
    }

    private func handleFromTextChange(_ newValue: String) {
        if newValue == lastValidFromText && newValue == viewModel.fromValueString {
            return
        }

        if Self.isAllowedInput(newValue, allowsFeetInches: fromAllowsFeetInches) {
            lastValidFromText = newValue
            if viewModel.fromValueString != newValue {
                viewModel.fromValueString = newValue
            }
        } else {
            fromText = lastValidFromText
            NSSound.beep()
            onInvalidInput()
        }
    }

    private func handleToTextChange(_ newValue: String) {
        if newValue == lastValidToText && newValue == viewModel.toValueString {
            return
        }

        if Self.isAllowedInput(newValue, allowsFeetInches: toAllowsFeetInches) {
            lastValidToText = newValue
            if viewModel.toValueString != newValue {
                viewModel.toValueString = newValue
            }
        } else {
            toText = lastValidToText
            NSSound.beep()
            onInvalidInput()
        }
    }

    nonisolated static func isAllowedInput(_ text: String, allowsFeetInches: Bool) -> Bool {
        if text.isEmpty {
            return true
        }

        var previousNonWhitespace: Character?
        var lastNonWhitespace: Character?

        for character in text {
            if character.isWhitespace {
                continue
            }

            if isASCIIDigit(character) {
                previousNonWhitespace = lastNonWhitespace
                lastNonWhitespace = character
                continue
            }

            switch character {
            case ".", ",", "+", "-", "−", "*", "×", "/", "÷", "^", "(", ")":
                previousNonWhitespace = lastNonWhitespace
                lastNonWhitespace = character
            case "e", "E":
                guard let previous = lastNonWhitespace else {
                    return false
                }
                let isAfterDigit = isASCIIDigit(previous)
                let isAfterDigitThenDecimal = (previous == ".")
                    && (previousNonWhitespace.map(isASCIIDigit) ?? false)
                guard isAfterDigit || isAfterDigitThenDecimal else {
                    return false
                }
                previousNonWhitespace = lastNonWhitespace
                lastNonWhitespace = character
            case "'", "\"", "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "\u{2032}", "\u{2033}":
                guard allowsFeetInches else {
                    return false
                }
                previousNonWhitespace = lastNonWhitespace
                lastNonWhitespace = character
            default:
                return false
            }
        }

        return true
    }

    nonisolated private static func isASCIIDigit(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first else {
            return false
        }
        return scalar.value >= 48 && scalar.value <= 57
    }
}

private enum DecimalPrecisionOption: Int, CaseIterable, Identifiable {
    case two = 2
    case four = 4
    case six = 6
    case eight = 8

    var id: Int { rawValue }

    var label: String { "\(rawValue)" }

    static func closest(to precision: Int) -> DecimalPrecisionOption {
        DecimalPrecisionOption(rawValue: precision)
            ?? allCases.min(by: { abs($0.rawValue - precision) < abs($1.rawValue - precision) })
            ?? .two
    }
}
