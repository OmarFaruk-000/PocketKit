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
    let exportFilename: String

    nonisolated init(pngData: Data, suggestedFilename: String = "PocketKit-QR.png") {
        self.pngData = pngData
        self.exportFilename = suggestedFilename
    }

    nonisolated static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            item.pngData
        }
        .suggestedFileName { item in
            item.exportFilename
        }
    }
}

@Observable
final class QRCodeViewModel {
    static let maxCaptionLength: Int = QRStyleOptions.maxCaptionLength

    struct CenterMarkConfiguration {
        var type: QRCenterMarkType = .none
        var symbolPreset: QRCenterSymbolPreset
        var customImage: NSImage? = nil
        var backingShape: QRCenterBackingShape = .roundedSquare
        var scale: Double = QRStyleOptions.defaultCenterScale
        var imageFitMode: QRCenterImageFitMode = .fit
    }

    struct CaptionConfiguration {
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

    /// Bi-directionally synced alias for `selectedType` (`QRInputMode`).
    var inputMode: QRInputMode {
        get { selectedType }
        set { selectedType = newValue }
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
    var wifiEncryption: String = QRWiFiSecurityType.wpa.rawValue {
        didSet { generateQRCode() }
    }
    var wifiIsHidden: Bool = false {
        didSet { generateQRCode() }
    }
    var wifiEAPIdentity: String = "" {
        didSet { generateQRCode() }
    }
    var wifiEAPMethod: QRWiFiEAPMethod = .peap {
        didSet { generateQRCode() }
    }
    var wifiEAPPhase2Method: QRWiFiPhase2Method = .none {
        didSet { generateQRCode() }
    }
    var wifiEAPAnonymousIdentity: String = "" {
        didSet { generateQRCode() }
    }

    /// Strongly-typed Wi-Fi security standard bridged to `wifiEncryption`.
    var wifiSecurityType: QRWiFiSecurityType {
        get {
            QRWiFiSecurityType.from(
                rawOrWireValue: wifiEncryption,
                hasPassword: !wifiPassword.isEmpty
            )
        }
        set {
            guard wifiEncryption != newValue.rawValue else { return }
            wifiEncryption = newValue.rawValue
        }
    }

    // Contact (vCard 3.0)
    nonisolated static let defaultContactBirthday: Date =
        QRCodeService.parseVCardBirthdayDate("2000-01-01") ?? Date(timeIntervalSince1970: 946_684_800)

    var contactFirstName: String = "" {
        didSet { generateQRCode() }
    }
    var contactLastName: String = "" {
        didSet { generateQRCode() }
    }
    var contactOrganization: String = "" {
        didSet { generateQRCode() }
    }
    var contactDepartment: String = "" {
        didSet { generateQRCode() }
    }
    var contactTitle: String = "" {
        didSet { generateQRCode() }
    }
    /// Mobile Phone (`TEL;TYPE=CELL`).
    var contactPhone: String = "" {
        didSet { generateQRCode() }
    }
    /// Work Phone (`TEL;TYPE=WORK`).
    var contactWorkPhone: String = "" {
        didSet { generateQRCode() }
    }
    /// Home Phone (`TEL;TYPE=HOME`).
    var contactHomePhone: String = "" {
        didSet { generateQRCode() }
    }
    var contactEmail: String = "" {
        didSet { generateQRCode() }
    }
    var contactWebsite: String = "" {
        didSet { generateQRCode() }
    }
    var contactStreet: String = "" {
        didSet { generateQRCode() }
    }
    var contactCity: String = "" {
        didSet { generateQRCode() }
    }
    var contactState: String = "" {
        didSet { generateQRCode() }
    }
    var contactPostalCode: String = "" {
        didSet { generateQRCode() }
    }
    var contactCountry: String = "" {
        didSet { generateQRCode() }
    }
    var contactNickname: String = "" {
        didSet { generateQRCode() }
    }
    var contactIncludeBirthday: Bool = false {
        didSet { generateQRCode() }
    }
    var contactBirthday: Date = QRCodeViewModel.defaultContactBirthday {
        didSet {
            if contactIncludeBirthday {
                generateQRCode()
            }
        }
    }
    var contactLinkedIn: String = "" {
        didSet { generateQRCode() }
    }
    var contactGitHub: String = "" {
        didSet { generateQRCode() }
    }
    var contactNotes: String = "" {
        didSet { generateQRCode() }
    }

    /// Combined display name bridged to `contactFirstName` and `contactLastName`
    /// for backward compatibility with single-field callers and tests.
    var contactName: String {
        get {
            [contactFirstName, contactLastName]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }
        set {
            let split = QRCodeService.splitFullName(newValue)
            let wasSuppressing = isSuppressingGeneration
            isSuppressingGeneration = true
            contactFirstName = split.firstName
            contactLastName = split.lastName
            isSuppressingGeneration = wasSuppressing
            if !wasSuppressing {
                generateQRCode()
            }
        }
    }

    /// Combined address summary bridged to structured address fields
    /// for backward compatibility with legacy single-field callers and tests.
    var contactAddress: String {
        get {
            [contactStreet, contactCity, contactState, contactPostalCode, contactCountry]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        }
        set {
            let wasSuppressing = isSuppressingGeneration
            isSuppressingGeneration = true
            contactStreet = newValue
            contactCity = ""
            contactState = ""
            contactPostalCode = ""
            contactCountry = ""
            isSuppressingGeneration = wasSuppressing
            if !wasSuppressing {
                generateQRCode()
            }
        }
    }

    /// Structured snapshot of all current Contact (vCard 3.0) fields.
    var currentContactPayload: QRContactPayload {
        QRContactPayload(
            firstName: contactFirstName,
            lastName: contactLastName,
            organization: contactOrganization,
            department: contactDepartment,
            title: contactTitle,
            mobilePhone: contactPhone,
            workPhone: contactWorkPhone,
            homePhone: contactHomePhone,
            email: contactEmail,
            website: contactWebsite,
            street: contactStreet,
            city: contactCity,
            state: contactState,
            postalCode: contactPostalCode,
            country: contactCountry,
            nickname: contactNickname,
            birthday: contactIncludeBirthday ? QRCodeService.formatVCardBirthday(contactBirthday) : "",
            linkedIn: contactLinkedIn,
            gitHub: contactGitHub,
            notes: contactNotes
        )
    }

    /// Populates all Contact (vCard 3.0) fields from a `QRContactPayload` without intermediate renders.
    func applyContactPayload(_ contact: QRContactPayload) {
        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true
        contactFirstName = contact.firstName
        contactLastName = contact.lastName
        contactOrganization = contact.organization
        contactDepartment = contact.department
        contactTitle = contact.title
        contactPhone = contact.mobilePhone
        contactWorkPhone = contact.workPhone
        contactHomePhone = contact.homePhone
        contactEmail = contact.email
        contactWebsite = contact.website
        contactStreet = contact.street
        contactCity = contact.city
        contactState = contact.state
        contactPostalCode = contact.postalCode
        contactCountry = contact.country
        contactNickname = contact.nickname
        if let parsedDate = QRCodeService.parseVCardBirthdayDate(contact.birthday) {
            contactBirthday = parsedDate
            contactIncludeBirthday = true
        } else {
            contactIncludeBirthday = false
            contactBirthday = Self.defaultContactBirthday
        }
        contactLinkedIn = contact.linkedIn
        contactGitHub = contact.gitHub
        contactNotes = contact.notes
        isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            generateQRCode()
        }
    }

