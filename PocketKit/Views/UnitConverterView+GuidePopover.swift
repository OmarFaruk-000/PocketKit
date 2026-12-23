//
//  UnitConverterView+GuidePopover.swift
//  PocketKit
//

import AppKit
import SwiftUI

struct UnitGuidePopoverView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var sheetSize: CGSize

    @MainActor
    init() {
        _sheetSize = State(initialValue: Self.computeSheetSize())
    }

    private static let smartBarExamples: [GuideExampleRow] = [
        GuideExampleRow(query: "180 cm to ft", description: "Length (cm → ft)"),
        GuideExampleRow(query: "250 mbps -> mb/s", description: "Data rate (Mbps → MB/s)"),
        GuideExampleRow(query: "5' 11\" to cm", description: "Feet & inches → cm"),
        GuideExampleRow(query: "1 gib to gb", description: "Binary IEC → SI storage"),
        GuideExampleRow(query: "12 pt to px", description: "Print points → CSS px")
    ]

    private static let mathOperators: [String] = [
        "+", "-", "*", "/", "^", "(...)", ",", "1.5e-3"
    ]

    private static let mathExamples: [GuideExampleRow] = [
        GuideExampleRow(query: "(100 + 25) * 2", description: "Evaluates → 250"),
        GuideExampleRow(query: "1920 / 2", description: "Halves inline → 960"),
        GuideExampleRow(query: "2^10", description: "Power inline → 1,024")
    ]

    private static let metricPrefixPairs: [MetricPrefixPair] = [
        MetricPrefixPair(
            leading: MetricPrefixRow(name: "Peta", symbol: "P", factor: "10¹⁵"),
            trailing: MetricPrefixRow(name: "Tera", symbol: "T", factor: "10¹²")
        ),
        MetricPrefixPair(
            leading: MetricPrefixRow(name: "Giga", symbol: "G", factor: "10⁹"),
            trailing: MetricPrefixRow(name: "Mega", symbol: "M", factor: "10⁶")
        ),
        MetricPrefixPair(
            leading: MetricPrefixRow(name: "Kilo", symbol: "k", factor: "10³"),
            trailing: MetricPrefixRow(name: "Milli", symbol: "m", factor: "10⁻³")
        ),
        MetricPrefixPair(
            leading: MetricPrefixRow(name: "Micro", symbol: "µ", factor: "10⁻⁶"),
            trailing: MetricPrefixRow(name: "Nano", symbol: "n", factor: "10⁻⁹")
        )
    ]

    private static let shortcuts: [GuideShortcutRow] = [
        GuideShortcutRow(action: "Focus Smart Bar", keys: ["⌘K"]),
        GuideShortcutRow(action: "Swap Units", keys: ["⌘⇧S"]),
        GuideShortcutRow(action: "Undo / Redo", keys: ["⌘Z", "⇧⌘Z"]),
        GuideShortcutRow(action: "Save to History", keys: ["⌘S"])
    ]

    private var isCompact: Bool {
        sheetSize.height < 610
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 20)
                .padding(.top, isCompact ? 13 : 16)
                .padding(.bottom, isCompact ? 10 : 13)

            Divider()
                .opacity(colorScheme == .dark ? 0.5 : 0.7)

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: isCompact ? 12 : 14) {
                    smartQuickBarCard
                    inlineMathCard
                    keyboardShortcutsCard
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                VStack(alignment: .leading, spacing: isCompact ? 12 : 14) {
                    standardsAndNotationCard
                    metricPrefixesCard
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, isCompact ? 14 : 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: sheetSize.width, height: sheetSize.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            refreshSheetSize()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { _ in
            refreshSheetSize()
        }
    }

    // MARK: - Responsive Window Sizing

    @MainActor
    private static func computeSheetSize() -> CGSize {
        guard let parent = NSApp.keyWindow?.sheetParent?.contentLayoutRect.size
            ?? NSApp.keyWindow?.contentLayoutRect.size
            ?? NSApp.mainWindow?.contentLayoutRect.size else {
            return CGSize(width: 740, height: 670)
        }

        let maxAllowedHeight = max(540, parent.height - 84)
        let maxAllowedWidth = max(620, parent.width - 110)
        let idealHeight = min(max(parent.height * 0.78, 580), 730)
        let height = min(idealHeight, maxAllowedHeight)
        let width = min(max(height * 1.10, 640), min(820, maxAllowedWidth))
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    private func refreshSheetSize() {
        let nextSize = Self.computeSheetSize()
        if abs(nextSize.width - sheetSize.width) > 0.5 || abs(nextSize.height - sheetSize.height) > 0.5 {
            sheetSize = nextSize
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Unit Converter Guide")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            Button("Done") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: - Section 1: Smart Quick Bar

    private var smartQuickBarCard: some View {
        guideCard(icon: "magnifyingglass", title: "Smart Quick Bar", badge: "⌘K") {
            VStack(alignment: .leading, spacing: isCompact ? 4 : 6) {
                ForEach(Self.smartBarExamples) { example in
                    HStack(alignment: .center, spacing: 9) {
                        codePill(example.query)
                            .frame(width: isCompact ? 120 : 138, alignment: .leading)

                        Text(example.description)
                            .font(.system(size: isCompact ? 11.5 : 12.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Section 2: Inline Math Expressions

    private var inlineMathCard: some View {
        guideCard(icon: "function", title: "Inline Math Expressions") {
            VStack(alignment: .leading, spacing: isCompact ? 7 : 10) {
                HStack(spacing: isCompact ? 3.5 : 5) {
                    ForEach(Self.mathOperators, id: \.self) { token in
                        Text(token)
                            .font(.system(size: isCompact ? 11 : 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, isCompact ? 5 : 6.5)
                            .padding(.vertical, isCompact ? 2.5 : 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(tokenFillColor)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(subtleBorderColor, lineWidth: 0.7)
                            )
                    }
                }

                VStack(alignment: .leading, spacing: isCompact ? 4 : 6) {
                    ForEach(Self.mathExamples) { example in
                        HStack(alignment: .center, spacing: 9) {
                            codePill(example.query)
                                .frame(width: isCompact ? 108 : 124, alignment: .leading)

                            Text(example.description)
                                .font(.system(size: isCompact ? 11.5 : 12.5, weight: .regular))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.86)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    // MARK: - Section 3: Standards & Notation

    private var standardsAndNotationCard: some View {
        guideCard(icon: "slider.horizontal.3", title: "Standards & Notation") {
            VStack(alignment: .leading, spacing: 0) {
                standardRow(
                    title: "SI (1000) vs IEC (1024)",
                    detail: "SI uses decimal powers of 10 (1 KB = 1,000 B, drives & Finder). IEC uses binary powers of 2 (1 KiB = 1,024 B, RAM & OS)."
                )

                Spacer(minLength: isCompact ? 5 : 10)

                Divider()
                    .opacity(colorScheme == .dark ? 0.4 : 0.6)

                Spacer(minLength: isCompact ? 5 : 10)

                standardRow(
                    title: "Automatic Scientific Notation",
                    detail: "Values ≥ 1e12 or tiny decimals below active precision switch automatically (e.g., 1.00e+12, 2.50e-06)."
                )

                Spacer(minLength: isCompact ? 5 : 10)

                Divider()
                    .opacity(colorScheme == .dark ? 0.4 : 0.6)

                Spacer(minLength: isCompact ? 5 : 10)

                standardRow(
                    title: "CSS & Print Base rem",
                    detail: "Root-relative typography units (rem) compute from your configurable root pixel size (16 px default)."
                )
            }
        }
    }

    private func standardRow(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? 2 : 3.5) {
            Text(title)
                .font(.system(size: isCompact ? 12.5 : 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text(detail)
                .font(.system(size: isCompact ? 11.5 : 12.5, weight: .regular))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Section 4: Metric Prefixes Cheat Sheet

    private var metricPrefixesCard: some View {
        guideCard(icon: "square.grid.2x2", title: "Metric Prefixes") {
            VStack(spacing: isCompact ? 6 : 9) {
                ForEach(Self.metricPrefixPairs) { pair in
                    HStack(spacing: isCompact ? 6 : 9) {
                        metricPrefixTile(pair.leading)
                        metricPrefixTile(pair.trailing)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func metricPrefixTile(_ prefix: MetricPrefixRow) -> some View {
        HStack(spacing: 7) {
            Text(prefix.symbol)
                .font(.system(size: isCompact ? 11.5 : 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.accentColor)
                .frame(width: isCompact ? 22 : 24, height: isCompact ? 20 : 22)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.10))
                )

            Text(prefix.name)
                .font(.system(size: isCompact ? 12 : 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 2)

            Text(prefix.factor)
                .font(.system(size: isCompact ? 11.5 : 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, isCompact ? 8 : 10)
        .padding(.vertical, isCompact ? 5 : 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(tokenFillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(subtleBorderColor, lineWidth: 0.7)
        )
    }

    // MARK: - Section 5: Keyboard Shortcuts

    private var keyboardShortcutsCard: some View {
        guideCard(icon: "keyboard", title: "Keyboard Shortcuts") {
            VStack(spacing: isCompact ? 4 : 6) {
                ForEach(Self.shortcuts) { shortcut in
                    HStack(spacing: 8) {
                        Text(shortcut.action)
                            .font(.system(size: isCompact ? 12.5 : 13, weight: .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        HStack(spacing: 4) {
                            ForEach(Array(shortcut.keys.enumerated()), id: \.offset) { index, key in
                                if index > 0 {
                                    Text("/")
                                        .font(PocketTypography.helper)
                                        .foregroundStyle(.tertiary)
                                }
                                keycapBadge(key)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    // MARK: - Reusable Card & Pill Helpers

    private func guideCard<Content: View>(
        icon: String,
        title: String,
        badge: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? 7 : 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(title)
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(.primary)

                if let badge {
                    keycapBadge(badge)
                }

                Spacer(minLength: 0)
            }

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, isCompact ? 13 : 15)
        .padding(.vertical, isCompact ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            AdaptiveCardBackground(),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(AdaptiveBorderColor(), lineWidth: 1)
        )
    }

    private func codePill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: isCompact ? 11.5 : 12, weight: .medium, design: .monospaced))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, isCompact ? 2.5 : 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tokenFillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(subtleBorderColor, lineWidth: 0.7)
            )
    }

    private func keycapBadge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: isCompact ? 11.5 : 12, weight: .medium, design: .monospaced))
            .foregroundStyle(.primary)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.12), lineWidth: 0.75)
            )
    }

    // MARK: - Adaptive Colors

    private var tokenFillColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.038)
    }

    private var subtleBorderColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }
}

// MARK: - Guide Data Models

private struct GuideExampleRow: Identifiable, Sendable {
    var id: String { query }
    let query: String
    let description: String
}

private struct MetricPrefixRow: Identifiable, Sendable {
    var id: String { name }
    let name: String
    let symbol: String
    let factor: String
}

private struct MetricPrefixPair: Identifiable, Sendable {
    var id: String { "\(leading.symbol)-\(trailing.symbol)" }
    let leading: MetricPrefixRow
    let trailing: MetricPrefixRow
}

private struct GuideShortcutRow: Identifiable, Sendable {
    var id: String { action }
    let action: String
    let keys: [String]
}
