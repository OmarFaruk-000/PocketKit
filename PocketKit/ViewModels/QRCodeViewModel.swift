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

enum QRPDFExportOutcome: Equatable, Sendable {
    case saved(QRPDFColorSpace)
    case cancelled
    case failed(String)
}

struct QRFeedbackBanner: Equatable, Sendable {
    let id: UUID
    let message: String
    let isError: Bool

    nonisolated init(id: UUID = UUID(), message: String, isError: Bool = false) {
        self.id = id
        self.message = message
        self.isError = isError
    }
}

/// Lightweight `Sendable` `Transferable` payload backing native macOS `ShareLink`
/// so AirDrop, Notes, Add to Photos, Freeform, and Mail reliably receive a crisp PNG.
struct ShareableQRPNG: Transferable, Sendable {
    let pngData: Data
    let suggestedFilename: String

    nonisolated init(pngData: Data, suggestedFilename: String = "PocketKit-QR.png") {
        self.pngData = pngData
        self.suggestedFilename = suggestedFilename
    }

    nonisolated static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { item in
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("PocketKitShare", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let fileURL = directory.appendingPathComponent(item.suggestedFilename, isDirectory: false)
            try item.pngData.write(to: fileURL, options: .atomic)
            return SentTransferredFile(fileURL)
        }
        DataRepresentation(exportedContentType: .png) { item in
            item.pngData
        }
    }
}

@Observable
final class QRCodeViewModel {
    static let maxCaptionLength: Int = QRStyleOptions.maxCaptionLength

    private struct CenterMarkConfiguration {
        var type: QRCenterMarkType = .none
        var symbolPreset: QRCenterSymbolPreset
        var customImage: NSImage? = nil
        var backingShape: QRCenterBackingShape = .roundedSquare
        var scale: Double = QRStyleOptions.defaultCenterScale
        var imageFitMode: QRCenterImageFitMode = .fit
    }

    private struct CaptionConfiguration {
        var text: String = ""
        var position: QRCaptionPosition = .bottom
        var fontStyle: QRCaptionFontStyle = .sfPro
        var weight: QRCaptionWeight = .semibold
        var size: Double = QRStyleOptions.defaultCaptionSize
        var useCustomColor: Bool = false
        var color: Color = QRStyleOptions.defaultCaptionColor
    }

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

    // MARK: - Step 3 Per-Mode Center Mark & Smart Auto-Boost State

    /// Per-mode isolated center mark configuration so each QR mode (`URL / Text`,
    /// `Wi-Fi`, `Contact`) independently remembers its own mark type, symbol,
    /// custom image, fit mode, backing shape, and scale.
    private var centerMarkByMode: [QRType: CenterMarkConfiguration] = [:]

    private static func defaultSymbolPreset(for mode: QRType) -> QRCenterSymbolPreset {
        switch mode {
        case .urlText: return .link
        case .wifi: return .wifi
        case .vcard: return .contact
        }
    }

    private func centerMarkConfig(for mode: QRType) -> CenterMarkConfiguration {
        centerMarkByMode[mode] ?? CenterMarkConfiguration(symbolPreset: Self.defaultSymbolPreset(for: mode))
    }

    var centerMarkType: QRCenterMarkType {
        get { centerMarkConfig(for: selectedType).type }
        set {
            var config = centerMarkConfig(for: selectedType)
            guard config.type != newValue else { return }
            config.type = newValue
            centerMarkByMode[selectedType] = config
            generateQRCode()
        }
    }

    var centerSymbolPreset: QRCenterSymbolPreset {
        get { centerMarkConfig(for: selectedType).symbolPreset }
        set {
            var config = centerMarkConfig(for: selectedType)
            guard config.symbolPreset != newValue else { return }
            config.symbolPreset = newValue
            centerMarkByMode[selectedType] = config
            generateQRCode()
        }
    }

