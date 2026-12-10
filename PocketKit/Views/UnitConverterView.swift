//
//  UnitConverterView.swift
//  PocketKit
//

import SwiftUI

struct UnitConverterView: View {
    @State private var viewModel = UnitConverterViewModel()
    @State private var history: [ConversionRecord] = []
    @State private var showFeedback: Bool = false
    @State private var feedbackMessage: String = ""
    @State private var feedbackIsError: Bool = false
    private let historyService = HistoryStorageService.shared

    var body: some View {
        // ZStack is used ONLY here, at the outermost root, for the floating toast.
        ZStack(alignment: .bottom) {
            GeometryReader { geometry in
                let detailWidth = geometry.size.width

                if detailWidth >= 860 {
                    // Wide: converter on the left, Recent sidebar on the right.
                    HStack(spacing: 0) {
                        mainConverterScroll(includeHistoryBelow: false)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        Divider()

                        HistorySidebar(history: history, onDelete: deleteHistoryItem, onLoad: loadHistoryItem)
                            .frame(width: 260)
                            .background(Color(nsColor: .windowBackgroundColor))
                    }
                } else {
                    // Narrow (< 860): single vertical scroll, Recent below the grid.
                    mainConverterScroll(includeHistoryBelow: true)
                }
            }

            if showFeedback {
                Text(feedbackMessage)
                    .font(.system(size: 13, weight: .medium))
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
        .onAppear(perform: loadHistory)
    }

    // MARK: - Main scrollable column (strict vertical stack, zero overlap)

    private func mainConverterScroll(includeHistoryBelow: Bool = false) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                categoryBar
                heroInputCard
                equivalentGrid

                if includeHistoryBelow && !history.isEmpty {
                    StackedHistorySection(history: history, onDelete: deleteHistoryItem, onLoad: loadHistoryItem)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Category bar

    private var categoryBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(UnitCategory.allCases) { category in
                            Button {
                                viewModel.selectedCategory = category
                            } label: {
                                Text(category.rawValue)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(viewModel.selectedCategory == category ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
                                    .foregroundColor(viewModel.selectedCategory == category ? .white : .primary)
                                    .cornerRadius(8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(category.rawValue) category")
                        }
                    }
                    .padding(.vertical, 2)
                }

                if viewModel.selectedCategory == .digitalStorage {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach([DigitalStorageMode.siDecimal, DigitalStorageMode.binaryIEC], id: \.self) { mode in
                                Button {
                                    viewModel.digitalStorageMode = mode
                                } label: {
                                    Text(mode == .siDecimal ? "SI (1000)" : "IEC (1024)")
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(viewModel.digitalStorageMode == mode ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
                                        .foregroundColor(viewModel.digitalStorageMode == mode ? .white : .primary)
                                        .cornerRadius(6)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            TextField("Filter units...", text: $viewModel.filterText)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(nsColor: .textBackgroundColor))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
                )
                .accessibilityLabel("Filter units")
        }
    }

    // MARK: - Hero input card

    private var heroInputCard: some View {
        // No GeometryReader: the card sizes to its content. Row 4 adapts via
        // ViewThatFits below, so the card never needs a fixed height.
        VStack(alignment: .leading, spacing: 14) {
                // Row 1: caption + trailing source picker (SI/IEC lives in the category bar)
                HStack(spacing: 12) {
                    Text("CONVERT FROM")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer()

                    sourceUnitPicker
                }

                // Row 2: large numeric input + Clear + Copy
                HStack(spacing: 10) {
                    TextField("0.0", text: $viewModel.fromValueString)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
                        )
                        .accessibilityLabel("Input value")

                    Button {
                        viewModel.fromValueString = "0"
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear input")

                    Button {
                        PasteboardHelper.copy(text: viewModel.fromValueString)
                        showFeedback(message: "Copied value", isError: false)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copy input value")
                }

                // Row 3: horizontally scrollable preset pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach([1, 5, 10, 100, 1024], id: \.self) { val in
                            Button(val == 1024 ? "1,024" : "\(val)") {
                                viewModel.fromValueString = "\(val)"
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("Set value to \(val)")
                        }
                    }
                    .padding(.vertical, 2)
                }

                // Row 4: precision + Save to History — side by side when it fits,
                // stacked otherwise (no GeometryReader / fixed-height card).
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
        .background(AdaptiveCardBackground())
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sourceUnitPicker: some View {
        Picker("", selection: $viewModel.fromUnitIndex) {
            ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                Text(viewModel.currentUnits[index].name).tag(index)
            }
        }
        .pickerStyle(.menu)
        .frame(minWidth: 140)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
        .accessibilityLabel("Source unit")
    }

    private var precisionPicker: some View {
        HStack(spacing: 8) {
            Text("Precision")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Picker("Precision", selection: $viewModel.decimalPrecision) {
                ForEach([2, 4, 6, 8], id: \.self) { prec in
                    Text("\(prec)").tag(prec)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 190)
            .accessibilityLabel("Decimal precision")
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
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.regular)
        .accessibilityLabel("Save conversion to history")
    }

    // MARK: - Equivalent values grid

    private var equivalentGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 200, maximum: 360), spacing: 12)],
            spacing: 12
        ) {
            ForEach(viewModel.allConversions.filter { viewModel.filterText.isEmpty || $0.name.localizedCaseInsensitiveContains(viewModel.filterText) }) { conversion in
                UnitResultCard(
                    conversion: conversion,
                    fromUnit: viewModel.fromUnit,
                    onUse: { useConversion(conversion) },
                    onCopy: {
                        PasteboardHelper.copy(text: conversion.value)
                        showFeedback(message: "Copied \(conversion.value)", isError: false)
                    }
                )
            }
        }
    }

