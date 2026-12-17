//
//  QRCodeViewModel.swift
//  PocketKit
//

import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit
import UniformTypeIdentifiers

enum QRScanVerificationState: Equatable, Sendable {
    case idle
    case verifying
    case verified
    case failed
}

@Observable
final class QRCodeViewModel {
    var selectedType: QRType = .urlText {
        didSet { generateQRCode() }
    }

    // URL / Text
    var inputText: String = "https://apple.com" {
        didSet { generateQRCode() }
    }

    // Wi-Fi
    var wifiSSID: String = "" {
        didSet { generateQRCode() }
    }
    var wifiPassword: String = "" {
        didSet { generateQRCode() }
    }
    var wifiEncryption: String = "WPA/WPA2" {
        didSet { generateQRCode() }
    }
    var wifiIsHidden: Bool = false {
        didSet { generateQRCode() }
    }

    // vCard
    var contactName: String = "" {
        didSet { generateQRCode() }
    }
    var contactOrganization: String = "" {
        didSet { generateQRCode() }
    }
    var contactTitle: String = "" {
        didSet { generateQRCode() }
    }
    var contactPhone: String = "" {
        didSet { generateQRCode() }
    }
    var contactEmail: String = "" {
        didSet { generateQRCode() }
    }
    var contactWebsite: String = "" {
        didSet { generateQRCode() }
    }
    var contactAddress: String = "" {
        didSet { generateQRCode() }
    }

    var foregroundColor: Color = .black {
        didSet { generateQRCode() }
    }
    var backgroundColor: Color = .white {
        didSet { generateQRCode() }
    }

    // Step 2 Studio Styling Options
    var moduleStyle: QRModuleStyle = .sharp {
        didSet { generateQRCode() }
    }
    var finderEyeStyle: QRFinderEyeStyle = .square {
        didSet { generateQRCode() }
    }
    var isTransparentBackground: Bool = false {
        didSet { generateQRCode() }
    }
    var useGradient: Bool = false {
        didSet { generateQRCode() }
    }
    var gradientEndColor: Color = QRStyleOptions.defaultGradientEndColor {
        didSet { generateQRCode() }
    }
    var gradientDirection: QRGradientDirection = .diagonal {
        didSet { generateQRCode() }
    }

    var styleOptions: QRStyleOptions {
        QRStyleOptions(
            moduleStyle: moduleStyle,
            finderEyeStyle: finderEyeStyle,
            isTransparentBackground: isTransparentBackground,
            useGradient: useGradient,
            gradientEndColor: gradientEndColor,
            gradientDirection: gradientDirection
        )
    }

    /// Per-mode isolated logo storage so choosing/removing a logo in one mode
    /// never bleeds into other QR modes.
    private var logosByMode: [QRType: NSImage] = [:]

    /// User's chosen error correction level when the active mode has no logo.
    private var storedCorrectionLevel: QRCorrectionLevel = .medium

    /// True when the currently active mode has a logo and error correction is auto-locked to High.
    var isErrorCorrectionLocked: Bool {
        logo != nil
    }

    /// Active mode's effective error correction level. Automatically locks to `.high`
    /// while the active mode has a logo and immediately restores the user's normal
    /// selection when switching to a logo-free mode or removing the logo.
    var correctionLevel: QRCorrectionLevel {
        get {
            logo != nil ? .high : storedCorrectionLevel
        }
        set {
            guard logo == nil else { return }
            storedCorrectionLevel = newValue
            generateQRCode()
        }
    }

    var outputDimension: CGFloat = 1024
    var margin: CGFloat = 2 {
        didSet { generateQRCode() }
    }

    /// Backward-compatible computed property scoped strictly to the currently active mode.
    var logo: NSImage? {
        get { logosByMode[selectedType] }
        set {
            if let newValue {
                logosByMode[selectedType] = newValue
            } else {
                logosByMode.removeValue(forKey: selectedType)
            }
            generateQRCode()
        }
    }

    /// Bridged alias for the currently active mode's logo image.
    var logoImage: NSImage? {
        get { logo }
        set { logo = newValue }
    }

    var isGenerating: Bool = false

    /// Non-intrusive validation message (capacity overflow etc.), shown under the preview.
    private(set) var validationMessage: String?

    /// Exact WCAG 2.x contrast ratio between foreground (worst-case if gradient is enabled)
    /// and background colors.
    var contrastRatio: Double {
        let primaryRatio = QRCodeService.shared.calculateContrastRatio(
            foreground: foregroundColor,
            background: backgroundColor
        )
        guard useGradient else { return primaryRatio }
        let endRatio = QRCodeService.shared.calculateContrastRatio(
            foreground: gradientEndColor,
            background: backgroundColor
        )
        return min(primaryRatio, endRatio)
    }