    var centerBackingShape: QRCenterBackingShape {
        get { centerMarkConfig(for: selectedType).backingShape }
        set {
            var config = centerMarkConfig(for: selectedType)
            guard config.backingShape != newValue else { return }
            config.backingShape = newValue
            centerMarkByMode[selectedType] = config
            generateQRCode()
        }
    }

    var centerScale: Double {
        get { centerMarkConfig(for: selectedType).scale }
        set {
            let clamped = QRStyleOptions.clampedCenterScale(newValue)
            var config = centerMarkConfig(for: selectedType)
            guard config.scale != clamped else { return }
            config.scale = clamped
            centerMarkByMode[selectedType] = config
            generateQRCode()
        }
    }

    var centerImageFitMode: QRCenterImageFitMode {
        get { centerMarkConfig(for: selectedType).imageFitMode }
        set {
            var config = centerMarkConfig(for: selectedType)
            guard config.imageFitMode != newValue else { return }
            config.imageFitMode = newValue
            centerMarkByMode[selectedType] = config
            generateQRCode()
        }
    }

    /// Active SF Symbol name rendered on the QR code when the active mode uses `.symbol`.
    var activeCenterSymbolName: String? {
        centerMarkType == .symbol ? centerSymbolPreset.symbolName : nil
    }

    /// Active custom logo rendered on the QR code when the active mode uses `.image`.
    var activeCenterImage: NSImage? {
        centerMarkType == .image ? centerMarkConfig(for: selectedType).customImage : nil
    }

