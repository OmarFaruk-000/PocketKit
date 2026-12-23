//
//  UnitConverterView+SmartBar.swift
//  PocketKit
//

import AppKit
import SwiftUI

struct UnitConverterSmartBarSection<FavoritesPopover: View, HistoryPopover: View, GuidePopover: View>: View {
    @Bindable var viewModel: UnitConverterViewModel
    var smartBarFocus: FocusState<Bool>.Binding
    @Binding var isFavoritesPresented: Bool
    @Binding var isHistoryPresented: Bool
    @Binding var isGuidePresented: Bool
    let onApplySmartQuery: () -> Void
    let onCopySmartResult: (String) -> Void
    let onSelectSearchResult: (UnitSearchResult) -> Void
    let onUndo: (() -> Void)?
    let onRedo: (() -> Void)?
    @ViewBuilder let favoritesPopover: () -> FavoritesPopover
    @ViewBuilder let historyPopover: () -> HistoryPopover
    @ViewBuilder let guidePopover: () -> GuidePopover

    @MainActor
    init(
        viewModel: UnitConverterViewModel,
        smartBarFocus: FocusState<Bool>.Binding,
        isFavoritesPresented: Binding<Bool>,
        isHistoryPresented: Binding<Bool>,
        isGuidePresented: Binding<Bool>,
        onApplySmartQuery: @escaping () -> Void,
        onCopySmartResult: @escaping (String) -> Void,
        onSelectSearchResult: @escaping (UnitSearchResult) -> Void,
        onUndo: (() -> Void)? = nil,
        onRedo: (() -> Void)? = nil,
        @ViewBuilder favoritesPopover: @escaping () -> FavoritesPopover,
        @ViewBuilder historyPopover: @escaping () -> HistoryPopover,
        @ViewBuilder guidePopover: @escaping () -> GuidePopover
    ) {
        self._viewModel = Bindable(wrappedValue: viewModel)
        self.smartBarFocus = smartBarFocus
        self._isFavoritesPresented = isFavoritesPresented
        self._isHistoryPresented = isHistoryPresented
        self._isGuidePresented = isGuidePresented
        self.onApplySmartQuery = onApplySmartQuery
        self.onCopySmartResult = onCopySmartResult
        self.onSelectSearchResult = onSelectSearchResult
        self.onUndo = onUndo
        self.onRedo = onRedo
        self.favoritesPopover = favoritesPopover
        self.historyPopover = historyPopover
        self.guidePopover = guidePopover
    }

