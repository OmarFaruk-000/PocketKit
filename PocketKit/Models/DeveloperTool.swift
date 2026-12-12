import SwiftUI

enum DeveloperTool: String, CaseIterable, Identifiable {
    case json = "JSON Formatter"
    case base64 = "Base64 Encode/Decode"
    case url = "URL Encode/Decode"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .json: return "curlybraces"
        case .base64: return "lock.doc"
        case .url: return "link"
        }
    }

    var shortName: String {
        switch self {
        case .json: return "JSON"
        case .base64: return "Base64"
        case .url: return "URL"
        }
    }
}