    private static func aspectRatioDimensions(for image: NSImage) -> CGSize? {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           cgImage.width > 0, cgImage.height > 0 {
            return CGSize(width: cgImage.width, height: cgImage.height)
        }
        if let rep = image.representations.first(where: { $0.pixelsWide > 0 && $0.pixelsHigh > 0 }) {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        if image.size.width > 0, image.size.height > 0 {
            return image.size
        }
        return nil
    }

    /// True when the active mode has a custom center image whose aspect ratio
    /// deviates from 1:1 by more than 8% (`abs((width / height) - 1.0) > 0.08`).
    var isCenterImageNonSquare: Bool {
        guard let image = activeCenterImage,
              let size = Self.aspectRatioDimensions(for: image),
              size.height > 0 else {
            return false
        }
        let ratio = Double(size.width / size.height)
        return abs(ratio - 1.0) > 0.08
    }

    /// Concise human-readable ratio for non-square custom center images
    /// (snapping cleanly to familiar labels like `"16:9"`, `"4:3"`, `"3:2"`, `"2:1"`,
    /// or simplified `"W:1"` / `"1:H"` when outside the 5% snap tolerance).
    var centerImageAspectLabel: String? {
        guard isCenterImageNonSquare,
              let image = activeCenterImage,
              let size = Self.aspectRatioDimensions(for: image),
              size.height > 0 else {
            return nil
        }

        let ratio = Double(size.width / size.height)
        let knownRatios: [(label: String, value: Double)] = [
            ("16:9", 16.0 / 9.0),
            ("9:16", 9.0 / 16.0),
            ("4:3", 4.0 / 3.0),
            ("3:4", 3.0 / 4.0),
            ("3:2", 3.0 / 2.0),
            ("2:3", 2.0 / 3.0),
            ("2:1", 2.0),
            ("1:2", 0.5)
        ]

        if let closest = knownRatios.min(by: {
            abs(ratio - $0.value) / $0.value < abs(ratio - $1.value) / $1.value
        }) {
            let relativeError = abs(ratio - closest.value) / closest.value
            if relativeError <= 0.05 {
                return closest.label
            }
        }

        func formatRatioComponent(_ value: Double) -> String {
            let rounded = (value * 10).rounded() / 10
            if rounded.truncatingRemainder(dividingBy: 1) == 0 {
                return String(Int(rounded))
            }
            return String(format: "%.1f", rounded)
        }

        if ratio >= 1.0 {
            return "\(formatRatioComponent(ratio)):1"
        } else {
            return "1:\(formatRatioComponent(1.0 / ratio))"
        }
    }

    /// True when the active mode has a rendered center mark (an SF Symbol or a chosen image).
    var hasActiveCenterMark: Bool {
        let config = centerMarkConfig(for: selectedType)
        switch config.type {
        case .none:
            return false
        case .symbol:
            return true
        case .image:
            return config.customImage != nil
        }
    }

    /// When `true` and the active mode has an active center mark (`.symbol` or `.image`),
    /// automatically enforces `Error Correction = .high` (30%).
    var autoBoostErrorCorrectionForCenterMark: Bool = true {
        didSet { generateQRCode() }
    }

    // MARK: - Step 4 Per-Mode Caption State

    /// Per-mode isolated caption configuration so each QR mode (`URL / Text`,
    /// `Wi-Fi`, `Contact`) independently remembers its own label text, position,
    /// typeface, weight, and proportional size.
    private var captionByMode: [QRType: CaptionConfiguration] = [:]

    private func captionConfig(for mode: QRType) -> CaptionConfiguration {
        captionByMode[mode] ?? CaptionConfiguration()
    }

    var captionText: String {
        get { captionConfig(for: selectedType).text }
        set {
            let singleLine = newValue
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
            let limited = String(singleLine.prefix(Self.maxCaptionLength))
            var config = captionConfig(for: selectedType)
            let changed = config.text != limited
            guard changed || newValue != limited else { return }
            config.text = limited
            captionByMode[selectedType] = config
            if changed {
                generateQRCode()
            }
        }
    }

    var captionPosition: QRCaptionPosition {
        get { captionConfig(for: selectedType).position }
        set {
            var config = captionConfig(for: selectedType)
            guard config.position != newValue else { return }
            config.position = newValue
            captionByMode[selectedType] = config
            generateQRCode()
        }
    }

    var captionFontStyle: QRCaptionFontStyle {
        get { captionConfig(for: selectedType).fontStyle }
        set {
            var config = captionConfig(for: selectedType)
            guard config.fontStyle != newValue else { return }
            config.fontStyle = newValue
            captionByMode[selectedType] = config
            generateQRCode()
        }
    }

    var captionWeight: QRCaptionWeight {
        get { captionConfig(for: selectedType).weight }
        set {
            var config = captionConfig(for: selectedType)
            guard config.weight != newValue else { return }
            config.weight = newValue
            captionByMode[selectedType] = config
            generateQRCode()
        }
    }

    var captionSize: Double {
        get { captionConfig(for: selectedType).size }
        set {
            let clamped = QRStyleOptions.clampedCaptionSize(newValue)
            var config = captionConfig(for: selectedType)
            guard config.size != clamped else { return }
            config.size = clamped
            captionByMode[selectedType] = config
            generateQRCode()
        }
    }

    var useCustomCaptionColor: Bool {
        get { captionConfig(for: selectedType).useCustomColor }
        set {
            var config = captionConfig(for: selectedType)
            guard config.useCustomColor != newValue else { return }
            config.useCustomColor = newValue
            captionByMode[selectedType] = config
            generateQRCode()
        }
    }

    var captionColor: Color {
        get { captionConfig(for: selectedType).color }
        set {
            var config = captionConfig(for: selectedType)
            guard config.color != newValue else { return }
            config.color = newValue
            captionByMode[selectedType] = config
            generateQRCode()
        }
    }

    /// True when the active mode has a non-empty caption after trimming whitespace.
    var hasActiveCaption: Bool {
        !captionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func clearCaption() {
        captionText = ""
    }

    var styleOptions: QRStyleOptions {
        QRStyleOptions(
            moduleStyle: moduleStyle,
            finderEyeStyle: finderEyeStyle,
            isTransparentBackground: isTransparentBackground,
            useGradient: useGradient,
            gradientEndColor: gradientEndColor,
            gradientDirection: gradientDirection,
            centerBackingShape: centerBackingShape,
            centerScale: centerScale,
            centerSymbolName: activeCenterSymbolName,
            centerImageFitMode: centerImageFitMode,
            captionText: captionText,
            captionPosition: captionPosition,
            captionFontStyle: captionFontStyle,
            captionWeight: captionWeight,
            captionSize: captionSize,
            useCustomCaptionColor: useCustomCaptionColor,
            captionColor: captionColor
        )
    }

    /// User's chosen error correction level when error correction is not auto-boosted.
    private var storedCorrectionLevel: QRCorrectionLevel = .medium

    /// True when the currently active mode has an active center mark and Auto-Boost
    /// is enabled, locking error correction to High (30%).
    var isErrorCorrectionLocked: Bool {
        autoBoostErrorCorrectionForCenterMark && hasActiveCenterMark
    }

    /// Active mode's effective error correction level. Automatically locks to `.high`
    /// while Auto-Boost is enabled and the active mode has an active center mark, and
    /// immediately restores the user's normal selection when switching to a mark-free
    /// mode, clearing the mark, or disabling Auto-Boost.
    var correctionLevel: QRCorrectionLevel {
        get {
            isErrorCorrectionLocked ? .high : storedCorrectionLevel
        }
        set {
            guard !isErrorCorrectionLocked else { return }
            storedCorrectionLevel = newValue
            generateQRCode()
        }
    }

    var outputDimension: CGFloat = 1024
    var margin: CGFloat = 2 {
        didSet { generateQRCode() }
    }

    /// Backward-compatible custom logo property scoped strictly to the currently active mode.
    /// Setting a non-nil image switches the active mode's center mark type to `.image`;
    /// clearing it switches back to `.none` if the active mode is currently `.image`.
    var logo: NSImage? {
        get { centerMarkConfig(for: selectedType).customImage }
        set {
            var config = centerMarkConfig(for: selectedType)
            config.customImage = newValue
            if newValue != nil {
                config.type = .image
            } else if config.type == .image {
                config.type = .none
            }
            centerMarkByMode[selectedType] = config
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
        if hasActiveCenterMark && !autoBoostErrorCorrectionForCenterMark && correctionLevel != .high {
            return "Enable High EC or reduce center mark size"
        }
        if hasActiveCenterMark && centerScale > 0.22 {
            return "Reduce center mark size or adjust backing"
        }
        if hasActiveCenterMark && (moduleStyle == .dots || finderEyeStyle == .circle) {
            return "Try Rounded/Soft or smaller center mark"
        }
        if moduleStyle == .dots || finderEyeStyle == .circle {
            return "Try Rounded/Soft or higher Quiet Zone"
        }
        if hasActiveCenterMark {
            return "Try smaller center mark or higher Quiet Zone"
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
    private(set) var latestFeedback: QRFeedbackBanner?

    private var generationCounter: UInt64 = 0
    private var verificationTask: Task<Void, Never>?
    private var importTask: Task<Void, Never>?
    private var isSuppressingGeneration: Bool = false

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

    /// Exact live encoded payload string for the active mode, or empty string
    /// when the active mode's form inputs are empty or incomplete.
    var rawEncodedPayload: String {
        guard isPayloadValid else { return "" }
        return payload
    }

    init() {
        generateQRCode()
    }

    func generateQRCode() {
        guard !isSuppressingGeneration else { return }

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
        let capacity = QRCodeService.byteCapacity(for: correctionLevel, hasLogo: isErrorCorrectionLocked)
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
        let styleOptions = self.styleOptions
        let isDarkForeground = self.isDarkForegroundForTestBackdrop

        guard let job = QRCodeService.shared.prepareRenderJob(
            payload: payload,
            correctionLevel: self.correctionLevel,
            foregroundColor: self.foregroundColor,
            backgroundColor: self.backgroundColor,
            dimension: self.outputDimension,
            margin: self.margin,
            logo: self.activeCenterImage,
            style: styleOptions,
            autoBoostErrorCorrection: self.autoBoostErrorCorrectionForCenterMark
        ) else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            scanVerificationState = .idle
            return
        }

        let isTransparentBackground = styleOptions.isTransparentBackground

        Task { @MainActor [weak self] in
            let output = await Task.detached(priority: .userInitiated) {
                QRCodeService.render(job: job)
            }.value

            guard let self, self.generationCounter == currentGeneration else { return }
            self.qrImage = output.cgImage.map { NSImage(cgImage: $0, size: output.imageSize) }
            self.pngData = output.pngData
            self.svgData = output.svgString
            self.isGenerating = false

            self.scheduleScanVerification(
                cgImage: output.cgImage,
                expectedPayload: payload,
                isTransparentBackground: isTransparentBackground,
                isDarkForeground: isDarkForeground,
                generation: currentGeneration
            )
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

        verificationTask = Task { @MainActor [weak self] in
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
            guard let self, self.generationCounter == generation else { return }
            self.scanVerificationState = result.isVerified ? .verified : .failed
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

    /// Copies the active mode's raw encoded QR payload to the general pasteboard
    /// and publishes a high-contrast confirmation toast.
    @discardableResult
    @MainActor
    func copyRawPayload() -> Bool {
        let raw = rawEncodedPayload
        guard !raw.isEmpty else { return false }
        PasteboardHelper.copy(text: raw)
        postFeedback("Copied Raw Payload", isError: false)
        return true
    }

    // MARK: - Import & Decode QR Image

    /// Opens a native image picker to import and decode a QR code image.
    @MainActor
    func openAndImportQRImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .gif, .webP, .bmp, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Import QR Code Image"
        panel.prompt = "Import"

        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.importQRImage(from: url)
        }
    }

    /// Decodes a QR image from a file URL asynchronously off the main actor, then
    /// switches mode and populates matching fields on the MainActor.
    @MainActor
    func importQRImage(from url: URL) {
        importTask?.cancel()
        let targetURL = url
        importTask = Task { @MainActor [weak self] in
            let decodedPayload = await Task.detached(priority: .userInitiated) {
                let didAccess = targetURL.startAccessingSecurityScopedResource()
                defer {
                    if didAccess {
                        targetURL.stopAccessingSecurityScopedResource()
                    }
                }
                return QRCodeService.decodeQRPayload(from: targetURL)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedPayload)
            self.importTask = nil
        }
    }

    /// Decodes a QR payload from an in-memory `NSImage` asynchronously off the main actor,
    /// then switches mode and populates matching fields on the MainActor.
    @MainActor
    func importQRImage(_ image: NSImage) {
        importTask?.cancel()
        guard let cgImage = QRCodeService.extractCGImageForDecoding(from: image) else {
            postFeedback("No QR code found in image", isError: true)
            return
        }
        importTask = Task { @MainActor [weak self] in
            let decodedPayload = await Task.detached(priority: .userInitiated) {
                QRCodeService.decodeQRPayload(from: cgImage)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedPayload)
            self.importTask = nil
        }
    }

    /// Decodes a QR payload from raw dropped image bytes asynchronously off the main actor.
    @MainActor
    func importQRImageData(_ data: Data) {
        importTask?.cancel()
        let imageData = data
        importTask = Task { @MainActor [weak self] in
            let decodedPayload = await Task.detached(priority: .userInitiated) {
                QRCodeService.decodeQRPayload(from: imageData)
            }.value

            guard !Task.isCancelled, let self else { return }
            self.handleDecodedImportResult(decodedPayload)
            self.importTask = nil
        }
    }

    @MainActor
    private func handleDecodedImportResult(_ decodedPayload: String?) {
        guard let raw = decodedPayload,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            postFeedback("No QR code found in image", isError: true)
            return
        }

        let parsed = QRCodeService.parseRawPayload(raw)
        applyDecodedPayload(parsed)
        postFeedback(parsed.importConfirmationMessage, isError: false)
    }

    @MainActor
    private func applyDecodedPayload(_ parsed: QRDecodedImportPayload) {
        isSuppressingGeneration = true
        switch parsed {
        case .urlOrText(let text):
            selectedType = .urlText
            inputText = text
        case .wifi(let ssid, let password, let encryption, let isHidden):
            selectedType = .wifi
            wifiSSID = ssid
            wifiPassword = password
            wifiEncryption = encryption
            wifiIsHidden = isHidden
        case .contact(let name, let organization, let title, let phone, let email, let website, let address):
            selectedType = .vcard
            contactName = name
            contactOrganization = organization
            contactTitle = title
            contactPhone = phone
            contactEmail = email
            contactWebsite = website
            contactAddress = address
        }
        isSuppressingGeneration = false
        generateQRCode()
    }

    @MainActor
    func reportNoQRCodeFound() {
        postFeedback("No QR code found in image", isError: true)
    }

    @MainActor
    private func postFeedback(_ message: String, isError: Bool = false) {
        latestFeedback = QRFeedbackBanner(message: message, isError: isError)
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
    func savePDF(colorSpace: QRPDFColorSpace) async -> QRPDFExportOutcome {
        guard isPayloadValid, qrImage != nil else {
            return .failed("No valid QR code to export")
        }

        guard let job = QRCodeService.shared.preparePDFRenderJob(
            payload: payload,
            correctionLevel: correctionLevel,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            margin: margin,
            logo: activeCenterImage,
            style: styleOptions,
            autoBoostErrorCorrection: autoBoostErrorCorrectionForCenterMark,
            colorSpace: colorSpace
        ) else {
            return .failed("Failed to prepare Vector PDF")
        }

        let pdfData = await Task.detached(priority: .userInitiated) {
            QRCodeService.renderPDF(job: job)
        }.value

        guard let pdfData else {
            return .failed("Failed to generate Vector PDF")
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Save QR Code as Vector PDF (\(colorSpace.shortName))"
        panel.nameFieldStringValue = colorSpace.defaultFileName

        return await withCheckedContinuation { continuation in
            panel.begin { response in
                guard response == .OK, let url = panel.url else {
                    continuation.resume(returning: .cancelled)
                    return
                }
                do {
                    try pdfData.write(to: url, options: .atomic)
                    continuation.resume(returning: .saved(colorSpace))
                } catch {
                    continuation.resume(returning: .failed("Failed to save Vector PDF"))
                }
            }
        }
    }

    /// Lightweight `Transferable` PNG representation for native SwiftUI `ShareLink`.
    var shareableQRPNG: ShareableQRPNG? {
        if let pngData {
            return ShareableQRPNG(pngData: pngData)
        }
        if let qrImage,
           let tiffData = qrImage.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           let encoded = bitmap.representation(using: .png, properties: [:]) {
            return ShareableQRPNG(pngData: encoded)
        }
        return nil
    }

    /// Writes the currently rendered high-resolution QR PNG to a sandbox-safe
    /// temporary file so macOS Share Sheet works 100% offline with AirDrop,
    /// Notes, Photos, Freeform, and Mail.
    @MainActor
    func prepareShareablePNGURL() -> URL? {
        let dataToWrite: Data?
        if let pngData {
            dataToWrite = pngData
        } else if let qrImage,
                  let tiffData = qrImage.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiffData) {
            dataToWrite = bitmap.representation(using: .png, properties: [:])
        } else {
            dataToWrite = nil
        }

        guard let data = dataToWrite else { return nil }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKit-QR.png", isDirectory: false)
        do {
            try data.write(to: tempURL, options: .atomic)
            return tempURL
        } catch {
            return nil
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
            var config = self.centerMarkConfig(for: targetType)
            config.customImage = image
            config.type = .image
            self.centerMarkByMode[targetType] = config
            if self.selectedType == targetType {
                self.generateQRCode()
            }
        }
    }

    func removeLogo() {
        var config = centerMarkConfig(for: selectedType)
        config.customImage = nil
        centerMarkByMode[selectedType] = config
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
