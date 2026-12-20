//
//  QRCodeStudioView+HistoryPopover.swift
//  PocketKit
//
//  History toolbar popover UI, rows, empty/paused state, and related helper
//  views, moved verbatim from QRCodeStudioView+Preview.swift
//  (behavior unchanged).
//

import SwiftUI
import AppKit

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
        VStack(alignment: .leading, spacing: 12) {
            // Header: Title + Count Badge + Compact Save History Switch
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text("History")
                            .font(PocketTypography.cardTitle)

                        Text(countBadgeText)
                            .font(PocketTypography.monoMeta)
                            .foregroundStyle(countBadgeForegroundColor)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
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
                            .font(PocketTypography.fieldLabel)
                            .foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("Automatically save exported, copied, or imported QR codes offline")
                }

                Text("Stored locally on this Mac • Pause saving for sensitive data")
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            // Body: Scrollable history rows (with paused notice inside) OR calm empty state
            if viewModel.historyEntries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: viewModel.isHistoryEnabled ? "clock.arrow.circlepath" : "pause.circle")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(.secondary.opacity(0.75))

                    Text(
                        viewModel.isHistoryEnabled
                            ? "Copied, exported, printed, or imported QR codes appear here. Wi-Fi passwords are never saved."
                            : "History recording is paused."
                    )
                    .font(PocketTypography.helper)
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
                            HStack(spacing: 6) {
                                Image(systemName: "pause.circle")
                                    .font(PocketTypography.meta)
                                Text("History recording is paused.")
                                    .font(PocketTypography.helper)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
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
                .frame(minHeight: 156, maxHeight: 290)
            }

            Divider()

            // Footer: Manual Save Current + Destructive Clear History
            HStack(spacing: 8) {
                Button {
                    viewModel.recordCurrentQRInHistory(force: true)
                } label: {
                    Label("Save Current", systemImage: "plus.circle")
                        .labelStyle(.titleAndIcon)
                        .font(PocketTypography.controlMedium)
                }
                .buttonStyle(.borderless)
                .controlSize(.regular)
                .foregroundStyle(viewModel.isPayloadValid ? Color.accentColor : Color.secondary.opacity(0.45))
                .disabled(!viewModel.isPayloadValid)
                .help("Save current QR code to History")

                Spacer(minLength: 8)

                Button(role: .destructive) {
                    onRequestClearAll()
                } label: {
                    Text("Clear History...")
                        .font(PocketTypography.controlMedium)
                }
                .buttonStyle(.borderless)
                .controlSize(.regular)
                .foregroundStyle(viewModel.historyEntries.isEmpty ? Color.secondary.opacity(0.45) : Color.red)
                .disabled(viewModel.historyEntries.isEmpty)
                .help("Permanently remove all saved QR history")
            }
        }
        .padding(16)
        .frame(width: 372, alignment: .leading)
        .frame(maxHeight: 440)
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
        HStack(spacing: 8) {
            Button(action: onRestore) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(iconBadgeBackground)
                            .frame(width: 28, height: 28)
                            .overlay(
                                Image(systemName: entry.modeSymbolName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            )

                        Circle()
                            .fill(entry.designSnapshot.foregroundColor.color)
                            .frame(width: 9, height: 9)
                            .overlay(
                                Circle()
                                    .strokeBorder(swatchBorderColor, lineWidth: 0.75)
                            )
                            .offset(x: 2, y: 2)
                    }
                    .frame(width: 30, height: 30)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(entry.displayTitle)
                                .font(PocketTypography.controlMedium)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: 4)

                            Text(entry.formattedTimestamp())
                                .font(PocketTypography.helper)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        Text(entry.displaySubtitle)
                            .font(PocketTypography.helper)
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
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(
                        isDeleteHovered
                            ? Color.red
                            : Color.secondary.opacity(isHovered ? 0.85 : 0.45)
                    )
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .onHover { hovering in
                isDeleteHovered = hovering
            }
            .help("Remove from History")
            .accessibilityLabel("Remove \(entry.displayTitle) from History")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(rowBackground)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Reusable Native macOS Name Prompt Sheet (New Folder / Rename Folder / Rename Saved QR)

