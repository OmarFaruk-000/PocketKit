//
//  UnitConverterView.swift
//  PocketKit
//

import SwiftUI

struct UnitConverterView: View {
    @State private var viewModel = UnitConverterViewModel()
    @AppStorage("conversion_history_data") private var historyData: Data = Data()
    @State private var history: [ConversionRecord] = []
    @State private var swapRotation: Double = 0

    var body: some View {
        HSplitView {
            // Main Converter Section
            VStack(spacing: 0) {
                // Category Picker in Header
                Picker("", selection: $viewModel.selectedCategory) {
                    ForEach(UnitCategory.allCases) { category in
                        Label(category.rawValue, systemImage: category.icon).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                .padding()
                .background(Color(nsColor: .windowBackgroundColor))

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        // Hero Input Card
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Convert From")
                                    .font(.headline)
                                Spacer()
                                Picker("", selection: $viewModel.fromUnitIndex) {
                                    ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                                        Text(viewModel.currentUnits[index].name).tag(index)
                                    }
                                }
                                .controlSize(.small)
                            }

                            HStack {
                                TextField("0.0", text: $viewModel.fromValueString)
                                    .font(.system(size: 36, weight: .bold, design: .monospaced))
                                    .textFieldStyle(.plain)
                                    .monospacedDigit()

                                Button(action: {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                                        swapRotation += 180
                                        viewModel.swapUnits()
                                    }
                                }) {
                                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                                        .font(.title)
                                        .rotationEffect(.degrees(swapRotation))
                                }
                                .buttonStyle(.plain)
                                .foregroundColor(.accentColor)
                            }

                            HStack {
                                Button(action: recordConversion) {
                                    Label("Save to History", systemImage: "clock.arrow.circlepath")
                                }
                                .buttonStyle(.bordered)
                                .disabled(viewModel.fromValueString.isEmpty)

                                Spacer()

                                CopyButton(textToCopy: viewModel.fromValueString, imageToCopy: nil, label: "Copy")
                                    .controlSize(.small)
                                    .fixedSize()
                            }
                        }
                        .padding(20)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .cornerRadius(14)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.1), lineWidth: 1))

                        // Live Equivalent Grid
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Equivalent Values")
                                .font(.headline)
                                .foregroundColor(.secondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))], spacing: 12) {
                                ForEach(viewModel.allConversions) { conversion in
                                    UnitResultCard(conversion: conversion)
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .frame(minWidth: 450, maxWidth: .infinity, maxHeight: .infinity)

            // History Sidebar
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Recent")
                        .font(.headline)
                    Spacer()
                    if !history.isEmpty {
                        Button(action: clearHistory) {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if history.isEmpty {
                    VStack {
                        Spacer()
                        ContentUnavailableView("No History", systemImage: "clock", description: Text("Saved conversions appear here."))
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(history) { item in
                            HistoryRow(item: item) {
                                deleteHistoryItem(item)
                            }
                        }
                    }
                    .listStyle(.inset)
                }
            }
            .padding()
            .frame(minWidth: 250, maxWidth: 300, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .onAppear(perform: loadHistory)
    }

    private func recordConversion() {
        guard let record = viewModel.makeRecord() else { return }
        history.insert(record, at: 0)
        if history.count > 30 {
            history = Array(history.prefix(30))
        }
        saveHistory()
    }

    private func deleteHistoryItem(_ item: ConversionRecord) {
        history.removeAll(where: { $0.id == item.id })
        saveHistory()
    }

    private func saveHistory() {
        if let encoded = try? JSONEncoder().encode(history) {
            historyData = encoded
        }
    }

    private func loadHistory() {
        if let decoded = try? JSONDecoder().decode([ConversionRecord].self, from: historyData) {
            history = decoded
        }
    }

    private func clearHistory() {
        history.removeAll()
        historyData = Data()
    }
}

struct HistoryRow: View {
    let item: ConversionRecord
    let onDelete: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("\(item.fromValue) \(item.fromUnit) → \(item.toValue) \(item.toUnit)")
                    .font(.system(.caption, design: .monospaced))
                Text(item.category)
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: onDelete) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }
}

struct UnitResultCard: View {
    let conversion: ConvertedValue
    @State private var showCopied = false

    var body: some View {
        Button(action: {
            PasteboardHelper.copy(text: conversion.value)
            withAnimation {
                showCopied = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                withAnimation { showCopied = false }
            }
        }) {
            VStack(alignment: .leading, spacing: 4) {
                Text(conversion.name)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                HStack {
                    Text(conversion.value)
                        .font(.system(.body, design: .monospaced))
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)

                    Spacer()

                    Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                        .foregroundColor(showCopied ? .green : .secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.05), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    UnitConverterView()
}