    // MARK: - Core Templates (Email, Phone / SMS, Event, Location, WhatsApp, Social — helpers in QRCodeViewModel+Templates.swift)

    var emailDraft = QREmailPayload() {
        didSet { generateQRCode() }
    }
    var phoneSMSDraft = QRPhoneSMSPayload() {
        didSet { generateQRCode() }
    }
    var eventDraft = QREventPayload() {
        didSet { generateQRCode() }
    }
    var eventHasCustomDateInput: Bool = false
    var locationDraft = QRLocationPayload() {
        didSet { generateQRCode() }
    }
    /// Incremented whenever an explicit action (`Sample`, `My Location`) asks the
    /// Location map preview to smoothly re-frame its local neighborhood region.
    var locationMapFocusNonce: Int = 0
    var whatsappDraft = QRWhatsAppPayload() {
        didSet { generateQRCode() }
    }
    var socialDraft = QRSocialPayload() {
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
    var centerMarkByMode: [QRType: CenterMarkConfiguration] = [:]

    static func defaultSymbolPreset(for mode: QRType) -> QRCenterSymbolPreset {
        switch mode {
        case .urlText: return .link
        case .wifi: return .wifi
        case .vcard: return .contact
        case .email: return .mail
        case .phoneSMS: return .phone
        case .event: return .star
        case .location: return .location
        case .whatsapp: return .phone
        case .social: return .web
        }
    }

    func centerMarkConfig(for mode: QRType) -> CenterMarkConfiguration {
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
        activeCenterImage(for: selectedType)
    }

    /// Active custom logo for a specific QR template mode when that mode uses `.image`.
    func activeCenterImage(for mode: QRType) -> NSImage? {
        let config = centerMarkConfig(for: mode)
        return config.type == .image ? config.customImage : nil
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
            return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded)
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
    var captionByMode: [QRType: CaptionConfiguration] = [:]

    func captionConfig(for mode: QRType) -> CaptionConfiguration {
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
    var storedCorrectionLevel: QRCorrectionLevel = .medium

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

    var outputDimension: CGFloat = 1024 {
        didSet {
            if outputDimension != oldValue {
                generateQRCode()
            }
        }
    }
    var margin: CGFloat = CGFloat(QRDesignSnapshot.defaultMargin) {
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
    var validationMessage: String?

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
        let formatted = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), ratio)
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

    // MARK: - Vision Scan Verification Status (helpers in QRCodeViewModel+Generation.swift)

    /// Live status of Apple Vision QR decode verification on the rendered preview image.
    var scanVerificationState: QRScanVerificationState = .idle

    func swapColors() {
        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true
        let oldForeground = foregroundColor
        foregroundColor = backgroundColor
        backgroundColor = oldForeground
        isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            generateQRCode()
        }
    }