    /// True when foreground is darker than background (conventional, most-scannable polarity).
    var isForegroundDarkerThanBackground: Bool {
        let bgLuminance = QRCodeService.shared.calculateRelativeLuminance(of: backgroundColor)
        let fgDarker = QRCodeService.shared.calculateRelativeLuminance(of: foregroundColor) < bgLuminance
        guard useGradient else { return fgDarker }
        let endDarker = QRCodeService.shared.calculateRelativeLuminance(of: gradientEndColor) < bgLuminance
        return fgDarker && endDarker
    }

    /// Computed contrast label for UI.
    var contrastMessage: String {
        if isTransparentBackground {
            return "Transparent BG • Check surface contrast"
        }
        let ratio = contrastRatio
        let formatted = String(format: "%.1f", ratio)
        if ratio >= 4.5 {
            return isForegroundDarkerThanBackground
                ? "Scan Ready • High Contrast (\(formatted):1)"
                : "Inverted Colors • Some Scanners May Struggle"
        } else if ratio >= 3.0 {
            return isForegroundDarkerThanBackground
                ? "Moderate Contrast (\(formatted):1) • Test Scan"
                : "Inverted Colors • Some Scanners May Struggle"
        } else {
            return "Low Contrast (\(formatted):1) • May Fail to Scan"
        }
    }

    /// Color for contrast badge (Green/Amber/Red, or neutral secondary on transparent background).
    var contrastColor: Color {
        if isTransparentBackground {
            return .secondary
        }
        if contrastRatio >= 4.5 && isForegroundDarkerThanBackground {
            return .green
        } else if contrastRatio >= 3.0 {
            return .orange
        } else {
            return .red
        }
    }

    // MARK: - Vision Scan Verification Status

    /// Live status of Apple Vision QR decode verification on the rendered preview image.
    private(set) var scanVerificationState: QRScanVerificationState = .idle

    /// True when the active foreground (or gradient average) is dark enough to test against white.
    private var isDarkForegroundForTestBackdrop: Bool {
        let primaryLuminance = QRCodeService.shared.calculateRelativeLuminance(of: foregroundColor)
        if useGradient {
            let endLuminance = QRCodeService.shared.calculateRelativeLuminance(of: gradientEndColor)
            return ((primaryLuminance + endLuminance) / 2.0) < 0.5
        }
        return primaryLuminance < 0.5
    }

    /// Honest primary status message backed by real Apple Vision QR decoding.
    var scanStatusMessage: String {
        switch scanVerificationState {
        case .idle, .verifying:
            return "Verifying scan..."
        case .verified:
            if isTransparentBackground {
                return "Transparent BG • Geometry verified, check surface contrast"
            }
            let ratio = contrastRatio
            let formatted = String(format: "%.1f", ratio)
            if ratio >= 4.5 {
                return isForegroundDarkerThanBackground
                    ? "Scan-Verified • High Contrast (\(formatted):1)"
                    : "Scan-Verified • Inverted Colors (\(formatted):1)"
            } else {
                return "Scan-Verified • Low Contrast (\(formatted):1)"
            }
        case .failed:
            return "Hard to Scan"
        }
    }

    /// Actionable hint shown when Vision fails to decode the rendered QR code.
    var scanStatusHint: String? {
        guard scanVerificationState == .failed else { return nil }
        if margin < 2 {
            return "Increase Quiet Zone (2+)"
        }
        if !isTransparentBackground && contrastRatio < 4.5 {
            return "Increase color contrast"
        }
        if !isTransparentBackground && !isForegroundDarkerThanBackground {
            return "Swap to dark foreground on light background"
        }
        if logo != nil && (moduleStyle == .dots || finderEyeStyle == .circle) {
            return "Try Rounded/Soft or remove logo"
        }
        if moduleStyle == .dots || finderEyeStyle == .circle {
            return "Try Rounded/Soft or higher Quiet Zone"
        }
        if logo != nil {
            return "Try higher Quiet Zone or simpler logo"
        }
        return "Try Rounded/Soft or higher Quiet Zone"
    }

    /// Full badge text combining verification status and any actionable hint.
    var scanStatusDisplayText: String {
        if let hint = scanStatusHint {
            return "\(scanStatusMessage) • \(hint)"
        }
        return scanStatusMessage
    }

