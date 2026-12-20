//
//  QRCodeStudioView+HistoryPopover.swift
//  PocketKit
//
//  History toolbar popover UI, rows, empty/paused state, and related helper
//  views, moved verbatim from QRCodeStudioView+Preview.swift
//  (behavior unchanged).
//

import SwiftUI

// MARK: - Privacy-First Offline QR History Popover

struct QRHistoryPopoverView: View {
    /// Normalizes whitespace/newlines and clamps long history titles so single-entry
    /// deletion alerts remain crisp and compact (1–2 lines).
    nonisolated static func truncatedAlertTitle(_ title: String, maxLength: Int = 50) -> String {
        let collapsed = title
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        guard maxLength > 0 else { return "" }
        guard collapsed.count > maxLength else { return collapsed }
        let clamped = String(collapsed.prefix(maxLength))
            .trimmingCharacters(in: .whitespaces)
        return "\(clamped)…"
    }

    let viewModel: QRCodeViewModel
    let onRequestClearAll: () -> Void
    let onRequestDelete: (QRHistoryEntry) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var countBadgeText: String {
        let count = "\(viewModel.historyEntries.count)/\(QRHistoryStore.maxEntries)"
        return viewModel.isHistoryEnabled ? count : "Paused • \(count)"
    }

    private var countBadgeForegroundColor: Color {
        viewModel.isHistoryEnabled ? .secondary : .orange
    }

    private var pillBackgroundColor: Color {
        if !viewModel.isHistoryEnabled {
            return Color.orange.opacity(colorScheme == .light ? 0.12 : 0.18)
        }
        return colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    private var pillBorderColor: Color {
        if !viewModel.isHistoryEnabled {
            return Color.orange.opacity(colorScheme == .light ? 0.35 : 0.40)
        }
        return colorScheme == .light ? Color.black.opacity(0.16) : Color.white.opacity(0.16)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Title + Count Badge + Compact Save History Switch
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Text("History")
                            .font(.headline)

                        Text(countBadgeText)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(countBadgeForegroundColor)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(pillBackgroundColor)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(pillBorderColor, lineWidth: 0.75)
                            )
                    }

                    Spacer(minLength: 8)

                    Toggle(isOn: Binding(
                        get: { viewModel.isHistoryEnabled },
                        set: { viewModel.isHistoryEnabled = $0 }
                    )) {
                        Text("Save")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("Automatically save exported, copied, or imported QR codes offline")
                }

                Text("Stored locally on this Mac • Pause saving for sensitive data")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
            }

            Divider()

            // Body: Scrollable history rows (with paused notice inside) OR calm empty state
            if viewModel.historyEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: viewModel.isHistoryEnabled ? "clock.arrow.circlepath" : "pause.circle")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.secondary.opacity(0.75))

                    Text(
                        viewModel.isHistoryEnabled
                            ? "Copied, exported, printed, or imported QR codes appear here. Wi-Fi passwords are never saved."
                            : "History recording is paused."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.vertical, 26)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 4) {
                        if !viewModel.isHistoryEnabled {
                            HStack(spacing: 5) {
                                Image(systemName: "pause.circle")
                                    .font(.caption2)
                                Text("History recording is paused.")
                                    .font(.caption2)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(colorScheme == .light ? 0.04 : 0.07))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(.bottom, 2)
                        }

                        ForEach(viewModel.historyEntries) { entry in
                            QRHistoryRowView(
                                entry: entry,
                                onRestore: {
                                    viewModel.restoreHistoryEntry(entry)
                                },
                                onDelete: {
                                    onRequestDelete(entry)
                                }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 150, maxHeight: 280)
            }

            Divider()

            // Footer: Manual Save Current + Destructive Clear History
            HStack(spacing: 8) {
                Button {
                    viewModel.recordCurrentQRInHistory(force: true)
                } label: {
                    Label("Save Current", systemImage: "plus.circle")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(viewModel.isPayloadValid ? Color.accentColor : Color.secondary.opacity(0.45))
                .disabled(!viewModel.isPayloadValid)
                .help("Save current QR code to History")

                Spacer(minLength: 8)

                Button(role: .destructive) {
                    onRequestClearAll()
                } label: {
                    Text("Clear History...")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(viewModel.historyEntries.isEmpty ? Color.secondary.opacity(0.45) : Color.red)
                .disabled(viewModel.historyEntries.isEmpty)
                .help("Permanently remove all saved QR history")
            }
        }
        .padding(14)
        .frame(width: 340, alignment: .leading)
        .frame(maxHeight: 420)
    }
}

private struct QRHistoryRowView: View {
    let entry: QRHistoryEntry
    let onRestore: () -> Void
    let onDelete: () -> Void

    @State private var isHovered: Bool = false
    @State private var isDeleteHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var rowBackground: Color {
        guard isHovered else { return Color.clear }
        return Color.primary.opacity(colorScheme == .light ? 0.055 : 0.085)
    }

    private var iconBadgeBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    private var swatchBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.22) : Color.white.opacity(0.32)
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onRestore) {
                HStack(spacing: 9) {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(iconBadgeBackground)
                            .frame(width: 26, height: 26)
                            .overlay(
                                Image(systemName: entry.modeSymbolName)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            )

                        Circle()
                            .fill(entry.designSnapshot.foregroundColor.color)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .strokeBorder(swatchBorderColor, lineWidth: 0.75)
                            )
                            .offset(x: 2, y: 2)
                    }
                    .frame(width: 28, height: 28)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(entry.displayTitle)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: 4)

                            Text(entry.formattedTimestamp())
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        Text(entry.displaySubtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(
                        isDeleteHovered
                            ? Color.red
                            : Color.secondary.opacity(isHovered ? 0.85 : 0.45)
                    )
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .onHover { hovering in
                isDeleteHovered = hovering
            }
            .help("Remove from History")
            .accessibilityLabel("Remove \(entry.displayTitle) from History")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(rowBackground)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
