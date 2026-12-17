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

enum QRType: String, CaseIterable, Identifiable, Hashable, Sendable {
    case urlText = "URL / Text"
    case wifi = "Wi-Fi Network"
    case vcard = "Contact (vCard)"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .urlText: return "link"
        case .wifi: return "wifi"
        case .vcard: return "person.crop.rectangle"
        }
    }

    var encryptionOptions: [String] {
        switch self {
        case .wifi:
            return ["WPA/WPA2", "WPA3", "WEP", "None"]
        default:
            return []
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

struct QRStyleOptions: Hashable, Sendable {
    static let defaultGradientEndColor = Color(red: 0.16, green: 0.35, blue: 0.78)
    static let centerScaleRange: ClosedRange<Double> = 0.12...0.26
    static let defaultCenterScale: Double = 0.20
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

    static func clampedCenterScale(_ value: Double) -> Double {
        guard value.isFinite else { return defaultCenterScale }
        return min(max(value, centerScaleRange.lowerBound), centerScaleRange.upperBound)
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
        centerSymbolName: String? = nil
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
