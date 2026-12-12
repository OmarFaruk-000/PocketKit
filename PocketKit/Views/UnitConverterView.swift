//
//  UnitConverterView.swift
//  PocketKit
//

import SwiftUI

struct UnitConverterView: View {
    @State private var viewModel = UnitConverterViewModel()
    @State private var filterText: String = ""
    @State private var history: [ConversionRecord] = []
    private let historyService = HistoryStorageService.shared

    var body: some View {
        HStack(spacing: 0) {
            // Main Converter Section
            VStack(spacing: 0) {
                Text("Unit Converter")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                // Top Control Bar
                HStack {
                    Picker("", selection: $viewModel.selectedCategory) {
                        ForEach(UnitCategory.allCases) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField("Filter units...", text: $filterText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .background(Color(nsColor: .windowBackgroundColor))

                ScrollView {
                    VStack(spacing: 20) {
                        // Hero Source Input Card
                        VStack(spacing: 16) {
                            HStack {
                                Text("CONVERT FROM")
                                    .font(.caption)
                                    .foregroundColor(.secondary)

                                if viewModel.selectedCategory == .digitalStorage {
                                    Picker("", selection: $viewModel.digitalStorageMode) {
                                        Text("SI (1000)").tag(DigitalStorageMode.siDecimal)
                                        Text("IEC (1024)").tag(DigitalStorageMode.binaryIEC)
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 120)
                                }

                                Spacer()

                                Picker("", selection: $viewModel.fromUnitIndex) {
                                    ForEach(0..<viewModel.currentUnits.count, id: \.self) { index in
                                        Text(viewModel.currentUnits[index].name).tag(index)
                                    }
                                }
                                .frame(width: 150)
                            }

                            HStack {
                                TextField("0.0", text: $viewModel.fromValueString)
                                    .font(.system(size: 36, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .textFieldStyle(.plain)

                                Button(action: { viewModel.fromValueString = "0" }) {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.plain)

                                Button(action: { PasteboardHelper.copy(text: viewModel.fromValueString) }) {
                                    Image(systemName: "doc.on.doc")
                                }
                                .buttonStyle(.plain)
                            }

                            HStack {
                                HStack(spacing: 8) {
                                    ForEach([1, 5, 10, 100, 1024], id: \.self) { val in
                                        Button("\(val)") { viewModel.fromValueString = "\(val)" }
                                            .buttonStyle(.bordered)
                                    }
                                }

                                Spacer()

                                Picker("Precision", selection: $viewModel.decimalPrecision) {
                                    ForEach([2, 4, 6, 8], id: \.self) { prec in
                                        Text("\(prec)").tag(prec)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 120)

                                Button("Save to History", systemImage: "clock.arrow.circlepath") {
                                    recordConversion()
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(20)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .cornerRadius(12)
                        .padding(.horizontal)

                        // Equivalent Unit Cards
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 290), spacing: 14)], spacing: 14) {
                            ForEach(viewModel.allConversions.filter { filterText.isEmpty || $0.name.localizedCaseInsensitiveContains(filterText) }) { conversion in
                                UnitResultCard(conversion: conversion)
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical)
                }
            }

            Divider()

            // History Sidebar
            VStack(alignment: .leading) {
                Text("Recent")
                    .font(.headline)
                    .padding()

                List(history) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(item.fromValue) \(item.fromUnit) → \(item.toValue) \(item.toUnit)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        Text(item.category)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 4)
                    .swipeActions {
                        Button(role: .destructive, action: { deleteHistoryItem(item) }) {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                .listStyle(.sidebar)
            }
            .frame(width: 270)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .onAppear(perform: loadHistory)
    }

    private func recordConversion() {
        guard let record = viewModel.makeRecord() else { return }
        history.insert(record, at: 0)
        historyService.saveHistory(history)
    }

    private func deleteHistoryItem(_ item: ConversionRecord) {
        history.removeAll(where: { $0.id == item.id })
        historyService.saveHistory(history)
    }

    private func loadHistory() {
        history = historyService.loadHistory()
    }
}

struct UnitResultCard: View {
    let conversion: ConvertedValue
    @State private var showCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(conversion.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Text(conversion.name.prefix(3).uppercased()) // Fake abbreviation
                    .font(.system(size: 10, weight: .bold))
                    .padding(4)
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(4)
            }

            Text(conversion.value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            HStack {
                Text("1 = ...") // Placeholder for footer reference
                    .font(.system(size: 11))
                    .foregroundColor(Color(.tertiaryLabelColor))
                Spacer()
                Button("Use") { /* switch to input */ }
                    .buttonStyle(.plain)
                    .font(.caption2)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.05)))
    }
}
