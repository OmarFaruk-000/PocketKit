//
//  UnitConverterView.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import SwiftUI
import AppKit

struct UnitConverterView: View {
    @State private var viewModel = UnitConverterViewModel()
    @State private var inputText: String = "1"
    @State private var lastValidInput: String = "1"
    @State private var showInvalidInputAlert: Bool = false
    @State private var history: [ConversionRecord] = []
    @State private var showFeedback: Bool = false
    @State private var feedbackMessage: String = ""
    @State private var feedbackIsError: Bool = false
    @State private var copiedHistoryID: UUID?
    @State private var pendingDeleteEntry: ConversionRecord?
    @State private var showDeleteConfirmation: Bool = false
    @State private var showClearConfirmation: Bool = false
    @State private var showBulkDeleteConfirmation: Bool = false
    private let historyService = HistoryStorageService.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geometry in
                let detailWidth = geometry.size.width
                let showSideHistory = detailWidth >= 1000
                let contentWidth = showSideHistory ? detailWidth - 281 : detailWidth
                let horizontalPadding: CGFloat = contentWidth >= 820 ? 24 : 16

                if showSideHistory {
                    HStack(spacing: 0) {
                        mainConverterScroll(
                            includeHistoryBelow: false,
                            horizontalPadding: horizontalPadding
                        )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        Divider()

                        HistorySidebar(
                            history: $history,
                            viewModel: viewModel,
                            copiedHistoryID: $copiedHistoryID,
                            onDelete: { item in
                                pendingDeleteEntry = item
                                showDeleteConfirmation = true
                            },
                            onClear: { showClearConfirmation = true },
                            onBulkDelete: { showBulkDeleteConfirmation = true },
                            onLoad: loadHistoryItem
                        )
                            .frame(width: 280)
                            .background(Color(nsColor: .windowBackgroundColor))
                    }
                } else {
                    mainConverterScroll(
                        includeHistoryBelow: true,
                        horizontalPadding: horizontalPadding
                    )
                }
            }

            if showFeedback {
                Text(feedbackMessage)
                    .font(PocketTypography.controlMedium)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(feedbackIsError ? Color.red.opacity(0.9) : Color(nsColor: .controlBackgroundColor))
                    .foregroundColor(feedbackIsError ? .white : .primary)
                    .cornerRadius(8)
                    .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: showFeedback)
        .onAppear {
            loadHistory()
            syncInputFromViewModel(viewModel.fromValueString)
        }
        .onChange(of: viewModel.fromValueString) { _, newValue in
            syncInputFromViewModel(newValue)
        }
        .alert("Numbers Only", isPresented: $showInvalidInputAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Enter digits (0–9), a decimal point (.), a minus sign (-), or 'e' for scientific notation.")
        }
        .alert(Text("Delete This Calculation?"), isPresented: $showDeleteConfirmation, actions: {
            Button("Delete", role: .destructive) {
                if let item = pendingDeleteEntry { deleteHistoryItem(item) }
            }
            Button("Cancel", role: .cancel) {}
        }, message: { Text("This entry will be permanently removed from your conversion history.") })
        .alert("Clear History?", isPresented: $showClearConfirmation, actions: {
            Button("Clear History", role: .destructive) {
                history.removeAll()
                historyService.saveHistory(history)
            }
            Button("Cancel", role: .cancel) {}
        }, message: { Text("All calculations will be deleted. This action cannot be undone.") })
        .alert(Text(viewModel.selectedHistoryIDs.count == 1 ? "Delete 1 Calculation?" : "Delete \(viewModel.selectedHistoryIDs.count) Calculations?"), isPresented: $showBulkDeleteConfirmation, actions: {
            Button("Delete", role: .destructive) {
                history.removeAll { viewModel.selectedHistoryIDs.contains($0.id) }
                historyService.saveHistory(history)
                viewModel.selectedHistoryIDs.removeAll()
                viewModel.isEditingHistory = false
            }
            Button("Cancel", role: .cancel) {}
        }, message: { Text(viewModel.selectedHistoryIDs.count == 1 ? "This entry will be permanently removed from your conversion history." : "This will permanently remove the selected entries from your conversion history.") })
    }

    private func mainConverterScroll(includeHistoryBelow: Bool = false, horizontalPadding: CGFloat = 24) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                categoryBar
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, 16)
                heroInputCard
                    .padding(.horizontal, horizontalPadding)
                equivalentGrid
                    .padding(.horizontal, horizontalPadding)

                if includeHistoryBelow && !history.isEmpty {
                    StackedHistorySection(
                        history: $history,
                        viewModel: viewModel,
                        copiedHistoryID: $copiedHistoryID,
                        onDelete: { item in
                            pendingDeleteEntry = item
                            showDeleteConfirmation = true
                        },
                        onClear: { showClearConfirmation = true },
                        onBulkDelete: { showBulkDeleteConfirmation = true },
                        onLoad: loadHistoryItem
                    )
                    .padding(.horizontal, horizontalPadding)
                }
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var categoryBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                LiquidGlassSegmentedControl(
                    selection: $viewModel.selectedCategory,
                    items: ConversionCategory.allCases,
                    controlSize: .regular,
                    label: { $0.rawValue }
                )
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Unit Category")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            TextField("Filter units...", text: Binding(
                get: { viewModel.searchText },
                set: { viewModel.searchText = $0 }
            ))
            .font(PocketTypography.control)
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(nsColor: .textBackgroundColor))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
        }
    }

    private var heroInputCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("CONVERT FROM")
                    .font(PocketTypography.fieldLabel)
                    .tracking(0.4)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer()
                sourceUnitPicker
            }

            if viewModel.selectedCategory == .digitalStorage {
                HStack(spacing: 12) {
                    Text("Storage Standard")
                        .font(PocketTypography.fieldLabel)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    Picker("Storage Standard", selection: $viewModel.digitalStorageMode) {
                        Text("SI (1000)").tag(DigitalStorageMode.siDecimal)
                        Text("IEC (1024)").tag(DigitalStorageMode.binaryIEC)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 164)
                    .controlSize(.regular)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    TextField("0.0", text: $inputText)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
                        .onChange(of: inputText) { _, newValue in
                            handleUserInputChange(newValue)
                        }

                    Button { viewModel.fromValueString = "0" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        PasteboardHelper.copy(text: viewModel.fromValueString)
                        showFeedback(message: "Copied value", isError: false)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 15))
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                }

                if viewModel.isBelowAbsoluteZero {
                    Text("Below absolute zero (-273.15 °C / 0 K) — physically impossible temperature")
                        .font(PocketTypography.helper)
                        .foregroundColor(.orange)
                        .padding(.leading, 4)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    precisionPicker
                    Spacer()
                    saveToHistoryButton
                }
                VStack(alignment: .leading, spacing: 10) {
                    precisionPicker
                    saveToHistoryButton
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    private var sourceUnitPicker: some View {
        Picker("", selection: $viewModel.fromUnitIndex) {
            ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                Text(viewModel.currentUnits[index].name).tag(index)
            }
        }
        .font(PocketTypography.control)
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(minWidth: 148)
    }

    private var precisionPicker: some View {
        HStack(spacing: 10) {
            Text("Precision")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .font(PocketTypography.fieldLabel)
                .foregroundColor(.secondary)

            Picker("Precision", selection: $viewModel.decimalPrecision) {
                ForEach([2, 4, 6, 8], id: \.self) { prec in
                    Text("\(prec)").tag(prec)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 148)
        }
    }

    private var saveToHistoryButton: some View {
        Button {
            guard let record = viewModel.makeRecord() else {
                showFeedback(message: "Nothing to save", isError: true)
                return
            }
            history.insert(record, at: 0)
            historyService.saveHistory(history)
            showFeedback(message: "Saved to history", isError: false)
        } label: {
            Text("Save to History")
                .font(PocketTypography.controlMedium)
        }
        .buttonStyle(.borderedProminent)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var equivalentGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 204, maximum: 360), spacing: 12)],
            spacing: 12
        ) {
            ForEach(viewModel.allConversions.filter { viewModel.searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(viewModel.searchText) }) { conversion in
                UnitResultCard(
                    conversion: conversion,
                    fromUnit: viewModel.fromUnit,
                    onUse: {
                        if let index = viewModel.currentUnits.firstIndex(where: { $0.name == conversion.name }) {
                            viewModel.fromUnitIndex = index
                            viewModel.fromValueString = conversion.value.replacingOccurrences(of: ",", with: "")
                        }
                    },
                    onCopy: {
                        PasteboardHelper.copy(text: conversion.value)
                        showFeedback(message: "Copied \(conversion.value)", isError: false)
                    }
                )
            }
        }
    }

    private func loadHistoryItem(_ item: ConversionRecord) {
        viewModel.loadFromHistory(item)
        let normalized = viewModel.fromValueString.replacingOccurrences(of: ",", with: "")
        if normalized != viewModel.fromValueString {
            viewModel.fromValueString = normalized
        }
        syncInputFromViewModel(viewModel.fromValueString)
        showFeedback(message: "Loaded \(item.fromValue) \(item.fromUnit)", isError: false)
    }

    private func handleUserInputChange(_ newValue: String) {
        // Ignore no-op updates caused by programmatic syncs or invalid-edit restoration.
        if newValue == lastValidInput {
            return
        }

        if Self.isValidNumericInput(newValue) {
            lastValidInput = newValue
            if viewModel.fromValueString != newValue {
                viewModel.fromValueString = newValue
            }
        } else {
            inputText = lastValidInput
            NSSound.beep()
            if !showInvalidInputAlert {
                showInvalidInputAlert = true
            }
        }
    }

    private func syncInputFromViewModel(_ value: String) {
        let normalized = value.replacingOccurrences(of: ",", with: "")
        if lastValidInput != normalized {
            lastValidInput = normalized
        }
        if inputText != normalized {
            inputText = normalized
        }
    }

    /// Validates numeric editing inputs: empty, optional leading `-`, ASCII digits `0-9`,
    /// at most one `.` before any exponent, and optional scientific notation (`e`/`E` after
    /// at least one digit, optionally followed by a single `+` or `-` and digits).
    private static func isValidNumericInput(_ text: String) -> Bool {
        if text.isEmpty { return true }

        var hasMantissaDigit = false
        var hasDecimalPoint = false
        var hasExponent = false
        var hasExponentSign = false
        var hasExponentDigit = false

        for (index, scalar) in text.unicodeScalars.enumerated() {
            switch scalar {
            case "0"..."9":
                if hasExponent {
                    hasExponentDigit = true
                } else {
                    hasMantissaDigit = true
                }

            case ".":
                if hasDecimalPoint || hasExponent {
                    return false
                }
                hasDecimalPoint = true

            case "-":
                if index == 0 {
                    continue
                } else if hasExponent && !hasExponentSign && !hasExponentDigit {
                    hasExponentSign = true
                } else {
                    return false
                }

            case "+":
                if hasExponent && !hasExponentSign && !hasExponentDigit {
                    hasExponentSign = true
                } else {
                    return false
                }

            case "e", "E":
                if hasExponent || !hasMantissaDigit {
                    return false
                }
                hasExponent = true

            default:
                return false
            }
        }

        return true
    }

    private func deleteHistoryItem(_ item: ConversionRecord) {
        history.removeAll(where: { $0.id == item.id })
        historyService.saveHistory(history)
    }

    private func loadHistory() {
        history = historyService.loadHistory()
    }

    private func showFeedback(message: String, isError: Bool) {
        feedbackMessage = message
        feedbackIsError = isError
        withAnimation { showFeedback = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation { showFeedback = false }
        }
    }
}

