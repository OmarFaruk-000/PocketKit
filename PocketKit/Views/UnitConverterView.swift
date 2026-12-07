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
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Smart Unit Converter")
                        .font(.title2)
                        .fontWeight(.bold)

                    // Category selector
                    Picker("", selection: $viewModel.selectedCategory) {
                        ForEach(UnitCategory.allCases) { category in
                            Label(category.rawValue, systemImage: category.icon).tag(category)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    // Converter Cards
                    VStack(spacing: 12) {
                        // Source Card
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("From")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Picker("", selection: $viewModel.fromUnitIndex) {
                                    ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                                        Text(viewModel.currentUnits[index].name).tag(index)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                            }

                            HStack {
                                TextField("0.0", text: $viewModel.fromValueString)
                                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                                    .textFieldStyle(.plain)

                                CopyButton(textToCopy: viewModel.fromValueString, imageToCopy: nil)
                                    .buttonStyle(.plain)
                            }
                        }
                        .elevatedCardStyle()

                        // Swap Button
                        Button(action: {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                                swapRotation += 180
                                viewModel.swapUnits()
                            }
                        }) {
                            Image(systemName: "arrow.up.arrow.down.circle.fill")
                                .font(.system(size: 28))
                                .foregroundColor(.accentColor)
                                .rotationEffect(.degrees(swapRotation))
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, -10)
                        .zIndex(1)

                        // Target Card
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("To")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Picker("", selection: $viewModel.toUnitIndex) {
                                    ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                                        Text(viewModel.currentUnits[index].name).tag(index)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                            }

                            HStack {
                                TextField("0.0", text: $viewModel.toValueString)
                                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                                    .textFieldStyle(.plain)

                                CopyButton(textToCopy: viewModel.toValueString, imageToCopy: nil)
                                    .buttonStyle(.plain)
                            }
                        }
                        .elevatedCardStyle()
                    }

                    // Add to History Button
                    Button(action: recordConversion) {
                        Label("Save to History", systemImage: "clock.arrow.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(viewModel.fromValueString.isEmpty || viewModel.toValueString.isEmpty)

                    Spacer()
                }
                .padding()
            }
            .frame(minWidth: 350, maxWidth: .infinity, maxHeight: .infinity)

            // History Sidebar
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Recent Conversions")
                        .font(.headline)
                    Spacer()
                    if !history.isEmpty {
                        Button(action: clearHistory) {
                            Text("Clear All")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if history.isEmpty {
                    VStack {
                        Spacer()
                        ContentUnavailableView("No History", systemImage: "clock", description: Text("Conversions you save will appear here."))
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
            .frame(minWidth: 280, maxWidth: 350, maxHeight: .infinity)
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
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.category)
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.secondary)
                Spacer()
                Text(item.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("\(item.fromValue) \(item.fromUnit)")
                            .font(.system(.subheadline, design: .monospaced))
                        Image(systemName: "arrow.right")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text("\(item.toValue) \(item.toUnit)")
                            .font(.system(.subheadline, design: .monospaced))
                            .fontWeight(.semibold)
                    }
                }

                Spacer()

                if isHovering {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                }
            }

            HStack {
                Button(action: {
                    PasteboardHelper.copy(text: "\(item.fromValue) \(item.fromUnit) = \(item.toValue) \(item.toUnit)")
                }) {
                    Label("Copy Result", systemImage: "doc.on.doc")
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(isHovering ? Color.primary.opacity(0.03) : Color.clear)
        .cornerRadius(6)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovering = hovering
            }
        }
    }
}

#Preview {
    UnitConverterView()
}
