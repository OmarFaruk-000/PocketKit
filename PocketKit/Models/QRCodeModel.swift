//
//  QRCodeModel.swift
//  PocketKit
//

import SwiftUI

enum QRCorrectionLevel: String, CaseIterable, Identifiable, Hashable, Sendable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .low: return "Low (7%)"
        case .medium: return "Medium (15%)"
        case .quartile: return "Quartile (25%)"
        case .high: return "High (30%)"
        }
    }
}

typealias QRInputMode = QRType

enum QRType: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case urlText = "URL / Text"
    case wifi = "Wi-Fi Network"
    case vcard = "Contact (vCard)"
    case email = "Email"
    case phoneSMS = "Phone / SMS"
    case event = "Event"
    case location = "Location"
    case whatsapp = "WhatsApp"
    case social = "Social"

    nonisolated var id: String { rawValue }

    var icon: String {
        switch self {
        case .urlText: return "link"
        case .wifi: return "wifi"
        case .vcard: return "person.crop.rectangle"
        case .email: return "envelope"
        case .phoneSMS: return "phone.and.waveform"
        case .event: return "calendar"
        case .location: return "mappin.and.ellipse"
        case .whatsapp: return "bubble.left.and.bubble.right"
        case .social: return "at"
        }
    }

    var encryptionOptions: [String] {
        switch self {
        case .wifi:
            return QRWiFiSecurityType.allCases.map(\.rawValue)
        default:
            return []
        }
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let exact = Self(rawValue: raw) {
            self = exact
            return
        }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "url / text", "urltext", "urlortext":
            self = .urlText
        case "wi-fi", "wi-fi network", "wifi":
            self = .wifi
        case "contact", "contact (vcard)", "vcard":
            self = .vcard
        case "email":
            self = .email
        case "phone", "sms", "phone / sms", "phonesms":
            self = .phoneSMS
        case "event":
            self = .event
        case "location":
            self = .location
        case "whatsapp":
            self = .whatsapp
        case "social":
            self = .social
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown QRType raw value: \(raw)"
            )
        }
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Global-standard Wi-Fi QR security types.
enum QRWiFiSecurityType: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case wpa = "WPA/WPA2"
    case wpa3 = "WPA3"
    case wpa2EAP = "WPA2-Enterprise (EAP)"
    case wep = "WEP"
    case none = "None"

    nonisolated var id: String { rawValue }
    nonisolated var label: String { rawValue }
    nonisolated var displayTitle: String { rawValue }

    /// Standard ZXing / Wi-Fi QR `T:` wire value (`SAE` for WPA3).
    nonisolated var wireToken: String {
        switch self {
        case .wpa: return "WPA"
        case .wpa3: return "SAE"
        case .wpa2EAP: return "WPA2-EAP"
        case .wep: return "WEP"
        case .none: return "nopass"
        }
    }

    nonisolated var isEnterpriseEAP: Bool {
        self == .wpa2EAP
    }

    nonisolated var requiresPassword: Bool {
        self != .none
    }

    /// Resolves UI labels, legacy stored values, or ZXing wire tokens
    /// (`WPA`, `WPA2`, `SAE`, `WPA3`, `WPA2-EAP`, `WEP`, `nopass`, `None`)
    /// into the canonical `QRWiFiSecurityType`.
    nonisolated static func from(rawOrWireValue value: String, hasPassword: Bool = true) -> QRWiFiSecurityType {
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        switch normalized {
        case "", "NOPASS", "NONE":
            return .none
        case "WEP":
            return .wep
        case "WPA3", "SAE", "WPA3-PERSONAL", "WPA3-PERSONAL (SAE)":
            return .wpa3
        case "WPA2-EAP", "WPA-EAP", "EAP", "WPA2-ENTERPRISE", "WPA2-ENTERPRISE (EAP)":
            return .wpa2EAP
        case "WPA", "WPA2", "WPA/WPA2":
            return .wpa
        default:
            if normalized.contains("EAP") {
                return .wpa2EAP
            }
            if normalized.hasPrefix("WPA3") || normalized.contains("SAE") {
                return .wpa3
            }
            if normalized.hasPrefix("WPA") {
                return .wpa
            }
            return hasPassword ? .wpa : .none
        }
    }
}

