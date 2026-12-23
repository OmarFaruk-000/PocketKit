//
//  UnitConverterView+HistoryPopover.swift
//  PocketKit
//

import AppKit
import SwiftUI

private struct HistoryRowFramePreferenceKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct UnitHistoryPopoverView: View {
    @Bindable var viewModel: UnitConverterViewModel
    let onRestore: (ConversionRecord) -> Void
    let onCopyValue: (ConversionRecord) -> Void
    let onCopyEquation: (ConversionRecord) -> Void
    let onRequestDelete: (ConversionRecord) -> Void
    let onRequestBulkDelete: () -> Void
    let onRequestClearAll: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isSearchFocused: Bool
    @State private var isClearHovered: Bool = false
    @State private var lastSelectionAnchorID: UUID?
    @State private var rowFrames: [UUID: CGRect] = [:]
    @State private var isDragSelecting: Bool = false
    @State private var dragInitialSelection: Set<UUID> = []
    @State private var dragTargetSelectState: Bool = true

    private var filteredItems: [ConversionRecord] {
        viewModel.filteredHistory
    }

    private var allFilteredSelected: Bool {
        !filteredItems.isEmpty && filteredItems.allSatisfy { viewModel.selectedHistoryIDs.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            if !viewModel.history.isEmpty || !viewModel.historySearchText.isEmpty {
                searchBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }

            if viewModel.isEditingHistory && !viewModel.history.isEmpty {
                editModeActionBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Divider()
                .opacity(colorScheme == .dark ? 0.5 : 0.7)

            contentSection
        }
        .frame(width: 410)
        .frame(maxHeight: 460)
        .background {
            if viewModel.isEditingHistory && !isSearchFocused && !viewModel.filteredHistory.isEmpty {
                Button("Select All History") {
                    viewModel.selectAllHistory(viewModel.filteredHistory)
                }
                .keyboardShortcut("a", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: viewModel.isEditingHistory) { _, isEditing in
            if !isEditing {
                lastSelectionAnchorID = nil
                rowFrames.removeAll()
                resetDragSelectionState()
            }
        }
        .onChange(of: viewModel.historySearchText) { _, _ in
            let visibleIDs = Set(filteredItems.map(\.id))
            let prunedSelection = viewModel.selectedHistoryIDs.intersection(visibleIDs)
            if viewModel.selectedHistoryIDs != prunedSelection {
                viewModel.selectedHistoryIDs = prunedSelection
            }
            if let anchorID = lastSelectionAnchorID, !visibleIDs.contains(anchorID) {
                lastSelectionAnchorID = nil
            }
            rowFrames = rowFrames.filter { visibleIDs.contains($0.key) }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 8) {
            Text("History")
                .font(PocketTypography.cardTitle)
                .foregroundStyle(.primary)

            Text("\(viewModel.history.count)/\(HistoryStorageService.maxHistoryEntries)")
                .font(PocketTypography.monoMeta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(pillFillColor)
                )
                .overlay(
                    Capsule()
                        .stroke(borderColor, lineWidth: 0.75)
                )

            Spacer(minLength: 8)

            if !viewModel.history.isEmpty {
                Button(viewModel.isEditingHistory ? "Done" : "Edit") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.isEditingHistory.toggle()
                        if !viewModel.isEditingHistory {
                            viewModel.deselectAllHistory()
                        }
                    }
                }
                .font(PocketTypography.controlMedium)
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(action: onRequestClearAll) {
                    Text("Clear")
                        .font(PocketTypography.controlMedium)
                        .foregroundStyle(isClearHovered ? Color.red : Color.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isClearHovered ? Color.red.opacity(colorScheme == .dark ? 0.16 : 0.10) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .onHover { isClearHovered = $0 }
                .help("Clear all conversion history")
            }
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Search history by value, unit, or category...", text: $viewModel.historySearchText)
                .textFieldStyle(.plain)
                .font(PocketTypography.control)
                .focused($isSearchFocused)

            if !viewModel.historySearchText.isEmpty {
                Button {
                    viewModel.historySearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(searchFieldFillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
    }

    // MARK: - Edit Mode Bulk Bar

    private var editModeActionBar: some View {
        HStack(spacing: 8) {
            Button(allFilteredSelected ? "Deselect All" : "Select All") {
                if allFilteredSelected {
                    let filteredIDs = Set(filteredItems.map(\.id))
                    viewModel.selectedHistoryIDs.subtract(filteredIDs)
                } else {
                    viewModel.selectAllHistory(filteredItems)
                }
            }
            .font(PocketTypography.meta)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(filteredItems.isEmpty)

            Spacer(minLength: 8)

            Button(action: onRequestBulkDelete) {
                HStack(spacing: 5) {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Delete Selected (\(viewModel.selectedHistoryIDs.count))")
                        .font(PocketTypography.meta.weight(.semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    Capsule()
                        .fill(
                            viewModel.selectedHistoryIDs.isEmpty
                                ? Color.red.opacity(colorScheme == .dark ? 0.32 : 0.38)
                                : Color.red
                        )
                )
            }
            .buttonStyle(.plain)
            .disabled(viewModel.selectedHistoryIDs.isEmpty)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.028))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(borderColor, lineWidth: 0.75)
        )
    }

    // MARK: - Content

    @ViewBuilder
    private var contentSection: some View {
        if viewModel.history.isEmpty {
            emptyStateView(
                icon: "clock.arrow.circlepath",
                title: "No conversions saved yet",
                message: "Press ⌘S or click Save in the converter to keep conversions here for instant recall.",
                showClearSearch: false
            )
        } else if filteredItems.isEmpty {
            emptyStateView(
                icon: "magnifyingglass",
                title: "No matching history entries",
                message: "Try searching by a different value, unit name, symbol, or category.",
                showClearSearch: true
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filteredItems) { item in
                        UnitHistoryRowCard(
                            item: item,
                            isEditing: viewModel.isEditingHistory,
                            isSelected: viewModel.selectedHistoryIDs.contains(item.id),
                            onTapRow: {
                                if viewModel.isEditingHistory {
                                    handleEditRowTap(item)
                                } else {
                                    onRestore(item)
                                }
                            },
                            onRestore: { onRestore(item) },
                            onCopyValue: { onCopyValue(item) },
                            onCopyEquation: { onCopyEquation(item) },
                            onDelete: { onRequestDelete(item) }
                        )
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: HistoryRowFramePreferenceKey.self,
                                    value: [item.id: proxy.frame(in: .named("unitHistoryListSpace"))]
                                )
                            }
                        )
                    }
                }
                .padding(12)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    editDragSelectionGesture,
                    isEnabled: viewModel.isEditingHistory
                )
                .coordinateSpace(name: "unitHistoryListSpace")
                .onPreferenceChange(HistoryRowFramePreferenceKey.self) { frames in
                    rowFrames = frames
                }
            }
            .frame(maxHeight: 336)
        }
    }

    // MARK: - Edit Mode Multi-Select

    private func handleEditRowTap(_ item: ConversionRecord) {
        isSearchFocused = false
        let items = viewModel.filteredHistory
        if NSEvent.modifierFlags.contains(.shift),
           let anchorID = lastSelectionAnchorID,
           let anchorIndex = items.firstIndex(where: { $0.id == anchorID }),
           let targetIndex = items.firstIndex(where: { $0.id == item.id }) {
            let range = min(anchorIndex, targetIndex)...max(anchorIndex, targetIndex)
            let rangeIDs = items[range].map(\.id)
            viewModel.selectedHistoryIDs.formUnion(rangeIDs)
        } else {
            viewModel.toggleHistorySelection(item.id)
            lastSelectionAnchorID = item.id
        }
    }

    private var editDragSelectionGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("unitHistoryListSpace"))
            .onChanged { value in
                guard viewModel.isEditingHistory else { return }

                if !isDragSelecting {
                    isSearchFocused = false
                    isDragSelecting = true
                    dragInitialSelection = viewModel.selectedHistoryIDs
                    if let startRow = viewModel.filteredHistory.first(where: { item in
                        guard let frame = rowFrames[item.id] else { return false }
                        return frame.contains(value.startLocation)
                    }) {
                        dragTargetSelectState = !dragInitialSelection.contains(startRow.id)
                    } else {
                        dragTargetSelectState = true
                    }
                }

                let minY = min(value.startLocation.y, value.location.y)
                let maxY = max(value.startLocation.y, value.location.y)

                var updatedSelection = dragInitialSelection
                for item in viewModel.filteredHistory {
                    guard let frame = rowFrames[item.id] else { continue }
                    if frame.maxY >= minY && frame.minY <= maxY {
                        if dragTargetSelectState {
                            updatedSelection.insert(item.id)
                        } else {
                            updatedSelection.remove(item.id)
                        }
                    }
                }

                if viewModel.selectedHistoryIDs != updatedSelection {
                    viewModel.selectedHistoryIDs = updatedSelection
                }
            }
            .onEnded { _ in
                resetDragSelectionState()
            }
    }

    private func resetDragSelectionState() {
        isDragSelecting = false
        dragInitialSelection = []
        dragTargetSelectState = true
    }

    private func emptyStateView(
        icon: String,
        title: String,
        message: String,
        showClearSearch: Bool
    ) -> some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                    .frame(width: 44, height: 44)

                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                Text(title)
                    .font(PocketTypography.sectionTitle)
                    .foregroundStyle(.primary)

                Text(message)
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 280)
            }

            if showClearSearch {
                Button("Clear Search") {
                    viewModel.historySearchText = ""
                }
                .font(PocketTypography.meta)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 34)
    }

    // MARK: - Adaptive Styling

    private var pillFillColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
    }

    private var searchFieldFillColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.035)
    }

    private var borderColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.085)
    }
}

