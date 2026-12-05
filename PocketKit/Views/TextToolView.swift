//
//  TextToolView.swift
//  PocketKit
//

import SwiftUI

struct TextToolView: View {
    @State private var viewModel = TextToolViewModel()
    @State private var copied: Bool = false
    @State private var validationStatus: (isValid: Bool, message: String)?

    var body: some View {
        VStack(spacing: 0) {
            // Header / Toolbar
            HStack {
                Text("Text & Developer Tools")
                    .font(.title2)
                    .fontWeight(.bold)

                Spacer()

                // Quick Action Bar
                HStack(spacing: 8) {
                    Button(action: {
                        viewModel.copyToClipboard()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "Copied!" : "Copy")
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: viewModel.pasteFromClipboard) {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)

                    Button(action: viewModel.clear) {
                        Label("Clear", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()

            Divider()

            // Statistics Bar
            HStack(spacing: 24) {
                StatBadge(label: "Words", value: "\(viewModel.stats.wordCount)")
                StatBadge(label: "Characters", value: "\(viewModel.stats.characterCount)")
                StatBadge(label: "Chars (no space)", value: "\(viewModel.stats.characterCountWithoutSpaces)")
                StatBadge(label: "Lines", value: "\(viewModel.stats.lineCount)")
                StatBadge(label: "Bytes", value: "\(viewModel.stats.byteCount)")
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            // Tools Bar
            HStack(spacing: 12) {
                Menu("JSON") {
                    Button("Format / Pretty Print", action: viewModel.formatJSON)
                    Button("Minify / Compact", action: viewModel.minifyJSON)
                    Button("Validate JSON") {
                        let res = viewModel.validateJSON()
                        validationStatus = res
                    }
                }
                .menuStyle(.borderedButton)

                Menu("Base64") {
                    Button("Encode to Base64", action: viewModel.encodeBase64)
                    Button("Decode from Base64", action: viewModel.decodeBase64)
                }
                .menuStyle(.borderedButton)

                if let status = validationStatus {
                    HStack(spacing: 4) {
                        Image(systemName: status.isValid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(status.isValid ? .green : .red)
                        Text(status.message)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(status.isValid ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
                    .cornerRadius(6)

                    Button(action: { validationStatus = nil }) {
                        Image(systemName: "xmark.circle")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            Divider()

            // Editor
            TextEditor(text: $viewModel.text)
                .font(.system(.body, design: .monospaced))
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .textBackgroundColor))
        }
        .alert("Error", isPresented: $viewModel.showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "An unknown error occurred.")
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