private struct HistorySidebar: View {
    @Binding var history: [ConversionRecord]
    var viewModel: UnitConverterViewModel
    @Binding var copiedHistoryID: UUID?
    let onDelete: (ConversionRecord) -> Void
    let onClear: () -> Void
    let onBulkDelete: () -> Void
    let onLoad: (ConversionRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent")
                    .font(PocketTypography.cardTitle)
                Spacer()
                if !history.isEmpty {
                    if viewModel.isEditingHistory {
                        Button("Done") { viewModel.isEditingHistory = false; viewModel.deselectAllHistory() }
                            .font(PocketTypography.controlMedium)
                    } else {
                        Button("Edit") { viewModel.isEditingHistory = true }
                            .font(PocketTypography.controlMedium)
                        Button("Clear") { onClear() }
                            .font(PocketTypography.controlMedium)
                    }
                }
            }
            .padding(16)

            if viewModel.isEditingHistory {
                HStack {
                    Button(viewModel.selectedHistoryIDs.count == history.count ? "Deselect All" : "Select All") {
                        if viewModel.selectedHistoryIDs.count == history.count { viewModel.deselectAllHistory() }
                        else { viewModel.selectAllHistory(history) }
                    }
                    .font(PocketTypography.fieldLabel)
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)

                    Spacer()

                    let count = viewModel.selectedHistoryIDs.count
                    Button("Delete Selected (\(count))") {
                        onBulkDelete()
                    }
                    .disabled(count == 0)
                    .font(PocketTypography.fieldLabel)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(count > 0 ? Color.red : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(count > 0 ? Color.white : Color.secondary)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            List(history) { item in
                historyRow(item)
            }
            .listStyle(.sidebar)
        }
    }