// MARK: - History Row Card

private struct UnitHistoryRowCard: View {
    private enum CopyFeedbackKind: Equatable {
        case value
        case equation
    }

    let item: ConversionRecord
    let isEditing: Bool
    let isSelected: Bool
    let onTapRow: () -> Void
    let onRestore: () -> Void
    let onCopyValue: () -> Void
    let onCopyEquation: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false
    @State private var copiedKind: CopyFeedbackKind?
    @State private var copyFeedbackTask: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if isEditing {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.75))
                    .frame(width: 20)
            }

            VStack(alignment: .leading, spacing: 6) {
                topMetaLine
                primaryEquationView
                bottomSubtitleAndActions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9.5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(cardBackgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(cardBorderColor, lineWidth: isSelected && isEditing ? 1.25 : 0.85)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .onTapGesture(perform: onTapRow)
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button("Restore Conversion", systemImage: "arrow.uturn.backward") {
                onRestore()
            }
            Divider()
            Button("Copy Result Value", systemImage: "doc.on.doc") {
                handleCopyValue()
            }
            Button("Copy Full Equation", systemImage: "equal.square") {
                handleCopyEquation()
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                onDelete()
            }
        }
        .onDisappear {
            copyFeedbackTask?.cancel()
        }
    }

    // MARK: - Subviews

    private var topMetaLine: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                if let icon = ConversionCategory(rawValue: item.category)?.icon {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(item.category)
                    .font(PocketTypography.meta)
                    .lineLimit(1)
            }
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.11))
            )

            if item.category == ConversionCategory.digitalStorage.rawValue,
               let storageMode = item.storageModeRawValue,
               !storageMode.isEmpty {
                Text(storageMode)
                    .font(PocketTypography.monoMeta)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.045))
                    )
            }

            Spacer(minLength: 6)

            Text(item.timestamp.formatted(.relative(presentation: .named)))
                .font(PocketTypography.helper)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var primaryEquationView: some View {
        let fromSymbol = Self.extractSymbol(from: item.fromUnit)
        let toSymbol = Self.extractSymbol(from: item.toUnit)

        return Text(
            "\(Text(item.fromValue).foregroundStyle(.primary)) \(Text(fromSymbol).font(PocketTypography.controlMedium).foregroundStyle(.secondary)) \(Text("→").foregroundStyle(.tertiary)) \(Text(item.toValue).foregroundStyle(.primary)) \(Text(toSymbol).font(PocketTypography.controlMedium).foregroundStyle(.secondary))"
        )
        .font(PocketTypography.controlMedium.weight(.semibold))
        .monospacedDigit()
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var bottomSubtitleAndActions: some View {
        let fromName = Self.extractFullUnitName(from: item.fromUnit)
        let toName = Self.extractFullUnitName(from: item.toUnit)

        return HStack(alignment: .center, spacing: 6) {
            Text("\(fromName) → \(toName)")
                .font(PocketTypography.helper)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 6)

            if !isEditing {
                HStack(spacing: 3) {
                    UnitHistoryIconButton(
                        systemName: copiedKind == .value ? "checkmark" : "doc.on.doc",
                        tint: copiedKind == .value ? .green : .secondary,
                        hoverTint: copiedKind == .value ? .green : .primary,
                        isDestructive: false,
                        helpText: copiedKind == .value ? "Value copied" : "Copy result value",
                        action: handleCopyValue
                    )

                    UnitHistoryIconButton(
                        systemName: copiedKind == .equation ? "checkmark" : "equal.square",
                        tint: copiedKind == .equation ? .green : .secondary,
                        hoverTint: copiedKind == .equation ? .green : .primary,
                        isDestructive: false,
                        helpText: copiedKind == .equation ? "Equation copied" : "Copy full equation",
                        action: handleCopyEquation
                    )

                    UnitHistoryIconButton(
                        systemName: "trash",
                        tint: .secondary,
                        hoverTint: .red,
                        isDestructive: true,
                        helpText: "Delete history entry",
                        action: onDelete
                    )
                }
            }
        }
    }

    // MARK: - Actions & Feedback

    private func handleCopyValue() {
        onCopyValue()
        triggerCopyFeedback(.value)
    }

    private func handleCopyEquation() {
        onCopyEquation()
        triggerCopyFeedback(.equation)
    }

    private func triggerCopyFeedback(_ kind: CopyFeedbackKind) {
        copyFeedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) {
            copiedKind = kind
        }
        copyFeedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                if copiedKind == kind {
                    copiedKind = nil
                }
            }
        }
    }

    // MARK: - Colors & Parsing Helpers

    private var cardBackgroundColor: Color {
        if isEditing && isSelected {
            return Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.11)
        }
        if isHovered {
            return colorScheme == .dark ? Color.white.opacity(0.095) : Color.black.opacity(0.055)
        }
        return colorScheme == .dark ? Color.white.opacity(0.048) : Color.black.opacity(0.026)
    }

    private var cardBorderColor: Color {
        if isEditing && isSelected {
            return Color.accentColor.opacity(0.55)
        }
        if isHovered {
            return colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14)
        }
        return colorScheme == .dark ? Color.white.opacity(0.095) : Color.black.opacity(0.075)
    }

    private static func extractSymbol(from rawUnit: String) -> String {
        let trimmed = rawUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"),
              let openParenIndex = trimmed.lastIndex(of: "("),
              openParenIndex < trimmed.index(before: trimmed.endIndex) else {
            return trimmed
        }

        let start = trimmed.index(after: openParenIndex)
        let end = trimmed.index(before: trimmed.endIndex)
        let extracted = trimmed[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        return extracted.isEmpty ? trimmed : extracted
    }

    private static func extractFullUnitName(from rawUnit: String) -> String {
        let trimmed = rawUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"),
              let openParenIndex = trimmed.lastIndex(of: "(") else {
            return trimmed
        }

        let namePart = trimmed[..<openParenIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        return namePart.isEmpty ? trimmed : namePart
    }
}

// MARK: - Compact Inline Action Button

private struct UnitHistoryIconButton: View {
    let systemName: String
    let tint: Color
    let hoverTint: Color
    let isDestructive: Bool
    let helpText: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isHovered ? hoverTint : tint)
                .frame(width: 24, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hoverBackgroundColor)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }

    private var hoverBackgroundColor: Color {
        guard isHovered else { return .clear }
        if isDestructive {
            return Color.red.opacity(colorScheme == .dark ? 0.18 : 0.11)
        }
        return colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.065)
    }
}
