//
//  UnitConverterView+FavoritesPopover.swift
//  PocketKit
//

import SwiftUI

struct UnitFavoritesPopoverView: View {
    let viewModel: UnitConverterViewModel
    let onApply: (PinnedConversionPair) -> Void
    let onUnpin: (PinnedConversionPair) -> Void
    let onMove: (Int, Int) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            Divider()
                .opacity(colorScheme == .dark ? 0.5 : 0.7)

            if viewModel.pinnedPairs.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(viewModel.pinnedPairs.enumerated()), id: \.element.id) { index, pair in
                            UnitFavoriteRowCard(
                                pair: pair,
                                canMoveUp: index > 0,
                                canMoveDown: index < viewModel.pinnedPairs.count - 1,
                                onApply: { onApply(pair) },
                                onMoveUp: { onMove(index, index - 1) },
                                onMoveDown: { onMove(index, index + 1) },
                                onUnpin: { onUnpin(pair) }
                            )
                        }
                    }
                    .padding(12)
                }
                .frame(maxHeight: 344)
            }
        }
        .frame(width: 360)
        .frame(maxHeight: 420)
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text("Pinned Pairs")
                    .font(PocketTypography.cardTitle)
                    .foregroundStyle(.primary)

                Text("\(viewModel.pinnedPairs.count)")
                    .font(PocketTypography.monoMeta)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                    )
                    .overlay(
                        Capsule()
                            .stroke(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.085), lineWidth: 0.75)
                    )

                Spacer(minLength: 8)
            }

            Text("1-click jump to your most-used unit pairs.")
                .font(PocketTypography.helper)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.orange.opacity(colorScheme == .dark ? 0.16 : 0.11))
                    .frame(width: 44, height: 44)

                Image(systemName: "star")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.orange)
            }

            VStack(spacing: 4) {
                Text("No Pinned Pairs Yet")
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(.primary)

                Text("Click the Pin (★) button on the converter card to save your favorite pairs for instant switching.")
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 265)
            }

            HStack(spacing: 6) {
                examplePill("Mbps ⇄ MB/s")
                examplePill("cm ⇄ ft")
                examplePill("GiB ⇄ GB")
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 28)
    }

    private func examplePill(_ label: String) -> some View {
        Text(label)
            .font(PocketTypography.monoMeta)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
            )
            .overlay(
                Capsule()
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.075), lineWidth: 0.75)
            )
    }
}

// MARK: - Favorite Pair Row Card

private struct UnitFavoriteRowCard: View {
    let pair: PinnedConversionPair
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onApply: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onUnpin: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false

    private var categoryIconName: String {
        ConversionCategory(rawValue: pair.categoryRawValue)?.icon ?? "arrow.left.arrow.right"
    }

    private var categoryTagText: String {
        if pair.categoryRawValue == ConversionCategory.digitalStorage.rawValue,
           !pair.storageModeRawValue.isEmpty {
            return "\(pair.categoryRawValue) • \(pair.storageModeRawValue)"
        }
        return pair.categoryRawValue
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.11))
                    .frame(width: 30, height: 30)

                Image(systemName: categoryIconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(pair.fromSymbol)  ⇄  \(pair.toSymbol)")
                    .font(PocketTypography.controlMedium.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("\(Self.cleanUnitName(pair.fromUnitName)) → \(Self.cleanUnitName(pair.toUnitName))")
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(categoryTagText)
                    .font(PocketTypography.meta)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.045))
                    )
                    .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 2) {
                UnitFavoriteIconButton(
                    systemName: "chevron.up",
                    isDisabled: !canMoveUp,
                    isDestructive: false,
                    helpText: "Move up",
                    action: onMoveUp
                )

                UnitFavoriteIconButton(
                    systemName: "chevron.down",
                    isDisabled: !canMoveDown,
                    isDestructive: false,
                    helpText: "Move down",
                    action: onMoveDown
                )

                UnitFavoriteIconButton(
                    systemName: "star.slash",
                    isDisabled: false,
                    isDestructive: true,
                    helpText: "Unpin pair",
                    action: onUnpin
                )
            }
            .contentShape(Rectangle())
            .onTapGesture {}
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(cardBackgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(cardBorderColor, lineWidth: 0.85)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .onTapGesture(perform: onApply)
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button("Apply Pair", systemImage: "arrow.left.arrow.right") {
                onApply()
            }
            if canMoveUp || canMoveDown {
                Divider()
                if canMoveUp {
                    Button("Move Up", systemImage: "chevron.up") {
                        onMoveUp()
                    }
                }
                if canMoveDown {
                    Button("Move Down", systemImage: "chevron.down") {
                        onMoveDown()
                    }
                }
            }
            Divider()
            Button("Unpin Pair", systemImage: "star.slash", role: .destructive) {
                onUnpin()
            }
        }
    }

    private var cardBackgroundColor: Color {
        if isHovered {
            return colorScheme == .dark ? Color.white.opacity(0.095) : Color.black.opacity(0.055)
        }
        return colorScheme == .dark ? Color.white.opacity(0.048) : Color.black.opacity(0.026)
    }

    private var cardBorderColor: Color {
        if isHovered {
            return colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14)
        }
        return colorScheme == .dark ? Color.white.opacity(0.095) : Color.black.opacity(0.075)
    }

    private static func cleanUnitName(_ rawUnitName: String) -> String {
        let trimmed = rawUnitName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"),
              let openParenIndex = trimmed.lastIndex(of: "(") else {
            return trimmed
        }
        let cleaned = trimmed[..<openParenIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? trimmed : cleaned
    }
}

// MARK: - Compact Row Action Button

private struct UnitFavoriteIconButton: View {
    let systemName: String
    let isDisabled: Bool
    let isDestructive: Bool
    let helpText: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(backgroundColor)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(helpText)
    }

    private var foregroundColor: Color {
        if isDisabled {
            return Color.secondary.opacity(0.32)
        }
        if isHovered {
            return isDestructive ? .red : .primary
        }
        return .secondary
    }

    private var backgroundColor: Color {
        guard isHovered, !isDisabled else { return .clear }
        if isDestructive {
            return Color.red.opacity(colorScheme == .dark ? 0.18 : 0.11)
        }
        return colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.065)
    }
}
