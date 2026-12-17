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

struct QRStyleOptions: Hashable, Sendable {
    static let defaultGradientEndColor = Color(red: 0.16, green: 0.35, blue: 0.78)
    static let `default` = QRStyleOptions()

    var moduleStyle: QRModuleStyle
    var finderEyeStyle: QRFinderEyeStyle
    var isTransparentBackground: Bool
    var useGradient: Bool
    var gradientEndColor: Color
    var gradientDirection: QRGradientDirection

    init(
        moduleStyle: QRModuleStyle = .sharp,
        finderEyeStyle: QRFinderEyeStyle = .square,
        isTransparentBackground: Bool = false,
        useGradient: Bool = false,
        gradientEndColor: Color = QRStyleOptions.defaultGradientEndColor,
        gradientDirection: QRGradientDirection = .diagonal
    ) {
        self.moduleStyle = moduleStyle
        self.finderEyeStyle = finderEyeStyle
        self.isTransparentBackground = isTransparentBackground
        self.useGradient = useGradient
        self.gradientEndColor = gradientEndColor
        self.gradientDirection = gradientDirection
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
