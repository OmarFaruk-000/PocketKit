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