    var qrImage: NSImage?
    var pngData: Data?
    var svgData: String?
    private(set) var latestFeedback: QRFeedbackBanner?

    var generationCounter: UInt64 = 0
    @ObservationIgnored var generationTask: Task<Void, Never>?
    @ObservationIgnored var verificationTask: Task<Void, Never>?
    @ObservationIgnored var importTask: Task<Void, Never>?
    @ObservationIgnored var activePrintDelegate: NSObject?
    var isSuppressingGeneration: Bool = false

    // MARK: - Design Undo/Redo State Hooks (implemented in QRCodeViewModel+Undo.swift)

    var styleUndoStack = QRStyleUndoStack()
    @ObservationIgnored var isApplyingUndoRedo: Bool = false
    @ObservationIgnored var isPerformingUndoManagerCallback: Bool = false
    @ObservationIgnored var activeStyleTransaction: QRStyleTransaction?
    @ObservationIgnored var activeCoalescingState: QRStyleCoalescingState?
    @ObservationIgnored weak var attachedUndoManager: UndoManager?
    @ObservationIgnored let undoRegistrationTarget = QRUndoRegistrationTarget()
    @ObservationIgnored var registeredUndoManagerUndoCount: Int = 0
    @ObservationIgnored var registeredUndoManagerRedoCount: Int = 0
    @ObservationIgnored var undoLogoImagesByToken: [UUID: NSImage] = [:]
    @ObservationIgnored var undoLogoTokensByIdentity: [ObjectIdentifier: UUID] = [:]

    // MARK: - Custom Style Presets State Hooks (implemented in QRCodeViewModel+Presets.swift)

    @ObservationIgnored let presetStore: QRStylePresetStore
    var customPresets: [QRStylePreset] = []
    var isSavePresetSheetPresented: Bool = false

    // MARK: - Offline QR History State Hooks (implemented in QRCodeViewModel+History.swift)

    nonisolated static let historyEnabledDefaultsKey = "PocketKit.QRStudio.isHistoryEnabled"

    @ObservationIgnored let historyStore: QRHistoryStore
    @ObservationIgnored let userDefaults: UserDefaults
    var historyEntries: [QRHistoryEntry] = []
    var isHistoryEnabled: Bool = true {
        didSet {
            userDefaults.set(isHistoryEnabled, forKey: Self.historyEnabledDefaultsKey)
        }
    }
    var isHistoryPopoverPresented: Bool = false

