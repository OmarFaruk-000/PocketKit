//
//  UnitConverterView.swift
//  PocketKit
//

import SwiftUI

struct UnitConverterView: View {
    @State private var viewModel = UnitConverterViewModel()
    @AppStorage("conversion_history_data") private var historyData: Data = Data()
    @State private var history: [ConversionRecord] = []
    @State private var copiedLeft: Bool = false
    @State private var copiedRight: Bool = false

    var body: some View {
        HSplitView {
            // Main Converter Section
            VStack(alignment: .leading, spacing: 20) {
                Text("Smart Unit Converter")
                    .font(.title2)
                    .fontWeight(.bold)

                // Category selector
                Picker("Category", selection: $viewModel.selectedCategory) {
                    ForEach(UnitCategory.allCases) { category in
                        Label(category.rawValue, systemImage: category.icon).tag(category)
                    }
                }
                .pickerStyle(.segmented)

                // Converter Cards
                VStack(spacing: 16) {
                    // Source Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("From")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Picker("", selection: $viewModel.fromUnitIndex) {
                                ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                                    Text(viewModel.currentUnits[index].name).tag(index)
                                }
                            }
                            .labelsHidden()
                        }

                        HStack {
                            TextField("Value", text: $viewModel.fromValueString)
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                                .textFieldStyle(.plain)

                            if !viewModel.fromValueString.isEmpty {
                                Button(action: {
                                    PasteboardHelper.copy(text: viewModel.fromValueString)
                                    copiedLeft = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedLeft = false }
                                }) {
                                    Image(systemName: copiedLeft ? "checkmark" : "doc.on.doc")
                                        .foregroundColor(copiedLeft ? .green : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding()
                    .background(Color(nsColor: .controlBackgroundColor))
                    .cornerRadius(10)

                    // Swap Button
                    Button(action: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                            viewModel.swapUnits()
                        }
                    }) {
                        Image(systemName: "arrow.up.arrow.down.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)

                    // Target Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("To")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Picker("", selection: $viewModel.toUnitIndex) {
                                ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                                    Text(viewModel.currentUnits[index].name).tag(index)
                                }
                            }
                            .labelsHidden()
                        }

                        HStack {
                            TextField("Result", text: $viewModel.toValueString)
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                                .textFieldStyle(.plain)

                            if !viewModel.toValueString.isEmpty {
                                Button(action: {
                                    PasteboardHelper.copy(text: viewModel.toValueString)
                                    copiedRight = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedRight = false }
                                }) {
                                    Image(systemName: copiedRight ? "checkmark" : "doc.on.doc")
                                        .foregroundColor(copiedRight ? .green : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding()
                    .background(Color(nsColor: .controlBackgroundColor))
                    .cornerRadius(10)
                }

                // Add to History Button
                Button(action: recordConversion) {
                    Label("Save to History", systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.fromValueString.isEmpty || viewModel.toValueString.isEmpty)

                Spacer()
            }
            .padding()
            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)

            // History Sidebar
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Recent Conversions")
                        .font(.headline)
                    Spacer()
                    if !history.isEmpty {
                        Button(action: clearHistory) {
                            Text("Clear")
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
                                    Text("\(item.fromValue) \(item.fromUnit)")
                                        .font(.subheadline)
                                    Image(systemName: "arrow.right")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Text("\(item.toValue) \(item.toUnit)")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                }

                                Button(action: {
                                    PasteboardHelper.copy(text: "\(item.fromValue) \(item.fromUnit) = \(item.toValue) \(item.toUnit)")
                                }) {
                                    Label("Copy", systemImage: "doc.on.doc")
                                        .font(.caption2)
                                }
                                .buttonStyle(.borderless)
                                .padding(.top, 2)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.inset)
                }
            }
            .padding()
            .frame(minWidth: 260, maxWidth: 320, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .onAppear(perform: loadHistory)
    }

    private func recordConversion() {
        guard let record = viewModel.makeRecord() else { return }
        // Prepend and limit to 30 items
        history.insert(record, at: 0)
        if history.count > 30 {
            history = Array(history.prefix(30))
        }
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

#Preview {
    UnitConverterView()
}