/// EAP outer authentication methods for `WPA2-Enterprise (EAP)` Wi-Fi QR codes (`E:`).
enum QRWiFiEAPMethod: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case peap = "PEAP"
    case ttls = "TTLS"
    case tls = "TLS"
    case pwd = "PWD"

    nonisolated var id: String { rawValue }
    nonisolated var label: String { rawValue }

    nonisolated var supportsPhase2: Bool {
        self == .peap || self == .ttls
    }

    nonisolated static func from(rawValue: String) -> QRWiFiEAPMethod? {
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return Self(rawValue: normalized)
    }
}

/// Inner Phase 2 authentication methods for `PEAP` and `TTLS` (`PH2:`).
enum QRWiFiPhase2Method: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case none = "None"
    case mschapv2 = "MSCHAPV2"
    case gtc = "GTC"

    nonisolated var id: String { rawValue }
    nonisolated var label: String { rawValue }

    /// ZXing / Wi-Fi QR `PH2:` token (`nil` when `.none`).
    nonisolated var wireToken: String? {
        switch self {
        case .none: return nil
        case .mschapv2: return "MSCHAPV2"
        case .gtc: return "GTC"
        }
    }

    nonisolated static func from(rawValue: String) -> QRWiFiPhase2Method {
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch normalized {
        case "MSCHAPV2", "MSCHAP-V2":
            return .mschapv2
        case "GTC":
            return .gtc
        default:
            return .none
        }
    }
}

enum QRModuleStyle: String, CaseIterable, Identifiable, Hashable, Sendable {
    case sharp = "Sharp"
    case rounded = "Rounded"
    case dots = "Dots"

    var id: String { rawValue }
    var label: String { rawValue }
}

enum QRFinderEyeStyle: String, CaseIterable, Identifiable, Hashable, Sendable {
    case square = "Square"
    case soft = "Soft"
    case circle = "Circle"

    var id: String { rawValue }
    var label: String { rawValue }
}

enum QRGradientDirection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case diagonal = "Diagonal"
    case horizontal = "Horizontal"
    case vertical = "Vertical"

    var id: String { rawValue }
    var label: String { rawValue }
}

enum QRCenterMarkType: String, CaseIterable, Identifiable, Hashable, Sendable {
    case none = "None"
    case symbol = "Symbol"
    case image = "Image"

    var id: String { rawValue }
    var label: String { rawValue }
}

enum QRCenterBackingShape: String, CaseIterable, Identifiable, Hashable, Sendable {
    case none = "None"
    case circle = "Circle"
    case roundedSquare = "Rounded"

    var id: String { rawValue }
    var label: String { rawValue }
}

enum QRCenterImageFitMode: String, CaseIterable, Identifiable, Sendable, Hashable {
    case fit = "Fit"
    case fill = "Fill"

    var id: String { rawValue }
    var label: String { rawValue }
    var displayTitle: String { rawValue }
}

enum QRCenterSymbolPreset: String, CaseIterable, Identifiable, Hashable, Sendable {
    case link = "link"
    case wifi = "wifi"
    case contact = "person.crop.circle.fill"
    case web = "globe"
    case mail = "envelope.fill"
    case phone = "phone.fill"
    case secure = "lock.fill"
    case location = "mappin.and.ellipse"
    case star = "star.fill"
    case shop = "bag.fill"
    case spark = "sparkles"
    case qr = "qrcode"

    var id: String { rawValue }
    var symbolName: String { rawValue }

