//
//  TextToolView.swift
//  PocketKit
//

import SwiftUI

enum DeveloperTool: String, CaseIterable, Identifiable {
    case json = "JSON Formatter"
    case base64 = "Base64 Encode/Decode"
    case url = "URL Encode/Decode"

    var id: String { rawValue }
}

struct TextToolView: View {
    @State private var viewModel = TextToolViewModel()
    @State private var selectedTool: DeveloperTool = .json
    @State private var validationStatus: (isValid: Bool, message: String)?

    var body: some View {
        VStack(spacing: 0) {
            // Header / Toolbar
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Developer Tools")
                        .font(.title2)
                        .fontWeight(.bold)

                    Spacer()

                    HStack(spacing: 8) {
                        Button(action: viewModel.pasteFromClipboard) {
                            Label("Paste Input", systemImage: "doc.on.clipboard")
                        }
                        Button(action: viewModel.clear) {
                            Label("Clear", systemImage: "trash")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack {
                    Picker("", selection: $selectedTool) {
                        ForEach(DeveloperTool.allCases) { tool in
                            Text(tool.rawValue).tag(tool)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Spacer()

                    // Contextual Buttons based on tool
                    Group {
                        switch selectedTool {
                        case .json:
                            HStack(spacing: 8) {
                                Button("Format", action: viewModel.formatJSON)
                                Button("Minify", action: viewModel.minifyJSON)
                                Button("Validate") {
                                    withAnimation {
                                        validationStatus = viewModel.validateJSON()
                                    }
                                }
                            }
                        case .base64:
                            HStack(spacing: 8) {
                                Button("Encode", action: viewModel.encodeBase64)
                                Button("Decode", action: viewModel.decodeBase64)
                            }
                        case .url:
                            HStack(spacing: 8) {
                                Button("Encode", action: viewModel.urlEncode)
                                Button("Decode", action: viewModel.urlDecode)
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Live JSON Banner
            if selectedTool == .json, let status = validationStatus {
                HStack {
                    Image(systemName: status.isValid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(status.isValid ? .green : .red)
                    Text(status.message)
                        .font(.caption)
                        .fontWeight(.medium)
                    Spacer()
                    Button(action: { validationStatus = nil }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(status.isValid ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            HSplitView {
                // Input Section
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("INPUT")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(viewModel.stats.characterCount) chars")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.03))

                    TextEditor(text: $viewModel.inputText)
                        .font(.system(.body, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Color(nsColor: .textBackgroundColor))
                }
                .frame(minWidth: 200)

                // Output Section
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("OUTPUT")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                        Spacer()

                        if !viewModel.outputText.isEmpty {
                            CopyButton(textToCopy: viewModel.outputText, imageToCopy: nil, label: "Copy Output")
                                .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.03))

                    TextEditor(text: .constant(viewModel.outputText))
                        .font(.system(.body, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .disabled(false) // Allow selection but not editing
                }
                .frame(minWidth: 200)
            }
        }
        .alert("Error", isPresented: $viewModel.showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "An unknown error occurred.")
        }
        .onChange(of: viewModel.inputText) {
            if selectedTool == .json {
                validationStatus = nil // Reset status on change
            }
        }
    }
}

private struct StatBadge: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
        }
    }
}

#Preview {
    TextToolView()
}