struct QRNamePromptSheet: View {
    let title: String
    let subtitle: String
    let fieldLabel: String
    let placeholder: String
    let confirmLabel: String
    let onConfirm: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var isFieldFocused: Bool

    init(
        title: String,
        subtitle: String,
        fieldLabel: String = "Folder Name",
        placeholder: String = "Business Cards",
        initialValue: String = "",
        confirmLabel: String = "Create",
        onConfirm: @escaping (String) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.fieldLabel = fieldLabel
        self.placeholder = placeholder
        self.confirmLabel = confirmLabel
        self.onConfirm = onConfirm
        self._text = State(initialValue: initialValue)
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func submit() {
        guard !trimmedText.isEmpty else { return }
        onConfirm(trimmedText)
        dismiss()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(PocketTypography.cardTitle)
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(fieldLabel)
                    .font(PocketTypography.fieldLabel)
                    .foregroundStyle(.secondary)

                TextField(placeholder, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .font(PocketTypography.control)
                    .focused($isFieldFocused)
                    .onSubmit { submit() }
                    .accessibilityLabel(fieldLabel)
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)

                Button("Cancel") {
                    dismiss()
                }
                .font(PocketTypography.controlMedium)
                .keyboardShortcut(.cancelAction)

                Button(confirmLabel) {
                    submit()
                }
                .font(PocketTypography.controlMedium)
                .buttonStyle(.borderedProminent)
                .disabled(trimmedText.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear {
            isFieldFocused = true
        }
    }
}

// MARK: - Saved QR Folder Gallery View

struct QRFolderGalleryView: View {
    let viewModel: QRCodeViewModel
    let folder: QRFolder
    let onOpenInStudio: (QRSavedQRItem) -> Void
    let onCreateNewQR: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var showRenameFolderSheet: Bool = false
    @State private var itemPendingRename: QRSavedQRItem?
    @State private var showFeedbackToast: Bool = false
    @State private var feedbackToastMessage: String = ""
    @State private var feedbackToastIsError: Bool = false
    @State private var feedbackDismissTask: Task<Void, Never>?

    private let gridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 224, maximum: 280), spacing: 14, alignment: .top)
    ]

    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.22) : Color.white.opacity(0.18)
    }

    private var pillBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    private var otherFolders: [QRFolder] {
        viewModel.folders.filter { $0.id != folder.id }
    }

    private var itemCountLabel: String {
        folder.items.count == 1 ? "1 item" : "\(folder.items.count) items"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            galleryHeader
            Divider()

            if folder.items.isEmpty {
                emptyStateView
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVGrid(columns: gridColumns, spacing: 14) {
                        ForEach(folder.items) { item in
                            QRFolderItemCard(
                                viewModel: viewModel,
                                item: item,
                                otherFolders: otherFolders,
                                onOpen: {
                                    onOpenInStudio(item)
                                },
                                onCopyPNG: {
                                    let copied = viewModel.copySavedQRPNG(item)
                                    presentToast(
                                        copied ? "Copied \"\(item.title)\" PNG" : "Failed to copy PNG",
                                        isError: !copied
                                    )
                                },
                                onRename: {
                                    itemPendingRename = item
                                },
                                onMove: { destinationFolderID in
                                    viewModel.moveSavedQR(
                                        itemID: item.id,
                                        from: folder.id,
                                        to: destinationFolderID
                                    )
                                },
                                onDelete: {
                                    viewModel.deleteSavedQR(itemID: item.id, inFolder: folder.id)
                                }
                            )
                        }
                    }
                    .padding(20)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(toastOverlay)
        .onChange(of: viewModel.latestFeedback) { _, banner in
            guard let banner else { return }
            presentToast(banner.message, isError: banner.isError)
        }
        .onDisappear {
            feedbackDismissTask?.cancel()
            feedbackDismissTask = nil
        }
        .sheet(isPresented: $showRenameFolderSheet) {
            QRNamePromptSheet(
                title: "Rename Folder",
                subtitle: "Update the name for this offline QR folder.",
                fieldLabel: "Folder Name",
                placeholder: "Business Cards",
                initialValue: folder.name,
                confirmLabel: "Save"
            ) { newName in
                viewModel.renameFolder(id: folder.id, newName: newName)
            }
        }
        .sheet(item: $itemPendingRename) { item in
            QRNamePromptSheet(
                title: "Rename Saved QR",
                subtitle: "Give this saved QR code a memorable title.",
                fieldLabel: "Title",
                placeholder: item.entry.displayTitle,
                initialValue: item.title,
                confirmLabel: "Save"
            ) { newTitle in
                viewModel.renameSavedQR(itemID: item.id, inFolder: folder.id, newTitle: newTitle)
            }
        }
    }

    private var galleryHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "folder")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(folder.name)
                    .font(PocketTypography.cardTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(itemCountLabel)
                    .font(PocketTypography.monoMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(pillBackground)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                    )
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Button {
                    showRenameFolderSheet = true
                } label: {
                    Label("Rename", systemImage: "pencil")
                        .font(PocketTypography.controlMedium)
                        .labelStyle(.titleAndIcon)
                }
                .controlSize(.regular)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Rename folder \(folder.name)")

                Button {
                    onCreateNewQR()
                } label: {
                    Label("New QR", systemImage: "qrcode")
                        .font(PocketTypography.controlMedium)
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Create a new QR code in Studio")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(pillBackground)
                    .frame(width: 56, height: 56)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                    )

                Image(systemName: "folder")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 5) {
                Text("No Saved QR Codes Yet")
                    .font(PocketTypography.cardTitle)
                    .foregroundStyle(.primary)

                Text("Create any QR code in QR Code Studio and click Save in the preview toolbar to keep it in \"\(folder.name)\" offline.")
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                onCreateNewQR()
            } label: {
                Label("Open QR Code Studio", systemImage: "qrcode")
                    .font(PocketTypography.controlMedium)
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var toastOverlay: some View {
        VStack(spacing: 0) {
            if showFeedbackToast {
                HStack(spacing: 7) {
                    Image(systemName: feedbackToastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(PocketTypography.controlMedium)
                        .foregroundStyle(feedbackToastIsError ? Color.orange : Color.green)

                    Text(feedbackToastMessage)
                        .font(PocketTypography.controlMedium)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.96))
                )
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.32), radius: 10, x: 0, y: 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 14)
        .allowsHitTesting(false)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: showFeedbackToast)
    }

    private func presentToast(_ message: String, isError: Bool) {
        feedbackDismissTask?.cancel()
        feedbackToastMessage = message
        feedbackToastIsError = isError
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            showFeedbackToast = true
        }
        feedbackDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                showFeedbackToast = false
            }
            feedbackDismissTask = nil
        }
    }
}