    var label: String {
        switch self {
        case .link: return "Link"
        case .wifi: return "Wi-Fi"
        case .contact: return "Contact"
        case .web: return "Web"
        case .mail: return "Mail"
        case .phone: return "Phone"
        case .secure: return "Secure"
        case .location: return "Location"
        case .star: return "Star"
        case .shop: return "Shop"
        case .spark: return "Spark"
        case .qr: return "QR"
        }
    }
}

enum QRCaptionPosition: String, CaseIterable, Identifiable, Hashable, Sendable {
    case bottom = "Bottom"
    case top = "Top"

    var id: String { rawValue }
    var label: String { rawValue }
}

enum QRCaptionFontStyle: String, CaseIterable, Identifiable, Hashable, Sendable {
    case sfPro = "SF Pro"
    case sfRounded = "SF Rounded"
    case sfMono = "SF Mono"
    case newYork = "New York"

    var id: String { rawValue }
    var label: String { rawValue }

    nonisolated var svgFontFamily: String {
        switch self {
        case .sfPro:
            return "-apple-system, BlinkMacSystemFont, \"SF Pro Display\", \"Segoe UI\", Roboto, Helvetica, Arial, sans-serif"
        case .sfRounded:
            return "\"SF Pro Rounded\", ui-rounded, -apple-system, \"Segoe UI\", Roboto, Helvetica, Arial, sans-serif"
        case .sfMono:
            return "\"SF Mono\", ui-monospace, Menlo, Consolas, \"Liberation Mono\", monospace"
        case .newYork:
            return "\"New York\", ui-serif, Georgia, \"Times New Roman\", serif"
        }
    }
}

enum QRCaptionWeight: String, CaseIterable, Identifiable, Hashable, Sendable {
    case regular = "Regular"
    case medium = "Medium"
    case semibold = "Semibold"
    case bold = "Bold"

    var id: String { rawValue }
    var label: String { rawValue }

    nonisolated var svgFontWeight: Int {
        switch self {
        case .regular: return 400
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        }
    }
}

enum QRPDFColorSpace: String, CaseIterable, Identifiable, Sendable, Hashable {
    case sRGB = "sRGB (Standard)"
    case cmyk = "CMYK (Print)"
    case grayscale = "Grayscale"

    var id: String { rawValue }
    var label: String { rawValue }
    var displayTitle: String { rawValue }

    var shortName: String {
        switch self {
        case .sRGB: return "sRGB"
        case .cmyk: return "CMYK"
        case .grayscale: return "Grayscale"
        }
    }

    var menuTitle: String {
        "PDF — \(rawValue)..."
    }

    var defaultFileName: String {
        switch self {
        case .sRGB: return "PocketKit-QR.pdf"
        case .cmyk: return "PocketKit-QR-CMYK.pdf"
        case .grayscale: return "PocketKit-QR-Grayscale.pdf"
        }
    }
}

struct QRStyleOptions: Hashable, Sendable {
    static let defaultGradientEndColor = Color(red: 0.16, green: 0.35, blue: 0.78)
    static let defaultCaptionColor: Color = .black
    static let centerScaleRange: ClosedRange<Double> = 0.12...0.26
    static let defaultCenterScale: Double = 0.20
    static let captionSizeRange: ClosedRange<Double> = 0.035...0.085
    static let defaultCaptionSize: Double = 0.055
    static let maxCaptionLength: Int = 48
    static let `default` = QRStyleOptions()

    var moduleStyle: QRModuleStyle
    var finderEyeStyle: QRFinderEyeStyle
    var isTransparentBackground: Bool
    var useGradient: Bool
    var gradientEndColor: Color
    var gradientDirection: QRGradientDirection
    var centerBackingShape: QRCenterBackingShape
    var centerScale: Double {
        didSet {
            let clamped = Self.clampedCenterScale(centerScale)
            if centerScale != clamped {
                centerScale = clamped
            }
        }
    }
    var centerSymbolName: String?
    var centerImageFitMode: QRCenterImageFitMode
    var captionText: String
    var captionPosition: QRCaptionPosition
    var captionFontStyle: QRCaptionFontStyle
    var captionWeight: QRCaptionWeight
    var captionSize: Double {
        didSet {
            let clamped = Self.clampedCaptionSize(captionSize)
            if captionSize != clamped {
                captionSize = clamped
            }
        }
    }
    var useCustomCaptionColor: Bool
    var captionColor: Color