    // MARK: - Offline Saved QR Folders State Hooks (implemented in QRCodeViewModel+History.swift)

    @ObservationIgnored let folderStore: QRFolderStore
    var folders: [QRFolder] = []

    // MARK: - Batch QR Export State Hooks (implemented in QRCodeViewModel+Batch.swift)

    var activeBatchByteCapacity: Int {
        QRCodeService.byteCapacity(for: correctionLevel, hasLogo: isErrorCorrectionLocked)
    }

    var isBatchSheetPresented: Bool = false
    var batchRawInput: String = "" {
        didSet {
            refreshBatchParseResult()
            batchErrorMessage = nil
            if !isBatchExporting {
                batchReport = nil
            }
        }
    }
    var batchInputMode: QRBatchInputMode = .auto {
        didSet {
            refreshBatchParseResult()
            batchErrorMessage = nil
            if !isBatchExporting {
                batchReport = nil
            }
        }
    }
    var batchExportFormat: QRBatchExportFormat = .png {
        didSet {
            if !isBatchExporting {
                batchReport = nil
            }
        }
    }
    var batchUsePerRowCaption: Bool = true {
        didSet {
            if !isBatchExporting {
                batchReport = nil
            }
        }
    }
    var batchParseResult: QRBatchParseResult = .empty
    var isBatchExporting: Bool = false
    var batchProgress: QRBatchProgress?
    var batchReport: QRBatchReport?
    var batchErrorMessage: String?
    @ObservationIgnored var batchExportTask: Task<Void, Never>?

    init(
        presetStore: QRStylePresetStore = QRStylePresetStore(),
        historyStore: QRHistoryStore = QRHistoryStore(),
        folderStore: QRFolderStore = QRFolderStore(),
        userDefaults: UserDefaults = .standard
    ) {
        self.presetStore = presetStore
        self.historyStore = historyStore
        self.folderStore = folderStore
        self.userDefaults = userDefaults
        if userDefaults.object(forKey: Self.historyEnabledDefaultsKey) != nil {
            self.isHistoryEnabled = userDefaults.bool(forKey: Self.historyEnabledDefaultsKey)
        } else {
            self.isHistoryEnabled = true
        }
        self.customPresets = presetStore.loadPresets()
        self.historyEntries = historyStore.loadEntries()
        self.folders = folderStore.loadFolders()
        generateQRCode()
    }

    deinit {
        generationTask?.cancel()
        verificationTask?.cancel()
        importTask?.cancel()
        batchExportTask?.cancel()
    }

    @MainActor
    func postFeedback(_ message: String, isError: Bool = false) {
        latestFeedback = QRFeedbackBanner(message: message, isError: isError)
    }

    @MainActor
    func selectLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .webP, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        let targetType = self.selectedType
        panel.begin { [weak self] response in
            guard let self, response == .OK, let url = panel.url else {
                return
            }

            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let loadedImage: NSImage?
            if let direct = NSImage(contentsOf: url),
               direct.size.width > 0,
               direct.size.height > 0 {
                loadedImage = direct
            } else if let data = try? Data(contentsOf: url),
                      let fromData = NSImage(data: data),
                      fromData.size.width > 0,
                      fromData.size.height > 0 {
                loadedImage = fromData
            } else {
                loadedImage = nil
            }

            guard let image = loadedImage else {
                self.postFeedback("Unable to load logo image", isError: true)
                return
            }

            if self.selectedType == targetType {
                self.performUndoableStyleMutation(actionName: "Choose Logo") {
                    var config = self.centerMarkConfig(for: targetType)
                    config.customImage = image
                    config.type = .image
                    self.centerMarkByMode[targetType] = config
                }
            } else {
                var config = self.centerMarkConfig(for: targetType)
                config.customImage = image
                config.type = .image
                self.centerMarkByMode[targetType] = config
            }
        }
    }

    @MainActor
    func removeLogo() {
        performUndoableStyleMutation(actionName: "Remove Logo") {
            var config = centerMarkConfig(for: selectedType)
            config.customImage = nil
            if config.type == .image {
                config.type = .none
            }
            centerMarkByMode[selectedType] = config
        }
    }