    private var trimmedSmartQuery: String {
        viewModel.smartQueryText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            topActionBar

            if !trimmedSmartQuery.isEmpty {
                liveSuggestionsCard
                    .frame(maxWidth: 560, alignment: .leading)
            }
        }
    }

    // MARK: - Single-Row Top Bar

    private var topActionBar: some View {
        HStack(alignment: .center, spacing: 12) {
            smartQueryInputBar
                .frame(maxWidth: 560, alignment: .leading)

            Spacer(minLength: 16)

            toolbarActions
                .fixedSize()
        }
    }

    private var toolbarActions: some View {
        HStack(spacing: 6) {
            Button {
                if let onUndo {
                    onUndo()
                } else {
                    viewModel.undo()
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(!viewModel.canUndo)
            .help("Undo (⌘Z)")
            .accessibilityLabel("Undo")

            Button {
                if let onRedo {
                    onRedo()
                } else {
                    viewModel.redo()
                }
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(!viewModel.canRedo)
            .help("Redo (⇧⌘Z)")
            .accessibilityLabel("Redo")

            Divider()
                .frame(height: 18)
                .padding(.horizontal, 2)

            Button {
                isFavoritesPresented.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.pinnedPairs.isEmpty ? "star" : "star.fill")
                        .foregroundStyle(viewModel.pinnedPairs.isEmpty ? Color.secondary : Color.orange)
                    if !viewModel.pinnedPairs.isEmpty {
                        Text("\(viewModel.pinnedPairs.count)")
                            .font(PocketTypography.monoMeta)
                            .monospacedDigit()
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Pinned Pairs")
            .accessibilityLabel("Pinned Pairs")
            .popover(isPresented: $isFavoritesPresented, arrowEdge: .bottom) {
                favoritesPopover()
            }

            Button {
                isHistoryPresented.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "clock.arrow.circlepath")
                    if !viewModel.history.isEmpty {
                        Text("\(viewModel.history.count)")
                            .font(PocketTypography.monoMeta)
                            .monospacedDigit()
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Conversion History")
            .accessibilityLabel("Conversion History")
            .popover(isPresented: $isHistoryPresented, arrowEdge: .bottom) {
                historyPopover()
            }

            Button {
                isGuidePresented = true
            } label: {
                Image(systemName: "questionmark.circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Unit Converter Guide")
            .accessibilityLabel("Unit Converter Guide")
            .sheet(isPresented: $isGuidePresented) {
                guidePopover()
            }
        }
    }

    // MARK: - Smart Quick Bar

    private var smartQueryInputBar: some View {
        let isFocused = smartBarFocus.wrappedValue

        return HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isFocused ? Color.accentColor : Color.secondary)

            TextField(
                "Quick convert (e.g. 180 cm to ft) or search units...",
                text: $viewModel.smartQueryText
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5, weight: .regular))
            .focused(smartBarFocus)
            .onSubmit {
                onApplySmartQuery()
            }

            if viewModel.smartQueryText.isEmpty {
                Text("⌘K")
                    .font(PocketTypography.monoMeta)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.primary.opacity(0.10), lineWidth: 0.75)
                    )
            } else {
                Button {
                    viewModel.clearSmartQuery()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear quick search")
                .accessibilityLabel("Clear quick search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10.5)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(
                    isFocused ? AnyShapeStyle(Color.accentColor.opacity(0.85)) : AnyShapeStyle(AdaptiveBorderColor()),
                    lineWidth: isFocused ? 1.5 : 1
                )
        )
    }

    // MARK: - Live Inline Suggestions Card

    private var liveSuggestionsCard: some View {
        let match = viewModel.smartQueryMatch
        let searchResults = Array(viewModel.crossCategorySearchResults.prefix(6))

        return VStack(alignment: .leading, spacing: 8) {
            if let match {
                smartMatchStrip(for: match)
            }

            if match != nil && !searchResults.isEmpty {
                Divider()
            }

            if !searchResults.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(searchResults.enumerated()), id: \.offset) { _, result in
                        searchResultRow(result)
                    }
                }
            }

            if match == nil && searchResults.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("No matching units or conversion query for \"\(trimmedSmartQuery)\"")
                        .font(PocketTypography.helper)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
        .padding(10)
        .background(
            AdaptiveCardBackground(),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AdaptiveBorderColor(), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func smartMatchStrip(for match: UnitQueryMatch) -> some View {
        let formattedSource = formatSmartSourceValue(for: match)
        let isBelowZero = UnitConversionService.shared.isBelowAbsoluteZero(value: match.value, unit: match.fromUnit)

        HStack(spacing: 8) {
            Image(systemName: match.category.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            if let converted = match.convertedValue, let target = match.toUnit {
                let formattedTarget = viewModel.formatValue(converted)

                Text("\(formattedSource) \(match.fromUnit.symbol)  =  \(formattedTarget) \(target.symbol)")
                    .font(PocketTypography.controlMedium.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .truncationMode(.tail)

                categoryBadge(match.category.rawValue)
                    .fixedSize()

                if isBelowZero {
                    belowAbsoluteZeroBadge
                }

                Spacer(minLength: 6)

                Button("Copy") {
                    onCopySmartResult(formattedTarget)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()

                Button("Apply ↵") {
                    onApplySmartQuery()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
            } else {
                Text("Jump to \(formattedSource) \(match.fromUnit.name) (\(match.category.rawValue))")
                    .font(PocketTypography.controlMedium.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .truncationMode(.tail)

                if isBelowZero {
                    belowAbsoluteZeroBadge
                }

                Spacer(minLength: 6)

                Button("Apply ↵") {
                    onApplySmartQuery()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Color.accentColor.opacity(0.09),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.accentColor.opacity(0.28), lineWidth: 0.75)
        )
    }

    private var belowAbsoluteZeroBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10.5, weight: .semibold))
            Text("Below absolute zero")
                .font(PocketTypography.meta.weight(.medium))
        }
        .foregroundStyle(Color.orange)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.orange.opacity(0.14), in: Capsule())
        .fixedSize()
    }

    private func formatSmartSourceValue(for match: UnitQueryMatch) -> String {
        let trimmedRaw = match.rawValueExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedRaw.isEmpty, !UnitExpressionParser.isExpression(trimmedRaw) {
            return trimmedRaw
        }

        let normalized = match.value == 0.0 ? 0.0 : match.value
        if normalized.isFinite,
           normalized.truncatingRemainder(dividingBy: 1.0) == 0.0,
           abs(normalized) <= 9_007_199_254_740_992.0 {
            return String(Int64(normalized))
        }

        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 8
        return formatter.string(from: NSNumber(value: normalized)) ?? String(normalized)
    }

    private func searchResultRow(_ result: UnitSearchResult) -> some View {
        Button {
            onSelectSearchResult(result)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: result.category.icon)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                Text(result.unit.name)
                    .font(PocketTypography.control)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(result.unit.symbol)
                    .font(PocketTypography.monoMeta)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                    )

                Spacer(minLength: 6)

                categoryBadge(result.category.rawValue)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func categoryBadge(_ title: String) -> some View {
        Text(title)
            .font(PocketTypography.meta)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.06), in: Capsule())
    }
}