    var trimmedCaptionText: String {
        captionText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasCaption: Bool {
        !trimmedCaptionText.isEmpty
    }

    static func clampedCenterScale(_ value: Double) -> Double {
        guard value.isFinite else { return defaultCenterScale }
        return min(max(value, centerScaleRange.lowerBound), centerScaleRange.upperBound)
    }

    static func clampedCaptionSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultCaptionSize }
        return min(max(value, captionSizeRange.lowerBound), captionSizeRange.upperBound)
    }

    init(
        moduleStyle: QRModuleStyle = .sharp,
        finderEyeStyle: QRFinderEyeStyle = .square,
        isTransparentBackground: Bool = false,
        useGradient: Bool = false,
        gradientEndColor: Color = QRStyleOptions.defaultGradientEndColor,
        gradientDirection: QRGradientDirection = .diagonal,
        centerBackingShape: QRCenterBackingShape = .roundedSquare,
        centerScale: Double = QRStyleOptions.defaultCenterScale,
        centerSymbolName: String? = nil,
        centerImageFitMode: QRCenterImageFitMode = .fit,
        captionText: String = "",
        captionPosition: QRCaptionPosition = .bottom,
        captionFontStyle: QRCaptionFontStyle = .sfPro,
        captionWeight: QRCaptionWeight = .semibold,
        captionSize: Double = QRStyleOptions.defaultCaptionSize,
        useCustomCaptionColor: Bool = false,
        captionColor: Color = QRStyleOptions.defaultCaptionColor
    ) {
        self.moduleStyle = moduleStyle
        self.finderEyeStyle = finderEyeStyle
        self.isTransparentBackground = isTransparentBackground
        self.useGradient = useGradient
        self.gradientEndColor = gradientEndColor
        self.gradientDirection = gradientDirection
        self.centerBackingShape = centerBackingShape
        self.centerScale = Self.clampedCenterScale(centerScale)
        self.centerSymbolName = centerSymbolName
        self.centerImageFitMode = centerImageFitMode
        self.captionText = captionText
        self.captionPosition = captionPosition
        self.captionFontStyle = captionFontStyle
        self.captionWeight = captionWeight
        self.captionSize = Self.clampedCaptionSize(captionSize)
        self.useCustomCaptionColor = useCustomCaptionColor
        self.captionColor = captionColor
    }
}

struct QRPreset: Identifiable, Sendable {
    let id = UUID()
    let name: String
    let foreground: Color
    let background: Color

    static let presets: [QRPreset] = [
        QRPreset(name: "Classic Noir", foreground: .black, background: .white),
        QRPreset(name: "Deep Ocean", foreground: Color(red: 0.1, green: 0.2, blue: 0.4), background: Color(red: 0.9, green: 0.95, blue: 1.0)),
        QRPreset(name: "Forest Emerald", foreground: Color(red: 0.05, green: 0.3, blue: 0.15), background: Color(red: 0.92, green: 0.98, blue: 0.94)),
        QRPreset(name: "Royal Indigo", foreground: Color(red: 0.2, green: 0.1, blue: 0.5), background: Color(red: 0.95, green: 0.92, blue: 1.0))
    ]
}

/// Structured Contact (vCard 3.0) data shared across QR encoding, reverse-parsing,
/// and offline History snapshots.
struct QRContactPayload: Codable, Sendable, Equatable {
    var firstName: String
    var lastName: String
    var organization: String
    var department: String
    var title: String
    var mobilePhone: String
    var workPhone: String
    var homePhone: String
    var email: String
    var website: String
    var street: String
    var city: String
    var state: String
    var postalCode: String
    var country: String
    var nickname: String
    /// ISO-8601 `YYYY-MM-DD` date string, or `""` when birthday is omitted.
    var birthday: String
    var linkedIn: String
    var gitHub: String
    var notes: String