    func applySample() {
        switch selectedType {
        case .urlText:
            inputText = "https://apple.com"
        case .wifi:
            let wasSuppressing = isSuppressingGeneration
            isSuppressingGeneration = true
            wifiSSID = "MyWiFi"
            wifiPassword = "password123"
            wifiEncryption = QRWiFiSecurityType.wpa.rawValue
            wifiIsHidden = false
            wifiEAPIdentity = ""
            wifiEAPMethod = .peap
            wifiEAPPhase2Method = .none
            wifiEAPAnonymousIdentity = ""
            isSuppressingGeneration = wasSuppressing
            if !wasSuppressing {
                generateQRCode()
            }
        case .vcard:
            applyContactPayload(
                QRContactPayload(
                    firstName: "John",
                    lastName: "Doe",
                    mobilePhone: "123-456-7890",
                    email: "john.doe@example.com",
                    website: "https://example.com"
                )
            )
        case .location:
            applyCoreTemplateSample(for: .location)
            locationMapFocusNonce &+= 1
        case .email, .phoneSMS, .event, .whatsapp, .social:
            applyCoreTemplateSample(for: selectedType)
        }
    }

    /// True when any Wi-Fi form field differs from its empty default state.
    var hasWiFiFormInput: Bool {
        !wifiSSID.isEmpty
            || !wifiPassword.isEmpty
            || wifiEncryption != QRWiFiSecurityType.wpa.rawValue
            || wifiIsHidden
            || !wifiEAPIdentity.isEmpty
            || wifiEAPMethod != .peap
            || wifiEAPPhase2Method != .none
            || !wifiEAPAnonymousIdentity.isEmpty
    }

    /// Resets all Wi-Fi fields back to their clean empty defaults in a single generation pass.
    func clearWiFiFields() {
        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true
        wifiSSID = ""
        wifiPassword = ""
        wifiEncryption = QRWiFiSecurityType.wpa.rawValue
        wifiIsHidden = false
        wifiEAPIdentity = ""
        wifiEAPMethod = .peap
        wifiEAPPhase2Method = .none
        wifiEAPAnonymousIdentity = ""
        isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            generateQRCode()
        }
    }

    /// True when any Contact (vCard 3.0) form field differs from its empty default state.
    var hasContactFormInput: Bool {
        currentContactPayload.hasAnyContent || contactIncludeBirthday
    }

    /// Count of populated fields inside Contact's "More Phones & Address" section.
    var contactMorePhonesAndAddressFilledCount: Int {
        [
            contactWorkPhone,
            contactHomePhone,
            contactDepartment,
            contactStreet,
            contactCity,
            contactState,
            contactPostalCode,
            contactCountry
        ].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    /// Count of populated fields inside Contact's "Personal, Social & Notes" section.
    var contactPersonalSocialNotesFilledCount: Int {
        let textCount = [
            contactNickname,
            contactLinkedIn,
            contactGitHub,
            contactNotes
        ].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        return textCount + (contactIncludeBirthday ? 1 : 0)
    }

    /// Resets all Contact (vCard 3.0) fields back to their clean empty defaults in a single generation pass.
    func clearContactFields() {
        applyContactPayload(QRContactPayload())
    }

    /// Updates `contactCountry` from the interactive Country Picker and synchronizes
    /// `contactState` so stale subdivisions from a previous country are automatically cleared.
    func selectContactCountry(_ newCountry: String) {
        let previousCountry = contactCountry
        guard previousCountry != newCountry else { return }

        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true

        contactCountry = newCountry

        let trimmedState = contactState.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedState.isEmpty {
            let trimmedNewCountry = newCountry.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedNewCountry.isEmpty {
                if AddressRegionCatalog.subdivisions(for: trimmedNewCountry) != nil {
                    if let canonical = AddressRegionCatalog.canonicalSubdivision(
                        matching: trimmedState,
                        for: trimmedNewCountry
                    ) {
                        contactState = canonical
                    } else {
                        contactState = ""
                    }
                } else if !previousCountry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // Switched from a previously selected country to a country without a subdivision catalog.
                    contactState = ""
                }
            }
        }

        isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            generateQRCode()
        }
    }
}
