import SwiftUI

enum ToolSection: String, CaseIterable, Identifiable {
    case qrCode = "QR Code Studio"
    case unitConverter = "Unit Converter"
    case textTools = "Developer Tools"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .qrCode: return "qrcode"
        case .unitConverter: return "arrow.left.arrow.right"
        case .textTools: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var shortcutNumber: String {
        switch self {
        case .qrCode: return "1"
        case .unitConverter: return "2"
        case .textTools: return "3"
        }
    }
}

extension QRType {
    /// Ordered QR template items shown under `QR Code Studio` in the sidebar.
    /// Adding future templates to `QRType` automatically surfaces them in the sidebar navigation.
    static var sidebarTemplates: [QRType] {
        Self.allCases
    }

    /// Concise display title used in the sidebar and the Content card header.
    var displayTitle: String {
        switch self {
        case .urlText: return "URL / Text"
        case .wifi: return "Wi-Fi"
        case .vcard: return "Contact"
        case .email: return "Email"
        case .phoneSMS: return "Phone / SMS"
        case .event: return "Event"
        case .location: return "Location"
        case .whatsapp: return "WhatsApp"
        case .social: return "Social"
        }
    }

    /// Matching SF Symbol used for this template row in the sidebar and card header.
    var sidebarIcon: String {
        icon
    }
}