    nonisolated init(
        firstName: String = "",
        lastName: String = "",
        organization: String = "",
        department: String = "",
        title: String = "",
        mobilePhone: String = "",
        workPhone: String = "",
        homePhone: String = "",
        email: String = "",
        website: String = "",
        street: String = "",
        city: String = "",
        state: String = "",
        postalCode: String = "",
        country: String = "",
        nickname: String = "",
        birthday: String = "",
        linkedIn: String = "",
        gitHub: String = "",
        notes: String = ""
    ) {
        self.firstName = firstName
        self.lastName = lastName
        self.organization = organization
        self.department = department
        self.title = title
        self.mobilePhone = mobilePhone
        self.workPhone = workPhone
        self.homePhone = homePhone
        self.email = email
        self.website = website
        self.street = street
        self.city = city
        self.state = state
        self.postalCode = postalCode
        self.country = country
        self.nickname = nickname
        self.birthday = birthday
        self.linkedIn = linkedIn
        self.gitHub = gitHub
        self.notes = notes
    }

    nonisolated var fullName: String {
        [firstName, lastName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    nonisolated var primaryPhone: String {
        [mobilePhone, workPhone, homePhone]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
    }

    nonisolated var formattedAddress: String {
        [street, city, state, postalCode, country]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    nonisolated var hasAnyContent: Bool {
        [
            firstName, lastName, organization, department, title,
            mobilePhone, workPhone, homePhone, email, website,
            street, city, state, postalCode, country,
            nickname, birthday, linkedIn, gitHub, notes
        ].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// Structured Email (`mailto:` — RFC 6068) payload shared across QR encoding,
/// reverse-parsing, and offline History snapshots.
struct QREmailPayload: Codable, Sendable, Equatable {
    var to: String
    var cc: String
    var bcc: String
    var subject: String
    var body: String

    nonisolated init(
        to: String = "",
        cc: String = "",
        bcc: String = "",
        subject: String = "",
        body: String = ""
    ) {
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.body = body
    }

    nonisolated var trimmedTo: String {
        to.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated var hasFormInput: Bool {
        !to.isEmpty || !cc.isEmpty || !bcc.isEmpty || !subject.isEmpty || !body.isEmpty
    }
}

/// Explicit action mode for the unified `Phone / SMS` QR template.
enum QRPhoneActionMode: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case call = "Call"
    case sms = "SMS"

    nonisolated var id: String { rawValue }
    nonisolated var label: String { rawValue }
    nonisolated var displayTitle: String { rawValue }

    nonisolated var compatibilitySummary: String {
        switch self {
        case .call:
            return "iOS & Android Camera Ready • Prompts to dial number"
        case .sms:
            return "iOS & Android Camera Ready • Pre-fills Messages app"
        }
    }

    nonisolated static func from(rawValue: String) -> QRPhoneActionMode? {
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "call", "phone", "tel":
            return .call
        case "sms", "smsto", "message":
            return .sms
        default:
            return nil
        }
    }
}

/// Structured unified Phone (`tel:`) / SMS (`SMSTO:`) payload shared across QR encoding,
/// reverse-parsing, and offline History snapshots.
struct QRPhoneSMSPayload: Codable, Sendable, Equatable {
    var action: QRPhoneActionMode
    var phoneNumber: String
    var message: String

    nonisolated init(
        action: QRPhoneActionMode = .call,
        phoneNumber: String = "",
        message: String = ""
    ) {
        self.action = action
        self.phoneNumber = phoneNumber
        self.message = message
    }

    nonisolated var hasFormInput: Bool {
        !phoneNumber.isEmpty || !message.isEmpty
    }
}

/// Structured Calendar Event (iCalendar `VEVENT` — RFC 5545) payload shared across
/// QR encoding, reverse-parsing, and offline History snapshots.
struct QREventPayload: Codable, Sendable, Equatable {
    var title: String
    var location: String
    var isAllDay: Bool
    var startDate: Date
    var endDate: Date
    var eventDescription: String

    /// Whole-second timestamp normalizer so RFC 5545 (`YYYYMMDDTHHMMSSZ`) and ISO-8601
    /// `history.json` serialization round-trip without sub-second drift.
    nonisolated static func normalizeDate(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.towardZero))
    }

    /// Clean upcoming 1-hour event window aligned to the next whole hour.
    nonisolated static func defaultDateRange(reference: Date = Date()) -> (start: Date, end: Date) {
        let baseSeconds = reference.timeIntervalSince1970.rounded(.towardZero)
        let secondsPerHour: TimeInterval = 3600
        let nextHourSeconds = (floor(baseSeconds / secondsPerHour) + 1) * secondsPerHour
        let start = Date(timeIntervalSince1970: nextHourSeconds)
        let end = Date(timeIntervalSince1970: nextHourSeconds + secondsPerHour)
        return (start, end)
    }

    nonisolated init(
        title: String = "",
        location: String = "",
        isAllDay: Bool = false,
        startDate: Date? = nil,
        endDate: Date? = nil,
        eventDescription: String = ""
    ) {
        let defaults = Self.defaultDateRange()
        let resolvedStart = Self.normalizeDate(startDate ?? defaults.start)
        let rawEnd = Self.normalizeDate(endDate ?? defaults.end)
        self.title = title
        self.location = location
        self.isAllDay = isAllDay
        self.startDate = resolvedStart
        self.endDate = max(resolvedStart, rawEnd)
        self.eventDescription = eventDescription
    }

    nonisolated var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated var hasTextInput: Bool {
        !title.isEmpty || !location.isEmpty || !eventDescription.isEmpty
    }
}

/// Cross-platform map link / URI format for Location QR codes.
enum QRLocationFormat: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case googleMaps = "Google Maps Link"
    case appleMaps = "Apple Maps Link"
    case geoURI = "Standard geo: URI"

    nonisolated var id: String { rawValue }
    nonisolated var label: String { rawValue }
    nonisolated var displayTitle: String { rawValue }

    nonisolated var shortHistoryLabel: String {
        switch self {
        case .googleMaps: return "Google Maps"
        case .appleMaps: return "Apple Maps"
        case .geoURI: return "geo: URI"
        }
    }

    nonisolated var compatibilitySummary: String {
        switch self {
        case .googleMaps:
            return "Universal iOS & Android Camera Ready • Opens Google Maps"
        case .appleMaps:
            return "Best for iOS & macOS • Opens Apple Maps"
        case .geoURI:
            return "Native on Android • iOS Camera may not open geo: links"
        }
    }

    nonisolated var compatibilitySymbol: String {
        switch self {
        case .googleMaps, .appleMaps:
            return "camera.viewfinder"
        case .geoURI:
            return "info.circle"
        }
    }
}

/// Structured Location / Map QR payload shared across QR encoding, reverse-parsing,
/// and offline History snapshots.
struct QRLocationPayload: Codable, Sendable, Equatable {
    var latitude: String
    var longitude: String
    var label: String
    var format: QRLocationFormat

