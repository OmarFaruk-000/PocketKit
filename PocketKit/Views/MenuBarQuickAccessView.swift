//
//  MenuBarQuickAccessView.swift
//  PocketKit
//

import SwiftUI
import AppKit

enum QuickAccessTab: String, CaseIterable, Identifiable {
    case convert = "Convert"
    case qr = "QR Code"
    case dev = "Dev Tools"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .convert: return "arrow.left.arrow.right"
        case .qr: return "qrcode"
        case .dev: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var toolSection: ToolSection {
        switch self {
        case .convert: return .unitConverter
        case .qr: return .qrCode
        case .dev: return .textTools
        }
    }
}

enum QuickDevMode: String, CaseIterable, Identifiable {
    case json = "JSON"
    case base64 = "Base64"
    case url = "URL"

    var id: String { rawValue }
}

struct MenuBarQuickAccessView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: QuickAccessTab = .convert
    @State private var copyFeedbackText: String?
    @State private var copyFeedbackTask: Task<Void, Never>?

    // MARK: - Quick Convert State
    @State private var convertCategory: ConversionCategory = .length
    @State private var fromUnitIndex: Int = 4 // Meters
    @State private var toUnitIndex: Int = 7   // Feet
    @State private var fromValueText: String = "1"

    // MARK: - Quick QR State
    @State private var qrInputText: String = "https://apple.com"
    @State private var qrImage: NSImage?
    @State private var qrErrorMessage: String?
    @State private var qrGenerationCounter: UInt64 = 0

    // MARK: - Quick Dev State
    @State private var devMode: QuickDevMode = .json
    @State private var devInputText: String = "{\"app\":\"PocketKit\",\"offline\":true}"
    @State private var devOutputText: String = ""
    @State private var devErrorMessage: String?
    @State private var devGenerationCounter: UInt64 = 0

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Picker("Quick Tool", selection: $selectedTab) {
                ForEach(QuickAccessTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.icon)
                        .tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider()

            Group {
                switch selectedTab {
                case .convert:
                    quickConvertView
                case .qr:
                    quickQRView
                case .dev:
                    quickDevView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(14)

            Divider()

            footerBar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 340, height: 420)
        .onAppear {
            regenerateQRCode()
        }
    }

    // MARK: - Header & Footer

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentColor, .accentColor.opacity(0.8)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 26)

                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text("PocketKit")
                    .font(.system(size: 13, weight: .semibold))
                Text("Quick Access • Offline")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let feedback = copyFeedbackText {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                    Text(feedback)
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.green.opacity(0.12), in: Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                openFullWindow()
            } label: {
                Label("Open Full Window", systemImage: "macwindow")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Quit PocketKit")
            .accessibilityLabel("Quit PocketKit")
        }
    }

    // MARK: - Mode 1: Quick Convert

    private var currentUnits: [NamedDimension] {
        convertCategory.units()
    }

    private var safeFromUnit: NamedDimension {
        guard !currentUnits.isEmpty else {
            return NamedDimension(name: "Unit", symbol: "", baseValue: 1.0)
        }
        let clampedIndex = min(max(fromUnitIndex, 0), currentUnits.count - 1)
        return currentUnits[clampedIndex]
    }

    private var safeToUnit: NamedDimension {
        guard !currentUnits.isEmpty else {
            return NamedDimension(name: "Unit", symbol: "", baseValue: 1.0)
        }
        let clampedIndex = min(max(toUnitIndex, 0), currentUnits.count - 1)
        return currentUnits[clampedIndex]
    }

    private var convertedNumericResult: Double? {
        let cleaned = fromValueText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
        guard let value = Double(cleaned), value.isFinite else { return nil }
        let result = UnitConversionService.shared.convert(value: value, from: safeFromUnit, to: safeToUnit)
        return result.isFinite ? result : nil
    }

    private var formattedConversionResult: String {
        guard let result = convertedNumericResult else { return "—" }
        if abs(result) >= 1e12 || (abs(result) > 0 && abs(result) < 1e-4) {
            let formatter = NumberFormatter()
            formatter.numberStyle = .scientific
            formatter.positiveFormat = "0.00e+00"
            formatter.maximumFractionDigits = 4
            formatter.exponentSymbol = "e"
            return formatter.string(from: NSNumber(value: result)) ?? "\(result)"
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 4
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: result)) ?? String(format: "%.4f", result)
    }

    private var isTemperatureBelowAbsoluteZero: Bool {
        guard convertCategory == .temperature,
              let kelvinUnit = currentUnits.first(where: { $0.name.contains("Kelvin") }),
              let value = Double(fromValueText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")) else {
            return false
        }
        let kelvin = UnitConversionService.shared.convert(value: value, from: safeFromUnit, to: kelvinUnit)
        return kelvin < -1e-9
    }

    private var quickConvertView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Category")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Category", selection: $convertCategory) {
                    ForEach(ConversionCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .onChange(of: convertCategory) { _, newCategory in
                    let units = newCategory.units()
                    fromUnitIndex = 0
                    toUnitIndex = units.count > 1 ? 1 : 0
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    TextField("Enter value", text: $fromValueText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))

                    Button {
                        if let text = NSPasteboard.general.string(forType: .string) {
                            fromValueText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.bordered)
                    .help("Paste value from Clipboard")
                    .accessibilityLabel("Paste value from Clipboard")
                }

                HStack(spacing: 8) {
                    Picker("From", selection: $fromUnitIndex) {
                        ForEach(Array(currentUnits.enumerated()), id: \.offset) { index, unit in
                            Text(unit.name).tag(index)
                        }
                    }
                    .labelsHidden()

                    Button {
                        let previousFrom = fromUnitIndex
                        fromUnitIndex = toUnitIndex
                        toUnitIndex = previousFrom
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .help("Swap Units")
                    .accessibilityLabel("Swap Units")

                    Picker("To", selection: $toUnitIndex) {
                        ForEach(Array(currentUnits.enumerated()), id: \.offset) { index, unit in
                            Text(unit.name).tag(index)
                        }
                    }
                    .labelsHidden()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Result")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(formattedConversionResult)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .textSelection(.enabled)

                    Text(safeToUnit.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Spacer()
                }

                if isTemperatureBelowAbsoluteZero {
                    Label("Below absolute zero", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AdaptiveCardBackground(), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(AdaptiveBorderColor(), lineWidth: 1)
            )

            Spacer(minLength: 0)

            Button {
                let copyValue = "\(formattedConversionResult) \(safeToUnit.symbol)"
                PasteboardHelper.copy(text: copyValue)
                showCopyFeedback("Copied!")
            } label: {
                Label("Copy Result", systemImage: "doc.on.doc")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(convertedNumericResult == nil)
        }
    }

    // MARK: - Mode 2: Quick QR

    private var quickQRView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                TextField("Enter URL or text...", text: $qrInputText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onChange(of: qrInputText) { _, _ in
                        regenerateQRCode()
                    }

                if !qrInputText.isEmpty {
                    Button {
                        qrInputText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear Input")
                    .accessibilityLabel("Clear Input")
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AdaptiveCardBackground())
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AdaptiveBorderColor(), lineWidth: 1)
                    )

                if let image = qrImage {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(12)
                } else if let error = qrErrorMessage {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 20))
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("Enter text or paste from clipboard")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 8) {
                Button {
                    if let string = NSPasteboard.general.string(forType: .string) {
                        qrInputText = string
                    }
                } label: {
                    Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    guard let image = qrImage else { return }
                    PasteboardHelper.copy(image: image)
                    showCopyFeedback("Copied QR!")
                } label: {
                    Label("Copy QR Image", systemImage: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(qrImage == nil)
            }
        }
    }

    // MARK: - Mode 3: Quick Dev

    private var quickDevView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Picker("Dev Tool", selection: $devMode) {
                    ForEach(QuickDevMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: devMode) { _, _ in
                    devErrorMessage = nil
                    devOutputText = ""
                }

                Button {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        devInputText = text
                        devErrorMessage = nil
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .help("Paste from Clipboard")
                .accessibilityLabel("Paste from Clipboard")

                Button {
                    devGenerationCounter += 1
                    devInputText = ""
                    devOutputText = ""
                    devErrorMessage = nil
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .help("Clear")
                .accessibilityLabel("Clear")
            }

            TextEditor(text: $devInputText)
                .font(.system(size: 11, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 82)
                .background(AdaptiveCardBackground(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(AdaptiveBorderColor(), lineWidth: 1)
                )

            HStack(spacing: 8) {
                switch devMode {
                case .json:
                    Button {
                        runQuickJSON(minify: false)
                    } label: {
                        Label("Format", systemImage: "wand.and.rays")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        runQuickJSON(minify: true)
                    } label: {
                        Label("Minify", systemImage: "scissors")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                case .base64:
                    Button {
                        runQuickBase64(decode: false)
                    } label: {
                        Label("Encode", systemImage: "lock.doc")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        runQuickBase64(decode: true)
                    } label: {
                        Label("Decode", systemImage: "lock.open.doc")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                case .url:
                    Button {
                        runQuickURL(decode: false)
                    } label: {
                        Label("Encode", systemImage: "link")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        runQuickURL(decode: true)
                    } label: {
                        Label("Decode", systemImage: "link.badge.plus")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }

            ScrollView {
                if let error = devErrorMessage {
                    Text(error)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                } else if devOutputText.isEmpty {
                    Text("Output will appear here")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(devOutputText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AdaptiveCardBackground(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AdaptiveBorderColor(), lineWidth: 1)
            )

            Button {
                PasteboardHelper.copy(text: devOutputText)
                showCopyFeedback("Copied!")
            } label: {
                Label("Copy Output", systemImage: "doc.on.doc")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(devOutputText.isEmpty)
        }
    }

    // MARK: - Actions

    private func regenerateQRCode() {
        qrGenerationCounter += 1
        let currentGeneration = qrGenerationCounter

        let trimmed = qrInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            qrImage = nil
            qrErrorMessage = nil
            return
        }

        let capacity = QRCodeService.byteCapacity(for: .medium, hasLogo: false)
        guard qrInputText.utf8.count <= capacity else {
            qrImage = nil
            qrErrorMessage = "Input exceeds QR capacity (\(capacity) bytes)"
            return
        }

        qrErrorMessage = nil
        let payload = qrInputText

        Task {
            let result = QRCodeService.shared.generate(
                payload: payload,
                correctionLevel: .medium,
                foregroundColor: .black,
                backgroundColor: .white,
                dimension: 512,
                margin: 2,
                logo: nil
            )
            guard qrGenerationCounter == currentGeneration else { return }
            qrImage = result.image
        }
    }

    private func runQuickJSON(minify: Bool) {
        devGenerationCounter += 1
        let generation = devGenerationCounter
        let input = devInputText

        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            devOutputText = ""
            devErrorMessage = "Enter JSON input first."
            return
        }

        let service = DeveloperToolService.shared
        Task.detached(priority: .userInitiated) {
            do {
                let output = minify ? try service.minifyJSON(input) : try service.formatJSON(input)
                await MainActor.run {
                    guard devGenerationCounter == generation else { return }
                    devOutputText = output
                    devErrorMessage = nil
                }
            } catch {
                await MainActor.run {
                    guard devGenerationCounter == generation else { return }
                    devOutputText = ""
                    devErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func runQuickBase64(decode: Bool) {
        let input = devInputText
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            devOutputText = ""
            devErrorMessage = "Enter text input first."
            return
        }

        if decode {
            if let decoded = DeveloperToolService.shared.decodeBase64(input) {
                devOutputText = decoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Invalid Base64 string."
            }
        } else {
            if let encoded = DeveloperToolService.shared.encodeBase64(input) {
                devOutputText = encoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Unable to encode input as Base64."
            }
        }
    }

    private func runQuickURL(decode: Bool) {
        let input = devInputText
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            devOutputText = ""
            devErrorMessage = "Enter URL or text input first."
            return
        }

        if decode {
            if let decoded = DeveloperToolService.shared.urlDecode(input) {
                devOutputText = decoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Invalid percent-encoded URL string."
            }
        } else {
            if let encoded = DeveloperToolService.shared.urlEncode(input, mode: .full) {
                devOutputText = encoded
                devErrorMessage = nil
            } else {
                devOutputText = ""
                devErrorMessage = "Unable to URL-encode input."
            }
        }
    }

    private func showCopyFeedback(_ message: String) {
        copyFeedbackTask?.cancel()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            copyFeedbackText = message
        }
        copyFeedbackTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    copyFeedbackText = nil
                }
            }
        }
    }

    private func openFullWindow() {
        let targetTool = selectedTab.toolSection
        NSApp.activate(ignoringOtherApps: true)

        let existingMainWindow = NSApp.windows.first { window in
            !(window is NSPanel) &&
            window.canBecomeMain &&
            (window.isVisible || window.isMiniaturized)
        }

        if let existingMainWindow {
            if existingMainWindow.isMiniaturized {
                existingMainWindow.deminiaturize(nil)
            }
            existingMainWindow.makeKeyAndOrderFront(nil)
            NotificationCenter.default.post(
                name: Notification.Name("NavigateToTool"),
                object: nil,
                userInfo: ["tool": targetTool]
            )
        } else {
            openWindow(id: "main")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                NotificationCenter.default.post(
                    name: Notification.Name("NavigateToTool"),
                    object: nil,
                    userInfo: ["tool": targetTool]
                )
            }
        }

        dismiss()
    }
}

#Preview {
    MenuBarQuickAccessView()
}