    private func historyRow(_ item: ConversionRecord) -> some View {
        HStack(spacing: 12) {
            if viewModel.isEditingHistory {
                Button { viewModel.toggleHistorySelection(item.id) } label: {
                    Image(systemName: viewModel.selectedHistoryIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(viewModel.selectedHistoryIDs.contains(item.id) ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(item.fromValue) \(extractSymbol(from: item.fromUnit))  →  \(item.toValue) \(extractSymbol(from: item.toUnit))")
                    .font(PocketTypography.controlMedium.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text("\(cleanUnitName(item.fromUnit)) to \(cleanUnitName(item.toUnit))")
                    .font(PocketTypography.helper)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if !viewModel.isEditingHistory {
                if copiedHistoryID == item.id {
                    Image(systemName: "checkmark").foregroundColor(.green)
                } else {
                    Button {
                        PasteboardHelper.copy(text: item.toValue)
                        copiedHistoryID = item.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { copiedHistoryID = nil }
                    } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain)

                    Button { onDelete(item) } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .onTapGesture { if !viewModel.isEditingHistory { onLoad(item) } else { viewModel.toggleHistorySelection(item.id) } }
        .contextMenu {
            Button("Restore Conversion") { onLoad(item) }
            Button("Copy Converted Value") { PasteboardHelper.copy(text: item.toValue) }
            Button("Delete") { onDelete(item) }
        }
    }

    private func extractSymbol(from name: String) -> String {
        if let open = name.firstIndex(of: "("),
           let close = name.lastIndex(of: ")"),
           open < close {
            return String(name[name.index(after: open)..<close])
        }
        return ""
    }

    private func cleanUnitName(_ name: String) -> String {
        if let range = name.range(of: " (", options: .backwards) {
            return String(name[..<range.lowerBound])
        }
        return name
    }
}

private struct StackedHistorySection: View {
    @Binding var history: [ConversionRecord]
    var viewModel: UnitConverterViewModel
    @Binding var copiedHistoryID: UUID?
    let onDelete: (ConversionRecord) -> Void
    let onClear: () -> Void
    let onBulkDelete: () -> Void
    let onLoad: (ConversionRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent")
                    .font(PocketTypography.cardTitle)
                Spacer()
                if !history.isEmpty {
                    if viewModel.isEditingHistory {
                        Button("Done") { viewModel.isEditingHistory = false; viewModel.deselectAllHistory() }
                            .font(PocketTypography.controlMedium)
                    } else {
                        Button("Edit") { viewModel.isEditingHistory = true }
                            .font(PocketTypography.controlMedium)
                        Button("Clear") { onClear() }
                            .font(PocketTypography.controlMedium)
                    }
                }
            }
            .padding(.horizontal, 14)

            if viewModel.isEditingHistory {
                HStack {
                    Button(viewModel.selectedHistoryIDs.count == history.count ? "Deselect All" : "Select All") {
                        if viewModel.selectedHistoryIDs.count == history.count { viewModel.deselectAllHistory() }
                        else { viewModel.selectAllHistory(history) }
                    }
                    .font(PocketTypography.fieldLabel)
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)

                    Spacer()

                    let count = viewModel.selectedHistoryIDs.count
                    Button("Delete Selected (\(count))") {
                        onBulkDelete()
                    }
                    .disabled(count == 0)
                    .font(PocketTypography.fieldLabel)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(count > 0 ? Color.red : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(count > 0 ? Color.white : Color.secondary)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
            }

            ForEach(history.prefix(10)) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(item.fromValue) \(extractSymbol(from: item.fromUnit))  →  \(item.toValue) \(extractSymbol(from: item.toUnit))")
                            .font(PocketTypography.controlMedium.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Text("\(cleanUnitName(item.fromUnit)) to \(cleanUnitName(item.toUnit))")
                            .font(PocketTypography.helper)
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if !viewModel.isEditingHistory {
                        Button { onDelete(item) } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                    } else {
                        Button { viewModel.toggleHistorySelection(item.id) } label: {
                            Image(systemName: viewModel.selectedHistoryIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 9)
                .padding(.horizontal, 14)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
                .contentShape(Rectangle())
                .onTapGesture { if !viewModel.isEditingHistory { onLoad(item) } else { viewModel.toggleHistorySelection(item.id) } }
                .contextMenu {
                    Button("Restore Conversion") { onLoad(item) }
                    Button("Copy Converted Value") { PasteboardHelper.copy(text: item.toValue) }
                    Button("Delete") { onDelete(item) }
                }
            }
        }
    }

    private func extractSymbol(from name: String) -> String {
        if let open = name.firstIndex(of: "("),
           let close = name.lastIndex(of: ")"),
           open < close {
            return String(name[name.index(after: open)..<close])
        }
        return ""
    }

    private func cleanUnitName(_ name: String) -> String {
        if let range = name.range(of: " (", options: .backwards) {
            return String(name[..<range.lowerBound])
        }
        return name
    }
}

private struct UnitResultCard: View {
    let conversion: ConvertedValue
    let fromUnit: NamedDimension
    let onUse: () -> Void
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(conversion.name)
                .font(PocketTypography.fieldLabel)
                .foregroundStyle(.secondary)
            Text(conversion.value)
                .font(.title2.bold().monospacedDigit())
            HStack(spacing: 8) {
                Button("Copy", action: onCopy)
                    .font(PocketTypography.controlMedium)
                Button("Use", action: onUse)
                    .font(PocketTypography.controlMedium)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        )
    }
}