    nonisolated init(
        latitude: String = "",
        longitude: String = "",
        label: String = "",
        format: QRLocationFormat = .googleMaps
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.label = label
        self.format = format
    }

    nonisolated var hasFormInput: Bool {
        !latitude.isEmpty || !longitude.isEmpty || !label.isEmpty || format != .googleMaps
    }
}

/// Structured WhatsApp Click-to-Chat (`https://wa.me/...`) payload shared across
/// QR encoding, reverse-parsing, and offline History snapshots.
struct QRWhatsAppPayload: Codable, Sendable, Equatable {
    var phoneNumber: String
    var message: String

    nonisolated init(
        phoneNumber: String = "",
        message: String = ""
    ) {
        self.phoneNumber = phoneNumber
        self.message = message
    }

    nonisolated var hasFormInput: Bool {
        !phoneNumber.isEmpty || !message.isEmpty
    }
}

/// Supported offline Social Profile platforms for the unified `Social` QR template.
enum QRSocialPlatform: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case linkedin = "LinkedIn"
    case github = "GitHub"
    case instagram = "Instagram"
    case x = "X (Twitter)"
    case threads = "Threads"
    case reddit = "Reddit"
    case youtube = "YouTube"
    case facebook = "Facebook"
    case telegram = "Telegram"

