//
//  UnitConverterView+CompareMatrix.swift
//  PocketKit
//

import AppKit
import SwiftUI

struct UnitCompareMatrixView: View {
    @Bindable var viewModel: UnitConverterViewModel
    let onCopyValue: (String, String) -> Void
    let onSetAsSource: (Int, String) -> Void
    let onSetAsTarget: (Int) -> Void

    private static let gridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 272, maximum: 380), spacing: 14)
    ]

    private var trimmedSearchText: String {
        viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredItems: [CompareUnitItem] {
        let units = viewModel.currentUnits
        let unitsByID: [String: (index: Int, unit: NamedDimension)] = Dictionary(
            units.enumerated().map { ($0.element.id, ($0.offset, $0.element)) },
            uniquingKeysWith: { first, _ in first }
        )
        let unitsByName: [String: (index: Int, unit: NamedDimension)] = Dictionary(
            units.enumerated().map { ($0.element.name, ($0.offset, $0.element)) },
            uniquingKeysWith: { first, _ in first }
        )
        let query = trimmedSearchText

        return viewModel.allConversions.compactMap { converted in
            guard let match = converted.unitID.flatMap({ unitsByID[$0] }) ?? unitsByName[converted.name] else {
                return nil
            }
            if !query.isEmpty {
                let matchesName = match.unit.name.localizedCaseInsensitiveContains(query)
                let matchesSymbol = match.unit.symbol.localizedCaseInsensitiveContains(query)
                guard matchesName || matchesSymbol else { return nil }
            }
            return CompareUnitItem(
                id: match.unit.id,
                unitIndex: match.index,
                unit: match.unit,
                formattedValue: converted.value,
                isSource: match.index == viewModel.fromUnitIndex,
                isTarget: match.index == viewModel.toUnitIndex
            )
        }
    }

    var body: some View {
        let items = filteredItems

        VStack(alignment: .leading, spacing: 12) {
            matrixHeader(count: items.count)

            if items.isEmpty {
                emptyStateCard
            } else {
                LazyVGrid(columns: Self.gridColumns, spacing: 14) {
                    ForEach(items) { item in
                        UnitCompareCard(
                            item: item,
                            onCopyValue: onCopyValue,
                            onSetAsSource: onSetAsSource,
                            onSetAsTarget: onSetAsTarget
                        )
                    }
                }
            }
        }
    }

    // MARK: - Matrix Header

    private func matrixHeader(count: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            // Centered filter field with symmetric leading/trailing balance so title & search never overlap.
            HStack(alignment: .center, spacing: 16) {
                headerTitleGroup(count: count)
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .leading)

                filterSearchField
                    .frame(width: 280)

                headerTitleGroup(count: count)
                    .fixedSize()
                    .hidden()
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            // Narrow-window fallback: leading title and trailing search field.
            HStack(alignment: .center, spacing: 12) {
                headerTitleGroup(count: count)
                    .fixedSize()

                Spacer(minLength: 8)

                filterSearchField
                    .frame(width: 280)
            }

            // Ultra-narrow fallback: stacked rows.
            VStack(alignment: .leading, spacing: 8) {
                headerTitleGroup(count: count)

                filterSearchField
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func headerTitleGroup(count: Int) -> some View {
        HStack(spacing: 8) {
            Text("Compare All Units")
                .font(PocketTypography.sectionTitle)

            Text("\(count)")
                .font(PocketTypography.monoMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    private var filterSearchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Filter units...", text: $viewModel.searchText)
                .textFieldStyle(.plain)
                .font(PocketTypography.control)

            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear unit filter")
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AdaptiveBorderColor(), lineWidth: 1)
        )
    }

    // MARK: - Empty State

    private var emptyStateCard: some View {
        VStack(spacing: 8) {
            if !trimmedSearchText.isEmpty {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)

                Text("No units match \"\(trimmedSearchText)\"")
                    .font(PocketTypography.controlMedium)
                    .foregroundStyle(.secondary)

                Button("Clear Filter") {
                    viewModel.searchText = ""
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Text("Enter a valid number or expression above to compare all units.")
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .background(
            AdaptiveCardBackground(),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(AdaptiveBorderColor(), lineWidth: 1)
        )
    }
}

private struct CompareUnitItem: Identifiable {
    let id: String
    let unitIndex: Int
    let unit: NamedDimension
    let formattedValue: String
    let isSource: Bool
    let isTarget: Bool
}

private struct UnitCompareCard: View {
    let item: CompareUnitItem
    let onCopyValue: (String, String) -> Void
    let onSetAsSource: (Int, String) -> Void
    let onSetAsTarget: (Int) -> Void

    private var isActive: Bool {
        item.isSource || item.isTarget
    }

    private var cleanUnitName: String {
        let trimmed = item.unit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"),
              let openParen = trimmed.lastIndex(of: "(") else {
            return trimmed
        }
        let stripped = trimmed[..<openParen].trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? trimmed : stripped
    }

    private var storageStandardTag: String? {
        if item.unit.id.hasSuffix("_si") {
            return "SI"
        }
        if item.unit.id.hasSuffix("_iec") {
            return "IEC"
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 6) {
                Text(cleanUnitName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if item.isSource {
                    activeRoleBadge("From")
                }
                if item.isTarget {
                    activeRoleBadge("To")
                }

                if let standardTag = storageStandardTag {
                    Text(standardTag)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            Color.primary.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                }

                Text(item.unit.symbol)
                    .font(PocketTypography.monoMeta)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
            }

            Text(item.formattedValue)
                .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

            HStack(spacing: 8) {
                Button {
                    onCopyValue(item.formattedValue, item.unit.name)
                } label: {
                    Text("Copy")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help("Copy \(item.unit.name) value")

                Button {
                    onSetAsSource(item.unitIndex, item.formattedValue)
                } label: {
                    Text("From")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(item.isSource)
                .help("Set \(item.unit.name) as source")

                Button {
                    onSetAsTarget(item.unitIndex)
                } label: {
                    Text("To")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(item.isTarget)
                .help("Set \(item.unit.name) as target")

                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .background(
            AdaptiveCardBackground(),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(
                    isActive ? AnyShapeStyle(Color.accentColor.opacity(0.55)) : AnyShapeStyle(AdaptiveBorderColor()),
                    lineWidth: isActive ? 1.25 : 1
                )
        )
    }

    private func activeRoleBadge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.12), in: Capsule())
    }
}
