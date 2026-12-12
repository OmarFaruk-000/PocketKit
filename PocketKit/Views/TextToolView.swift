//
//  TextToolView.swift
//  PocketKit
//

import SwiftUI
import AppKit

enum DeveloperTool: String, CaseIterable, Identifiable {
    case json = "JSON Formatter"
    case base64 = "Base64 Encode/Decode"
    case url = "URL Encode/Decode"

    var id: String { rawValue }
}

struct TextToolView: View {
    @State private var viewModel = TextToolViewModel()
    @State private var selectedTool: DeveloperTool = .json
    @State private var showCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header title matching other views
            Text("Developer Tools")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 8)

            // Segmented control for tool selection
            Picker("Tool", selection: $selectedTool) {
                ForEach(DeveloperTool.allCases) { tool in
                    Text(tool.rawValue).tag(tool)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)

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
                    .padding(.horizontal, 24)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.03))
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 0) {
                        // Line number gutter
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .trailing, spacing: 0) {
                                ForEach(1...max(1, lineCount), id: \.self) { i in
                                    Text("\(i)")
                                        .font(.system(.body, design: .monospaced))
                                        .foregroundColor(.secondary.opacity(0.5))
                                        .frame(width: 30, height: 20)
                                }
                            }
                        }
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.05))
                        .padding(.leading, 24)

                        TextEditor(text: $viewModel.inputText)
                            .font(.system(.body, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(Color(nsColor: .textBackgroundColor))
                    }
                }
                .frame(minWidth: 200)

                // Output Section
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("OUTPUT")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                        Spacer()

                        // Contextual Buttons
                        HStack(spacing: 8) {
                            switch selectedTool {
                            case .json:
                                Button("Format") { viewModel.formatJSON() }
                                Button("Minify") { viewModel.minifyJSON() }
                                Button("Validate") { viewModel.validateJSON() }
                            case .base64:
                                Button("Encode") { viewModel.encodeBase64() }
                                Button("Decode") { viewModel.decodeBase64() }
                            case .url:
                                Button("Encode") { viewModel.urlEncode() }
                                Button("Decode") { viewModel.urlDecode() }
                            }
                        }
                        .controlSize(.small)

                        if !viewModel.outputText.isEmpty {
                            Button(action: {
                                viewModel.copyOutputToClipboard()
                                withAnimation { showCopied = true }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                    withAnimation { showCopied = false }
                                }
                            }) {
                                Label(showCopied ? "Copied" : "Copy", systemImage: showCopied ? "checkmark" : "doc.on.doc")
                            }
                            .controlSize(.small)
                            .foregroundColor(showCopied ? .green : .accentColor)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.03))

                    // Syntax highlighted output
                    ScrollView {
                        Text(highlightJSON(viewModel.outputText))
                            .font(.system(.body, design: .monospaced))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(Color(nsColor: .controlBackgroundColor))
                    .padding(.horizontal, 24)
                }
                .frame(minWidth: 200)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .secondaryAction) {
                Button("Load Sample") {
                    viewModel.loadSample(for: selectedTool)
                }
                Button(action: viewModel.pasteFromClipboard) {
                    Image(systemName: "doc.on.clipboard")
                }
                Button(action: viewModel.clear) {
                    Image(systemName: "trash")
                }
            }

            ToolbarItem(placement: .status) {
                if selectedTool == .json {
                    let status = viewModel.validationStatus
                    Text(status.message)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(status.isValid ? Color.green.opacity(0.2) : Color.red.opacity(0.2)))
                        .foregroundColor(status.isValid ? .green : .red)
                }
            }
        }
        .alert("Error", isPresented: $viewModel.showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "An unknown error occurred.")
        }
        .onChange(of: viewModel.inputText) {
            if selectedTool == .json {
                // validation is handled by viewModel
            }
        }
    }

    private var lineCount: Int {
        viewModel.inputText.isEmpty ? 1 : viewModel.inputText.components(separatedBy: .newlines).count
    }

    private func highlightJSON(_ text: String) -> AttributedString {
        var attributedString = AttributedString(text)
        let nsRange = NSRange(text.startIndex..., in: text)
        let regex = try? NSRegularExpression(pattern: "\"[^\"]+\":")

        if let match = regex?.firstMatch(in: text, range: nsRange) {
            if let range = Range(match.range, in: attributedString) {
                attributedString[range].foregroundColor = .blue
            }
        }
        return attributedString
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