    nonisolated var id: String { rawValue }
    nonisolated var label: String { rawValue }
    nonisolated var displayTitle: String { rawValue }

    /// Concise display name for compact grid tiles and action buttons (e.g. `"X"`).
    nonisolated var shortName: String {
        switch self {
        case .x:
            return "X"
        case .linkedin, .github, .instagram, .threads, .reddit, .youtube, .facebook, .telegram:
            return rawValue
        }
    }

    /// Live inline URL prefix displayed ahead of the handle input field.
    nonisolated var urlDisplayPrefix: String {
        switch self {
        case .linkedin: return "linkedin.com/in/"
        case .github: return "github.com/"
        case .instagram: return "instagram.com/"
        case .x: return "x.com/"
        case .threads: return "threads.com/@"
        case .reddit: return "reddit.com/u/"
        case .youtube: return "youtube.com/@"
        case .facebook: return "facebook.com/"
        case .telegram: return "t.me/"
        }
    }

    /// Clean placeholder shown after `urlDisplayPrefix` without duplicating `@` or `u/`.
    nonisolated var inlineHandlePlaceholder: String {
        switch self {
        case .threads, .youtube:
            return "handle"
        case .linkedin, .github, .instagram, .x, .reddit, .facebook, .telegram:
            return "username"
        }
    }

    /// High-contrast, scan-safe solid brand foreground color applied to the QR code.
    nonisolated var brandForegroundColor: Color {
        switch self {
        case .linkedin:
            return Color(red: 0x0A / 255.0, green: 0x66 / 255.0, blue: 0xC2 / 255.0)
        case .github:
            return Color(red: 0x18 / 255.0, green: 0x17 / 255.0, blue: 0x17 / 255.0)
        case .instagram:
            return Color(red: 0xC1 / 255.0, green: 0x35 / 255.0, blue: 0x84 / 255.0)
        case .x:
            return Color(red: 0x0F / 255.0, green: 0x14 / 255.0, blue: 0x19 / 255.0)
        case .threads:
            return Color(red: 0x10 / 255.0, green: 0x10 / 255.0, blue: 0x10 / 255.0)
        case .reddit:
            return Color(red: 0xD9 / 255.0, green: 0x3A / 255.0, blue: 0x00 / 255.0)
        case .youtube:
            return Color(red: 0xCC / 255.0, green: 0x00 / 255.0, blue: 0x00 / 255.0)
        case .facebook:
            return Color(red: 0x18 / 255.0, green: 0x77 / 255.0, blue: 0xF2 / 255.0)
        case .telegram:
            return Color(red: 0x00 / 255.0, green: 0x77 / 255.0, blue: 0xB5 / 255.0)
        }
    }

    /// Indicates monochrome dark brand marks that require light ink in Dark Mode UI chrome.
    nonisolated var isDarkBrandAccent: Bool {
        switch self {
        case .github, .x, .threads:
            return true
        case .linkedin, .instagram, .reddit, .youtube, .facebook, .telegram:
            return false
        }
    }

    nonisolated var handlePlaceholder: String {
        switch self {
        case .reddit:
            return "u/username"
        case .threads, .youtube:
            return "@handle"
        case .linkedin, .github, .instagram, .x, .facebook, .telegram:
            return "username"
        }
    }

