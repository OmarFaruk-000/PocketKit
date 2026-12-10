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

    var icon: String {
        switch self {
        case .json: return "curlybraces"
        case .base64: return "lock.doc"
        case .url: return "link"
        }
    }

    var shortName: String {
        switch self {
        case .json: return "JSON"
        case .base64: return "Base64"
        case .url: return "URL"
        }
    }
}

struct TextToolView: View {
    @State private var viewModel = TextToolViewModel()
    @State private var selectedTool: DeveloperTool = .json
    @State private var showCopied = false
    @State private var showFeedback: Bool = false
    @State private var feedbackMessage: String = ""
    @State private var feedbackIsError: Bool = false

    var body: some View {
        GeometryReader { geometry in
            let isWide = geometry.size.width >= 560

            VStack(spacing: 0) {
                headerBar(isWide: isWide)
                    .background(AdaptiveCardBackground())
                    .overlay(Divider(), alignment: .bottom)

                if isWide {
                    HSplitView {
                        pane(title: "INPUT", trailing: "\(viewModel.stats.characterCount) chars") {
                            inputEditor
                        }
                        .frame(minWidth: 240, idealWidth: 350)

                        pane(title: "OUTPUT", trailing: "") {
                            outputView
                        }
                        .frame(minWidth: 240)
                    }
                } else {
                    VSplitView {
                        pane(title: "INPUT", trailing: "\(viewModel.stats.characterCount) chars") {
                            inputEditor
                        }
                        .frame(minHeight: 140, idealHeight: 220)

                        pane(title: "OUTPUT", trailing: "") {
                            outputView
                        }
                        .frame(minHeight: 140)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .alert("Error", isPresented: $viewModel.showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "An unknown error occurred.")
        }
        .overlay(feedbackOverlay)
    }

    // MARK: - Header

    // One balanced row at every width:
    //   [ segmented tool picker (max 430) ]  Spacer  [ URL-mode pill / utilities / actions / Copy ]
    // ViewThatFits picks the single-line row when it fits (any width >= ~520pt,
    // including the 380pt window minimum detail column once the CompactToolSwitcher
    // is dismissed) and falls back to a wrapping two-row layout only on very
    // narrow widths — never a fixed-width layout that overflows or clips.
    // The URL mode pill sits inline right after the picker (wide) so it is
    // never on a second line by itself before any control is disabled.
    @ViewBuilder
    private func headerBar(isWide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                // Preferred: single row.
                HStack(spacing: 10) {
                    toolPicker
                        .frame(maxWidth: 430)

                    if selectedTool == .url {
                        Spacer().frame(width: 10)
                        Divider().frame(height: 18)
                        Spacer().frame(width: 10)
                        urlModeInline
                    }

                    Spacer()

                    utilityButtons
                    Divider()
                        .frame(height: 20)
                    actionButtons
                    copyButton
                }

                // Fallback (very narrow): picker + URL pill on row 1,
                // actions full-width on row 2.
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        toolPicker

                        if selectedTool == .url {
                            Spacer().frame(width: 10)
                            Divider().frame(height: 18)
                            Spacer().frame(width: 10)
                            urlModeInline
                        }
                    }

                    HStack(spacing: 8) {
                        utilityButtons
                        actionButtons
                        Spacer()
                        copyButton
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            // JSON validation status — a status line, not a mode row.
            if selectedTool == .json {
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.validationStatus.isValid ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    Text(viewModel.validationStatus.message)
                        .font(.caption)
                        .foregroundColor(viewModel.validationStatus.isValid ? .green : .red)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
                .accessibilityLabel(viewModel.validationStatus.isValid ? "JSON is valid" : "JSON is invalid")
            }
        }
    }

    private var toolPicker: some View {
        Picker("Tool", selection: $selectedTool) {
            ForEach(DeveloperTool.allCases) { tool in
                Label(tool.rawValue, systemImage: tool.icon)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .tag(tool)
            }
        }
        .pickerStyle(.segmented)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("Select developer tool")
    }

    private var utilityButtons: some View {
        HStack(spacing: 6) {
            Button("Sample") {
                viewModel.loadSample(for: selectedTool)
                showFeedback(message: "Sample loaded", isError: false)
            }
            .accessibilityLabel("Load sample")

            Button("Clear") {
                viewModel.clear()
            }
            .accessibilityLabel("Clear input and output")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var copyButton: some View {
        Button {
            viewModel.copyOutputToClipboard()
            showFeedback(message: "Copied to clipboard", isError: false)
            withAnimation { showCopied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                withAnimation { showCopied = false }
            }
        } label: {
            Label(showCopied ? "Copied" : "Copy", systemImage: showCopied ? "checkmark" : "doc.on.doc")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .tint(showCopied ? .green : .accentColor)
        .accessibilityLabel(showCopied ? "Copied to clipboard" : "Copy output to clipboard")
        .disabled(viewModel.outputText.isEmpty)
        .opacity(viewModel.outputText.isEmpty ? 0.4 : 1.0)
    }

    private var actionTitles: [(title: String, action: () -> Void)] {
        switch selectedTool {
        case .json:
            return [
                ("Format", { viewModel.formatJSON() }),
                ("Minify", { viewModel.minifyJSON() }),
                ("Validate", { viewModel.validateJSON() })
            ]
        case .base64:
            return [
                ("Encode", { viewModel.encodeBase64() }),
                ("Decode", { viewModel.decodeBase64() })
            ]
        case .url:
            return [
                ("Encode", { viewModel.urlEncode() }),
                ("Decode", { viewModel.urlDecode() })
            ]
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 6) {
            ForEach(Array(actionTitles.enumerated()), id: \.offset) { pair in
                Button(pair.element.title, action: pair.element.action)
                    .accessibilityLabel(pair.element.title)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
    }

    // Mode pill for URL mode.
    // Bound to the view model's mode: switching re-applies the last URL action
    // with the new character set (see TextToolViewModel.urlMode).
    // textFieldStyle(.plain) keeps the segmented control from flexing tall.
    private var urlModeInline: some View {
        Picker("URL mode", selection: $viewModel.urlMode) {
            Text("Full URL")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .tag(URLCodingMode.full)
            Text("Component")
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .tag(URLCodingMode.component)
        }
        .pickerStyle(.segmented)
        .textFieldStyle(.plain)
        .frame(width: 180)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("URL coding mode, full URL or single component")
        // No custom background/border wrapper: the native segmented track
        // (Liquid Glass thumb, hover, drag-scrubbing) must render untouched.
        // Visual separation from the main tool picker comes solely from the
        // 10pt Spacer + Divider(height: 18) + 10pt Spacer in headerBar.
    }

    // MARK: - Panes

    @ViewBuilder
    private func pane<Content: View>(title: String, trailing: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(AdaptiveCardBackground())

            content()
        }
        .background(AdaptiveCardBackground())
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
        .padding(12)
    }

    private var inputEditor: some View {
        HStack(spacing: 0) {
            LineNumberGutter(lineCount: lineCount)
                .frame(width: 40)
                .background(AdaptiveCardBackground())
                .overlay(
                    Rectangle()
                        .fill(Color.primary.opacity(0.24))
                        .frame(width: 1),
                    alignment: .trailing
                )

            TextEditor(text: $viewModel.inputText)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor))
                .accessibilityLabel("Input text editor")
                .focusable()
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
    }

    private var outputView: some View {
        ScrollView {
            Text(highlightJSON(viewModel.outputText))
                .font(.system(.body, design: .monospaced))
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
        .accessibilityLabel("Output text")
    }

    private var feedbackOverlay: some View {
        VStack {
            if showFeedback {
                Text(feedbackMessage)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(feedbackIsError ? Color.red.opacity(0.9) : Color(nsColor: .controlBackgroundColor))
                    .foregroundColor(feedbackIsError ? .white : .primary)
                    .cornerRadius(8)
                    .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
            Spacer()
        }
        .padding(.top, 20)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: showFeedback)
    }

    private func showFeedback(message: String, isError: Bool) {
        feedbackMessage = message
        feedbackIsError = isError
        withAnimation { showFeedback = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation { showFeedback = false }
        }
    }

    private var lineCount: Int {
        viewModel.inputText.isEmpty ? 1 : viewModel.inputText.components(separatedBy: .newlines).count
    }

    private func highlightJSON(_ text: String) -> AttributedString {
        var attributedString = AttributedString(text)
        let nsRange = NSRange(text.startIndex..., in: text)
        let regex = try? NSRegularExpression(pattern: "\"[^\"]+\":")
        if let match = regex?.firstMatch(in: text, range: nsRange),
           let range = Range(match.range, in: attributedString) {
            attributedString[range].foregroundColor = .blue
        }
        return attributedString
    }
}

private struct LineNumberGutter: View {
    let lineCount: Int

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .trailing, spacing: 0) {
                ForEach(1...max(1, lineCount), id: \.self) { i in
                    Text("\(i)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.5))
                        .frame(width: 36, height: 20, alignment: .trailing)
                        .padding(.trailing, 8)
                }
            }
            .padding(.vertical, 8)
        }
        .background(AdaptiveCardBackground())
    }
}

#Preview {
    TextToolView()
        .frame(width: 900, height: 600)
}