private struct QRFolderItemCard: View {
    let viewModel: QRCodeViewModel
    let item: QRSavedQRItem
    let otherFolders: [QRFolder]
    let onOpen: () -> Void
    let onCopyPNG: () -> Void
    let onRename: () -> Void
    let onMove: (UUID) -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var thumbnailImage: NSImage?
    @State private var isHovered: Bool = false
    @State private var didCopyRecently: Bool = false
    @State private var copyResetTask: Task<Void, Never>?

    private var cardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    private var cardBorder: Color {
        if isHovered {
            return colorScheme == .light ? Color.black.opacity(0.32) : Color.white.opacity(0.30)
        }
        return colorScheme == .light ? Color.black.opacity(0.20) : Color.white.opacity(0.16)
    }

    private var previewWellBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.04)
    }

    private var badgeBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.055) : Color.white.opacity(0.085)
    }

    private var hairlineBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.14) : Color.white.opacity(0.14)
    }

    private var useNearestInterpolation: Bool {
        let snapshot = item.entry.designSnapshot
        return snapshot.moduleStyle == .sharp
            && snapshot.finderEyeStyle == .square
            && snapshot.centerMark.type == .none
            && item.entry.captionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var thumbnailCacheKey: String {
        "\(item.id.uuidString)-\(item.updatedAt.timeIntervalSinceReferenceDate)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Crisp QR Thumbnail Preview Well
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(previewWellBackground)

                if let thumbnailImage {
                    let isTransparent = item.entry.designSnapshot.isTransparentBackground
                    ZStack {
                        if isTransparent {
                            QRFolderCheckerboardBackdrop()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }

                        Image(nsImage: thumbnailImage)
                            .interpolation(useNearestInterpolation ? .none : .high)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: isTransparent ? 6 : 3, style: .continuous))
                    }
                    .frame(width: 148, height: 148)
                    .overlay(
                        RoundedRectangle(cornerRadius: isTransparent ? 6 : 3, style: .continuous)
                            .strokeBorder(hairlineBorder, lineWidth: 0.75)
                    )
                } else {
                    Image(systemName: "qrcode")
                        .font(.system(size: 36, weight: .regular))
                        .foregroundStyle(.secondary.opacity(0.6))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 172)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .onTapGesture(count: 2) {
                onOpen()
            }

            // Title & Subtitle
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(item.entry.displaySubtitle)
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            // Template Badge & Formatted Date
            HStack(alignment: .center, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: item.entry.modeSymbolName)
                        .font(.system(size: 10.5, weight: .medium))
                    Text(item.qrType.displayTitle)
                        .font(PocketTypography.meta)
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(badgeBackground)
                .clipShape(Capsule())

                Spacer(minLength: 4)

                Text(item.updatedAt.formatted(date: .abbreviated, time: .omitted))
                    .font(PocketTypography.meta)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            // Primary Open in Studio + Quick Copy PNG Buttons
            HStack(spacing: 7) {
                Button(action: onOpen) {
                    Text("Open in Studio")
                        .font(PocketTypography.fieldLabel)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityLabel("Open \(item.title) in QR Code Studio")

                Button {
                    onCopyPNG()
                    triggerCopyIndicator()
                } label: {
                    Label(
                        didCopyRecently ? "Copied" : "Copy PNG",
                        systemImage: didCopyRecently ? "checkmark" : "doc.on.doc"
                    )
                    .font(PocketTypography.fieldLabel)
                    .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help("Copy PNG to Clipboard")
                .accessibilityLabel("Copy \(item.title) PNG to clipboard")
            }
        }
        .padding(12)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 1)
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .task(id: thumbnailCacheKey) {
            thumbnailImage = viewModel.savedQRThumbnailImage(for: item)
        }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
        .contextMenu {
            Button {
                onOpen()
            } label: {
                Label("Open in Studio", systemImage: "arrow.up.forward.app")
            }

            Button {
                onCopyPNG()
                triggerCopyIndicator()
            } label: {
                Label("Copy PNG", systemImage: "doc.on.doc")
            }

            Divider()

            Button {
                onRename()
            } label: {
                Label("Rename...", systemImage: "pencil")
            }

            if !otherFolders.isEmpty {
                Menu {
                    ForEach(otherFolders) { destination in
                        Button {
                            onMove(destination.id)
                        } label: {
                            Label(destination.name, systemImage: "folder")
                        }
                    }
                } label: {
                    Label("Move to Folder", systemImage: "folder")
                }
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func triggerCopyIndicator() {
        copyResetTask?.cancel()
        didCopyRecently = true
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            didCopyRecently = false
            copyResetTask = nil
        }
    }
}

private struct QRFolderCheckerboardBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let tileSize: CGFloat = 8
            let lightTile = colorScheme == .light ? Color(white: 0.96) : Color(white: 0.22)
            let darkTile = colorScheme == .light ? Color(white: 0.86) : Color(white: 0.16)

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(lightTile))

            let columns = Int(ceil(size.width / tileSize))
            let rows = Int(ceil(size.height / tileSize))
            var darkPath = Path()
            for row in 0..<rows {
                for col in 0..<columns where (row + col).isMultiple(of: 2) {
                    darkPath.addRect(
                        CGRect(
                            x: CGFloat(col) * tileSize,
                            y: CGFloat(row) * tileSize,
                            width: tileSize,
                            height: tileSize
                        )
                    )
                }
            }
            context.fill(darkPath, with: .color(darkTile))
        }
        .accessibilityHidden(true)
    }
}