    nonisolated var compatibilitySummary: String {
        "iOS & Android Camera Ready • Opens \(rawValue) profile"
    }

    nonisolated var exportFilenameSlug: String {
        switch self {
        case .linkedin: return "LinkedIn"
        case .github: return "GitHub"
        case .instagram: return "Instagram"
        case .x: return "X"
        case .threads: return "Threads"
        case .reddit: return "Reddit"
        case .youtube: return "YouTube"
        case .facebook: return "Facebook"
        case .telegram: return "Telegram"
        }
    }

    nonisolated func profileURL(forNormalizedHandle handle: String) -> String {
        switch self {
        case .linkedin:
            return "https://www.linkedin.com/in/\(handle)"
        case .github:
            return "https://github.com/\(handle)"
        case .instagram:
            return "https://www.instagram.com/\(handle)"
        case .x:
            return "https://x.com/\(handle)"
        case .threads:
            return "https://www.threads.com/@\(handle)"
        case .reddit:
            return "https://www.reddit.com/user/\(handle)"
        case .youtube:
            return "https://www.youtube.com/@\(handle)"
        case .facebook:
            return "https://www.facebook.com/\(handle)"
        case .telegram:
            return "https://t.me/\(handle)"
        }
    }

    nonisolated static func from(rawValue: String) -> QRSocialPlatform? {
        if let exact = Self(rawValue: rawValue) {
            return exact
        }
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "linkedin": return .linkedin
        case "github": return .github
        case "instagram": return .instagram
        case "x", "twitter", "x (twitter)": return .x
        case "threads": return .threads
        case "reddit": return .reddit
        case "youtube": return .youtube
        case "facebook": return .facebook
        case "telegram": return .telegram
        default: return nil
        }
    }
}

/// Structured Social Profile QR payload shared across QR encoding,
/// reverse-parsing, and offline History snapshots.
struct QRSocialPayload: Codable, Sendable, Equatable {
    var platform: QRSocialPlatform
    var handle: String

    nonisolated init(
        platform: QRSocialPlatform = .linkedin,
        handle: String = ""
    ) {
        self.platform = platform
        self.handle = handle
    }

    nonisolated var hasFormInput: Bool {
        !handle.isEmpty || platform != .linkedin
    }
}

/// Reverse-parsed QR payload mapped directly onto PocketKit's active QR modes and fields.
enum QRDecodedImportPayload: Equatable, Sendable {
    case urlOrText(String)
    case wifi(
        ssid: String,
        password: String,
        encryption: String,
        isHidden: Bool,
        eapIdentity: String = "",
        eapMethod: QRWiFiEAPMethod = .peap,
        eapPhase2Method: QRWiFiPhase2Method = .none,
        eapAnonymousIdentity: String = ""
    )
    case contact(QRContactPayload)
    case email(QREmailPayload)
    case phoneSMS(QRPhoneSMSPayload)
    case event(QREventPayload)
    case location(QRLocationPayload)
    case whatsapp(QRWhatsAppPayload)
    case social(QRSocialPayload)

    nonisolated var qrType: QRType {
        switch self {
        case .urlOrText: return .urlText
        case .wifi: return .wifi
        case .contact: return .vcard
        case .email: return .email
        case .phoneSMS: return .phoneSMS
        case .event: return .event
        case .location: return .location
        case .whatsapp: return .whatsapp
        case .social: return .social
        }
    }

    nonisolated var importConfirmationMessage: String {
        switch self {
        case .urlOrText: return "Imported URL / Text QR"
        case .wifi: return "Imported Wi-Fi QR"
        case .contact: return "Imported Contact QR"
        case .email: return "Imported Email QR"
        case .phoneSMS(let payload):
            return payload.action == .sms ? "Imported SMS QR" : "Imported Phone QR"
        case .event: return "Imported Event QR"
        case .location: return "Imported Location QR"
        case .whatsapp: return "Imported WhatsApp QR"
        case .social(let payload): return "Imported \(payload.platform.label) QR"
        }
    }
}