    /// Badge tint color: Green only when Vision succeeds and contrast is healthy;
    /// Amber when Vision succeeds with low/inverted contrast; Red when Vision fails.
    var scanStatusColor: Color {
        switch scanVerificationState {
        case .idle, .verifying:
            return .secondary
        case .verified:
            if isTransparentBackground {
                return .secondary
            }
            return (contrastRatio >= 4.5 && isForegroundDarkerThanBackground) ? .green : .orange
        case .failed:
            return .red
        }
    }

    /// SF Symbol paired with the scan status badge.
    var scanStatusSymbolName: String? {
        switch scanVerificationState {
        case .idle, .verifying:
            return nil
        case .verified:
            if isTransparentBackground {
                return "checkmark.circle"
            }
            return (contrastRatio >= 4.5 && isForegroundDarkerThanBackground)
                ? "checkmark.seal.fill"
                : "exclamationmark.triangle.fill"
        case .failed:
            return "exclamationmark.triangle.fill"
        }
    }

    func swapColors() {
        let oldForeground = foregroundColor
        foregroundColor = backgroundColor
        backgroundColor = oldForeground
    }

    private(set) var qrImage: NSImage?
    private(set) var pngData: Data?
    private(set) var svgData: String?

    private var generationCounter: UInt64 = 0
    private var verificationTask: Task<Void, Never>?

    private var isPayloadValid: Bool {
        switch selectedType {
        case .urlText:
            return !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .wifi:
            return !wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .vcard:
            return [contactName, contactPhone, contactEmail]
                .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    var payload: String {
        switch selectedType {
        case .urlText:
            return inputText
        case .wifi:
            let ssid = wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines)
            let escapedSSID = QRCodeService.escapeWifiString(ssid)
            if wifiEncryption == "None" {
                return "WIFI:T:nopass;S:\(escapedSSID);H:\(wifiIsHidden ? "true" : "false");;"
            }
            let encryption = wifiEncryption == "WPA/WPA2" ? "WPA" : wifiEncryption
            let escapedPassword = QRCodeService.escapeWifiString(wifiPassword)
            return "WIFI:T:\(encryption);S:\(escapedSSID);P:\(escapedPassword);H:\(wifiIsHidden ? "true" : "false");;"
        case .vcard:
            var lines = ["BEGIN:VCARD", "VERSION:3.0"]
            let name = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            let org = contactOrganization.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = contactTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let phone = contactPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let email = contactEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            let website = contactWebsite.trimmingCharacters(in: .whitespacesAndNewlines)
            let address = contactAddress.trimmingCharacters(in: .whitespacesAndNewlines)

            if !name.isEmpty {
                lines.append("\(QRCodeService.structuredNameLine(forFullName: name))")
                lines.append("FN:\(QRCodeService.escapeVCardString(name))")
            }
            if !org.isEmpty { lines.append("ORG:\(QRCodeService.escapeVCardString(org))") }
            if !title.isEmpty { lines.append("TITLE:\(QRCodeService.escapeVCardString(title))") }
            if !phone.isEmpty { lines.append("TEL:\(QRCodeService.escapeVCardString(phone))") }
            if !email.isEmpty { lines.append("EMAIL:\(QRCodeService.escapeVCardString(email))") }
            if !website.isEmpty { lines.append("URL:\(QRCodeService.escapeVCardString(website))") }
            if !address.isEmpty {
                // ADR: POBox;Extended;Street;Locality;Region;PostalCode;Country
                lines.append("ADR:;;\(QRCodeService.escapeVCardString(address));;;;")
            }
            lines.append("END:VCARD")
            return lines.joined(separator: "\r\n")
        }
    }

    init() {
        generateQRCode()
    }

    func generateQRCode() {
        // Increment counter immediately to invalidate previous tasks
        let currentGeneration = generationCounter + 1
        generationCounter = currentGeneration
        verificationTask?.cancel()
        verificationTask = nil

        guard isPayloadValid else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            validationMessage = nil
            scanVerificationState = .idle
            return
        }

        let payloadBytes = payload.utf8.count
        let capacity = QRCodeService.byteCapacity(for: correctionLevel, hasLogo: logo != nil)
        guard payloadBytes <= capacity else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            validationMessage = "Content exceeds QR capacity for current error correction level"
            scanVerificationState = .idle
            return
        }
        validationMessage = nil

        isGenerating = true