    private func useConversion(_ conversion: ConvertedValue) {
        if let index = viewModel.currentUnits.firstIndex(where: { $0.name == conversion.name }) {
            viewModel.fromUnitIndex = index
            viewModel.fromValueString = conversion.value
            showFeedback(message: "Using \(conversion.name)", isError: false)
        }
    }

    // MARK: - Feedback / history plumbing

    private func loadHistoryItem(_ item: ConversionRecord) {
        viewModel.loadFromHistory(item)
        if selectedIsDigitalStorage { /* mode already correct */ }
        showFeedback(message: "Loaded \(item.fromValue) \(item.fromUnit)", isError: false)
    }
    private var selectedIsDigitalStorage: Bool { viewModel.selectedCategory == .digitalStorage }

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

// MARK: - History sidebar (wide layout only)

private struct HistorySidebar: View {
    let history: [ConversionRecord]
    let onDelete: (ConversionRecord) -> Void
    let onLoad: (ConversionRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Recent")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            if history.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 24))
                        .foregroundColor(.secondary)
                    Text("No history yet")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(history) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(item.fromValue) \(item.fromUnit) → \(item.toValue) \(item.toUnit)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                        Text(item.category)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onTapGesture { onLoad(item) }
                    .help("Load this conversion")
                    .accessibilityLabel("Load \(item.fromValue) \(item.fromUnit) to \(item.toValue) \(item.toUnit)")
                    .swipeActions {
                        Button(role: .destructive, action: { onDelete(item) }) {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Stacked history (narrow layout, below the grid)

private struct StackedHistorySection: View {
    let history: [ConversionRecord]
    let onDelete: (ConversionRecord) -> Void
    let onLoad: (ConversionRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent")
                .font(.headline)

            LazyVStack(spacing: 6) {
                ForEach(history.prefix(10)) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(item.fromValue) \(item.fromUnit) → \(item.toValue) \(item.toUnit)")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .lineLimit(1)
                            Text(item.category)
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive, action: { onDelete(item) }) {
                            Image(systemName: "trash")
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete history item")
                    }
                    .padding(10)
                    .background(AdaptiveCardBackground())
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { onLoad(item) }
                    .help("Load this conversion")
                    .accessibilityLabel("Load \(item.fromValue) \(item.fromUnit) to \(item.toValue) \(item.toUnit)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Unit result card

private struct UnitResultCard: View {
    let conversion: ConvertedValue
    let fromUnit: NamedDimension
    let onUse: () -> Void
    let onCopy: () -> Void

    private var symbol: String {
        guard let open = conversion.name.firstIndex(of: "("),
              let close = conversion.name.lastIndex(of: ")"),
              open < close else { return "" }
        return String(conversion.name[conversion.name.index(after: open)..<close])
    }

    private var displayName: String {
        if let range = conversion.name.range(of: " (", options: .backwards) {
            return String(conversion.name[..<range.lowerBound])
        }
        return conversion.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top row: unit name + symbol badge
            HStack(spacing: 8) {
                Text(displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                if !symbol.isEmpty {
                    Text(symbol)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12))
                        .cornerRadius(4)
                        .lineLimit(1)
                }
            }

            // Middle row: converted value
            Text(conversion.value.isEmpty ? "—" : conversion.value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            // Bottom row: full unit rate + Use / Copy
            HStack(spacing: 8) {
                Text("1 \(fromUnit.name) = \(conversion.value) \(conversion.name)")
                    .font(.system(size: 11))
                    .foregroundColor(Color(nsColor: .tertiaryLabelColor))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer()

                Button {
                    onCopy()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Copy value")
                .accessibilityLabel("Copy \(conversion.name) value")

                Button("Use", action: onUse)
                    .buttonStyle(.plain)
                    .font(.caption)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Use \(conversion.name) as source")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AdaptiveCardBackground())
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Result card for \(conversion.name)")
    }
}

#Preview {
    UnitConverterView()
        .frame(width: 1000, height: 700)
}
