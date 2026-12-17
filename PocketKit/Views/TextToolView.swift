//
//  TextToolView.swift
//  PocketKit
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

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
    @State private var showFeedback: Bool = false
    @State private var feedbackMessage: String = ""
    @State private var feedbackIsError: Bool = false

    var body: some View {
        sidebarActions2(sidebarActions1(sidebarSelection(mainContent)))
    }

    private var mainContent: some View {
        GeometryReader { geometry in
            let isWide = geometry.size.width >= 640

            VStack(spacing: 0) {
                // Slim status strip only (JSON). Base64/URL: panes sit
                // cleanly at the top with no button bar or divider.
                jsonStatusStrip

                findBar

                if isWide {
                    HSplitView {
                        pane(title: "INPUT", trailing: "\(viewModel.stats.characterCount) chars") {
                            inputEditor
                        }
                        .frame(minWidth: 240, idealWidth: 350, maxWidth: .infinity)

                        pane(title: "OUTPUT", trailing: viewModel.isOutputStale ? "⚠️ STALE" : "") {
                            outputView
                        }
                        .frame(minWidth: 240, idealWidth: 350, maxWidth: .infinity)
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
            .onDrop(of: [.fileURL, .json, .plainText], isTargeted: nil) { providers in
                viewModel.handleDrop(providers: providers)
            }
        }
        .alert("Error", isPresented: $viewModel.showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "An unknown error occurred.")
        }
        .alert(
            selectedTool == .json ? "Clear JSON Workspace?" :
            selectedTool == .base64 ? "Clear Base64 Workspace?" :
            "Clear URL Workspace?",
            isPresented: $viewModel.showClearConfirmation
        ) {
            Button("Clear", role: .destructive) {
                viewModel.clear()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                selectedTool == .json ? "This will clear the current JSON input, formatted output, and any loaded file from the workspace." :
                selectedTool == .base64 ? "This will clear the current Base64 input and output text." :
                "This will clear the current URL input and encoded/decoded output."
            )
        }
        .overlay(feedbackOverlay)
        .onChange(of: viewModel.inputText) { _, _ in
            if selectedTool == .json {
                viewModel.debouncedValidate()
            }
        }
        .onAppear {
            // Restore URL mode mirrored by the sidebar checkmark.
            let stored = UserDefaults.standard.string(forKey: "pocketkit.urlCodingModeRaw") ?? "full"
            viewModel.urlMode = (stored == "component") ? .component : .full
        }
    }

    // Split into small helpers so the compiler doesn't time out type-checking
    // one giant modifier chain.
    private func sidebarSelection<C: View>(_ content: C) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .devToolSelectJson)) { _ in selectedTool = .json }
            .onReceive(NotificationCenter.default.publisher(for: .devToolSelectBase64)) { _ in selectedTool = .base64 }
            .onReceive(NotificationCenter.default.publisher(for: .devToolSelectUrl)) { _ in selectedTool = .url }
            .onReceive(NotificationCenter.default.publisher(for: .devToolSetUrlModeFull)) { _ in viewModel.urlMode = .full }
            .onReceive(NotificationCenter.default.publisher(for: .devToolSetUrlModeComponent)) { _ in viewModel.urlMode = .component }
    }

    private func sidebarActions1<C: View>(_ content: C) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionSample)) { _ in handleSidebarAction(.sample) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionClear)) { _ in handleSidebarAction(.clear) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionOpen)) { _ in handleSidebarAction(.open) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionFind)) { _ in handleSidebarAction(.find) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionExport)) { _ in handleSidebarAction(.export) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionFormat)) { _ in handleSidebarAction(.format) }
    }

    private func sidebarActions2<C: View>(_ content: C) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionMinify)) { _ in handleSidebarAction(.minify) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionValidate)) { _ in handleSidebarAction(.validate) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionCopy)) { _ in handleSidebarAction(.copy) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionEncode)) { _ in handleSidebarAction(.encode) }
            .onReceive(NotificationCenter.default.publisher(for: .devToolActionDecode)) { _ in handleSidebarAction(.decode) }
            // Standard keyboard shortcuts (⌘F / ⌘O / ⌘S) preserved via
            // invisible buttons now that the visible button row is gone.
            .background {
                ZStack {
                    Button("") { handleSidebarAction(.find) }
                        .keyboardShortcut("f", modifiers: .command)
                    Button("") { handleSidebarAction(.open) }
                        .keyboardShortcut("o", modifiers: .command)
                    Button("") { handleSidebarAction(.export) }
                        .keyboardShortcut("s", modifiers: .command)
                }
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            }
    }

    // MARK: - Sidebar action dispatch

    private enum SidebarAction {
        case sample, clear, open, find, export, format, minify, validate, copy, encode, decode
    }

    private func handleSidebarAction(_ action: SidebarAction) {
        switch action {
        case .sample:
            viewModel.loadSample(for: selectedTool)
            showFeedback(message: "Sample loaded", isError: false)
        case .clear:
            viewModel.requestClear()
        case .open:
            guard selectedTool == .json else { return }
            viewModel.openFilePanel()
        case .find:
            guard selectedTool == .json else { return }
            viewModel.showFindBar.toggle()
        case .export:
            guard selectedTool == .json, !viewModel.isExporting else { return }
            viewModel.exportPanel()
        case .format:
            guard selectedTool == .json, !viewModel.isProcessing else { return }
            viewModel.formatJSON()
        case .minify:
            guard selectedTool == .json, !viewModel.isProcessing else { return }
            viewModel.minifyJSON()
        case .validate:
            guard selectedTool == .json, !viewModel.isProcessing else { return }
            viewModel.validateJSON()
        case .copy:
            guard !viewModel.outputText.isEmpty else { return }
            viewModel.copyOutputToClipboard()
            showFeedback(message: "Copied to clipboard", isError: false)
        case .encode:
            switch selectedTool {
            case .base64: viewModel.encodeBase64()
            case .url: viewModel.urlEncode()
            case .json: break
            }
        case .decode:
            switch selectedTool {
            case .base64: viewModel.decodeBase64()
            case .url: viewModel.urlDecode()
            case .json: break
            }
        }
    }

    // MARK: - Slim JSON status strip (no heading / picker / button bar)

    @ViewBuilder
    private var jsonStatusStrip: some View {
        if selectedTool == .json {
            HStack(spacing: 6) {
                Circle()
                    .fill(viewModel.validationStatus.message == "Ready" ? Color.secondary : (viewModel.validationStatus.isValid ? Color.green : Color.red))
                    .frame(width: 8, height: 8)
                Text(viewModel.validationStatus.message)
                    .font(.caption)
                    .foregroundColor(viewModel.validationStatus.message == "Ready" ? .secondary : (viewModel.validationStatus.isValid ? .green : .red))
                    .lineLimit(1)
                if !viewModel.validationStatus.isValid, viewModel.validationStatus.line != nil {
                    Button("Jump") { viewModel.jumpToValidationError() }
                        .buttonStyle(.borderless)
                        .controlSize(.mini)
                        .font(.caption2)
                        .foregroundColor(.accentColor)
                        .accessibilityLabel("Jump to error line \(viewModel.validationStatus.line ?? 0)")
                }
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
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 2)
            .accessibilityLabel(viewModel.validationStatus.isValid ? "JSON is valid" : "JSON is invalid")
        }
    }

    @ViewBuilder
    private var findBar: some View {
        if selectedTool == .json && viewModel.showFindBar {
            HStack(spacing: 8) {
                Picker("", selection: $viewModel.searchMode) {
                    ForEach(LargeFileManager.SearchMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Search mode")

                TextField("Search", text: $viewModel.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { viewModel.performSearch() }
                    .accessibilityLabel("Search text")

                Button("Search") { viewModel.performSearch() }
                    .disabled(viewModel.searchQuery.isEmpty)

                Text(viewModel.matchCountLabel)
                    .font(.caption)
                    .foregroundColor(.secondary)

                Button { viewModel.goToPreviousMatch() } label: { Image(systemName: "chevron.up") }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                    .disabled(viewModel.searchMatches.isEmpty)
                    .accessibilityLabel("Previous match")

                Button { viewModel.goToNextMatch() } label: { Image(systemName: "chevron.down") }
                    .keyboardShortcut("g", modifiers: .command)
                    .disabled(viewModel.searchMatches.isEmpty)
                    .accessibilityLabel("Next match")

                Divider().frame(height: 16)

                TextField("Line", text: $viewModel.jumpToLineInput)
                    .frame(width: 70)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { viewModel.jumpToLineFromInput() }
                    .accessibilityLabel("Jump to line")

                Button("Go") { viewModel.jumpToLineFromInput() }
                    .accessibilityLabel("Jump to line")
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var windowNavBar: some View {
        if viewModel.isLargeFileMode {
            HStack(spacing: 6) {
                Button("First") { viewModel.goToFirstWindow() }
                    .disabled(!viewModel.canGoPrevWindow)
                Button("Prev") { viewModel.goToPreviousWindow() }
                    .disabled(!viewModel.canGoPrevWindow)
                Text("\(viewModel.importedFileName ?? "") • \(viewModel.windowLabel) of \(viewModel.totalLineCount) lines")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Button("Next") { viewModel.goToNextWindow() }
                    .disabled(!viewModel.canGoNextWindow)
                Button("Last") { viewModel.goToLastWindow() }
                    .disabled(!viewModel.canGoNextWindow)
            }
            .controlSize(.mini)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.1))
        }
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

    private var formattedBytes: String {
        let count = viewModel.windowRange.count
        if count >= 1024 * 1024 {
            return String(format: "%.1f MB", Double(count) / 1024 / 1024)
        } else if count >= 1024 {
            return String(format: "%.1f KB", Double(count) / 1024)
        } else {
            return "\(count) bytes"
        }
    }

    private var formattedLines: String {
        "\(viewModel.windowEndLine - viewModel.windowStartLine + 1)"
    }

    private var inputEditor: some View {
        VStack(spacing: 0) {
            windowNavBar
            if viewModel.isLargeFileMode {
                Text("Large-file preview (\(formattedBytes) • \(formattedLines) lines) — active slice previewed for responsiveness. Format / Minify / Validate / Search / Copy / Export operate on the full file.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(4)
                    .frame(maxWidth: .infinity)
                    .background(Color.secondary.opacity(0.1))
                // Windowed editor: edits are disabled in Large mode (the
                // retained buffer is the source of truth; use Open/Clear
                // or paste in Standard mode to edit). Binding is read-only
                // in effect because textDidChange is gated by isLargeFileMode.
                LineNumberedJSONEditor(
                    text: Binding(
                        get: { viewModel.windowText },
                        set: { _ in }
                    ),
                    pendingSelectionToken: viewModel.pendingSelectionToken,
                    pendingSelectionRange: viewModel.pendingSelectionUTF16
                )
            } else {
                if viewModel.isInputPreview && !viewModel.isEditingFullInput {
                    HStack(alignment: .center) {
                        Text("Showing 50 KB read-only preview of \(viewModel.inputText.utf8.count) bytes • Full input preserved for Format/Minify")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Edit Full Text") {
                            viewModel.isEditingFullInput = true
                        }
                        .buttonStyle(.link)
                        .font(.caption2)
                    }
                    .padding(4)
                    .background(Color.secondary.opacity(0.1))
                }
                LineNumberedJSONEditor(
                    text: Binding(
                        get: { viewModel.inputPreviewText },
                        set: { viewModel.inputText = $0 }
                    ),
                    isEditable: !viewModel.isInputPreview || viewModel.isEditingFullInput,
                    pendingSelectionToken: viewModel.pendingSelectionToken,
                    pendingSelectionRange: viewModel.pendingSelectionUTF16
                )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(AdaptiveBorderColor(), lineWidth: 1)
        )
    }

    private var outputView: some View {
        VStack(spacing: 0) {
            if viewModel.isOutputStale {
                Text("Output is stale. Format or Minify to update.")
                    .font(.caption2)
                    .foregroundColor(.white)
                    .padding(4)
                    .frame(maxWidth: .infinity)
                    .background(Color.orange.opacity(0.8))
            }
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