        let payload = self.payload
        let correctionLevel = self.correctionLevel
        let foregroundColor = self.foregroundColor
        let backgroundColor = self.backgroundColor
        let dimension = self.outputDimension
        let margin = self.margin
        let logo = self.logo
        let styleOptions = self.styleOptions
        let isDarkForeground = self.isDarkForegroundForTestBackdrop

        Task.detached(priority: .userInitiated) { [weak self] in
            let result = await QRCodeService.shared.generate(
                payload: payload,
                correctionLevel: correctionLevel,
                foregroundColor: foregroundColor,
                backgroundColor: backgroundColor,
                dimension: dimension,
                margin: margin,
                logo: logo,
                style: styleOptions
            )

            await MainActor.run {
                guard let self, self.generationCounter == currentGeneration else { return }
                self.qrImage = result.image
                self.pngData = result.data
                self.svgData = result.svgString
                self.isGenerating = false

                let renderedCGImage = result.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                self.scheduleScanVerification(
                    cgImage: renderedCGImage,
                    expectedPayload: payload,
                    isTransparentBackground: styleOptions.isTransparentBackground,
                    isDarkForeground: isDarkForeground,
                    generation: currentGeneration
                )
            }
        }
    }

    private func scheduleScanVerification(
        cgImage: CGImage?,
        expectedPayload: String,
        isTransparentBackground: Bool,
        isDarkForeground: Bool,
        generation: UInt64
    ) {
        verificationTask?.cancel()
        verificationTask = nil

        guard let cgImage else {
            scanVerificationState = .idle
            return
        }

        scanVerificationState = .verifying

        verificationTask = Task { [weak self] in
            // Short debounce so rapid slider or color-picker edits cancel cleanly at 60fps
            do {
                try await Task.sleep(nanoseconds: 100_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }

            let result = await Task.detached(priority: .utility) {
                QRCodeService.verifyQRCode(
                    cgImage: cgImage,
                    expectedPayload: expectedPayload,
                    isTransparentBackground: isTransparentBackground,
                    isDarkForeground: isDarkForeground
                )
            }.value

            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.generationCounter == generation else { return }
                self.scanVerificationState = result.isVerified ? .verified : .failed
            }
        }
    }

    @MainActor
    func exportSVG() async -> Bool {
        guard let svgData else { return false }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code as SVG"
        panel.nameFieldStringValue = "QRCode.svg"

        return await withCheckedContinuation { continuation in
            panel.begin { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: false)
                    return
                }
                do {
                    try svgData.write(to: url, atomically: true, encoding: .utf8)
                    continuation.resume(returning: true)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    func copyToClipboard() -> Bool {
        guard let qrImage else { return false }
        PasteboardHelper.copy(image: qrImage)
        return true
    }

    @MainActor
    func exportPNG() async -> Bool {
        guard let qrImage else { return false }
        let cachedPNGData = self.pngData

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code"
        panel.nameFieldStringValue = "QRCode.png"

        return await withCheckedContinuation { continuation in
            panel.begin { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: false)
                    return
                }
                if let cachedPNGData {
                    do {
                        try cachedPNGData.write(to: url, options: .atomic)
                        continuation.resume(returning: true)
                        return
                    } catch {
                        continuation.resume(returning: false)
                        return
                    }
                }
                let success = self.saveImage(qrImage, to: url)
                continuation.resume(returning: success)
            }
        }
    }

    @MainActor
    func selectLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        let targetType = self.selectedType
        panel.begin { response in
            guard response == .OK,
                  let url = panel.url,
                  let image = NSImage(contentsOf: url) else {
                return
            }
            self.logosByMode[targetType] = image
            if self.selectedType == targetType {
                self.generateQRCode()
            }
        }
    }

    func removeLogo() {
        logosByMode.removeValue(forKey: selectedType)
        generateQRCode()
    }

    func applySample() {
        switch selectedType {
        case .urlText:
            inputText = "https://apple.com"
        case .wifi:
            wifiSSID = "MyWiFi"
            wifiPassword = "password123"
            wifiEncryption = "WPA/WPA2"
            wifiIsHidden = false
        case .vcard:
            contactName = "John Doe"
            contactPhone = "123-456-7890"
            contactEmail = "john.doe@example.com"
            contactWebsite = "https://example.com"
        }
    }

    private func saveImage(_ image: NSImage, to url: URL) -> Bool {
        guard let tiffData = image.tiffRepresentation,
              let bitmapImage = NSBitmapImageRep(data: tiffData),
              let pngData = bitmapImage.representation(using: .png, properties: [:]) else {
            return false
        }

        do {
            try pngData.write(to: url)
            return true
        } catch {
            return false
        }
    }
}
