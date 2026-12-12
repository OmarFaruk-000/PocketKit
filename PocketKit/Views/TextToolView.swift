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

// Add Identifiable conformance to URLCodingMode for use in LiquidGlassSegmentedControl
extension URLCodingMode: Identifiable {
    var id: String { String(describing: self) }
    var rawValue: String {
        switch self {
        case .full: return "Full URL"
        case .component: return "Component"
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
            let isWide = geometry.size.width >= 860

            VStack(spacing: 0) {
                // Header section
                headerBar(isWide: isWide, detailWidth: geometry.size.width)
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
        .onChange(of: viewModel.inputText) { _, _ in
            if selectedTool == .json {
                viewModel.debouncedValidate()
            }
        }
    }

    // MARK: - Header

    // One balanced row at every width:
    //   [ segmented tool picker (max 430) ]  Spacer  [ URL-mode pill / utilities / actions / Copy ]
    // ViewThatFits picks the single-line row when it fits (width >= ~860pt)
    // and falls back to a wrapping two-row layout on narrower widths.
    // The URL mode pill sits inline right after the picker (wide) so it is
    // never on a second line by itself before any control is disabled.
    @ViewBuilder
    private func headerBar(isWide: Bool, detailWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Developer Tools")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 16)

            ViewThatFits(in: .horizontal) {
                // Preferred: single row (wide).
                HStack(spacing: 10) {
                    toolPicker
                        .fixedSize(horizontal: true, vertical: true)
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

                // Fallback (narrow): picker + URL pill on row 1,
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
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .fixedSize(horizontal: false, vertical: true)

            // JSON validation status — a status line, not a mode row.
            if selectedTool == .json {
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.validationStatus.message == "Ready" ? Color.secondary : (viewModel.validationStatus.isValid ? Color.green : Color.red))
                        .frame(width: 8, height: 8)
                    Text(viewModel.validationStatus.message)
                        .font(.caption)
                        .foregroundColor(viewModel.validationStatus.message == "Ready" ? .secondary : (viewModel.validationStatus.isValid ? .green : .red))
                        .lineLimit(1)
                    if viewModel.isProcessing {
                        ProgressView()
                            .controlSize(.mini)
                        Text(viewModel.processingLabel ?? "Processing…")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Button("Cancel") { viewModel.cancelProcessing() }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                            .foregroundColor(.accentColor)
                    } else if let ms = viewModel.lastElapsedMs, let outBytes = viewModel.lastOutputByteCount {
                        Text("• \(ms) ms • \(outBytes) bytes")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 6)
                .accessibilityLabel(viewModel.validationStatus.isValid ? "JSON is valid" : "JSON is invalid")
            }
        }
    }

    private var toolPicker: some View {
        LiquidGlassSegmentedControl(
            selection: $selectedTool,
            items: DeveloperTool.allCases,
            label: { $0.rawValue }
        )
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: true) // Lock height — prevents giant oval expansion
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
                    .disabled(selectedTool == .json && viewModel.isProcessing)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
    }

    // Mode pill for URL mode.
    // Bound to the view model's mode: switching re-applies the last URL action
    // with the new character set (see TextToolViewModel.urlMode).
    private var urlModeInline: some View {
        LiquidGlassSegmentedControl(
            selection: $viewModel.urlMode,
            items: [.full, .component],
            label: { $0.rawValue }
        )
        .frame(width: 180)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityLabel("URL coding mode, full URL or single component")
        // Visual separation from the main tool picker comes solely from the
        // 10pt Spacer + Divider(height: 18) + 10pt Spacer in headerBar, so
        // the two Liquid Glass controls never touch or merge.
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
        VStack(spacing: 0) {
            if viewModel.isInputPreview {
                Text("Showing 50 KB preview of \(viewModel.inputText.utf8.count) bytes single-line minified JSON • Full input preserved")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(4)
                    .frame(maxWidth: .infinity)
                    .background(Color.secondary.opacity(0.1))
            }
            LineNumberedJSONEditor(text: Binding(
                get: { viewModel.inputPreviewText },
                set: { viewModel.inputText = $0 }
            ))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
    }

    private var outputView: some View {
        VStack(spacing: 0) {
            if let banner = viewModel.outputPreviewBanner {
                Text(banner)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(4)
                    .frame(maxWidth: .infinity)
                    .background(Color.secondary.opacity(0.1))
            }
            ReadOnlyCodeOutputView(plainText: viewModel.outputPreviewText)
        }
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

}

#Preview {
    TextToolView()
        .frame(width: 900, height: 600)
}
