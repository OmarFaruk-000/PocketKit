//
//  QRHistoryEntry.swift
//  PocketKit
//

import Foundation

// MARK: - Privacy-First History Payload Snapshot

/// Privacy-first, version-stable snapshot of the QR payload saved in offline history.
///
/// **Strict Privacy Guarantee (Option A):**
/// The `.wifi` case intentionally omits any password field so it is structurally
/// impossible for a Wi-Fi password to be stored in `QRHistoryEntry`, serialized to
/// `history.json`, or written anywhere on disk.
enum QRHistoryPayloadSnapshot: Codable, Sendable, Equatable {
    case urlOrText(content: String)
    case wifi(
        ssid: String,
        encryption: String,
        isHidden: Bool
    )
    case contact(
        name: String,
        organization: String,
        title: String,
        phone: String,
        email: String,
        website: String,
        address: String
    )

    nonisolated var qrType: QRType {
        switch self {
        case .urlOrText:
            return .urlText
        case .wifi:
            return .wifi
        case .contact:
            return .vcard
        }
    }

    nonisolated var modeSymbolName: String {
        switch self {
        case .urlOrText:
            return "link"
        case .wifi:
            return "wifi"
        case .contact:
            return "person.crop.rectangle"
        }
    }

    /// True when this entry represents a Wi-Fi QR whose password was intentionally
    /// omitted for privacy (always `true` for password-protected Wi-Fi entries).
    nonisolated var isWiFiPasswordRedacted: Bool {
        switch self {
        case .wifi(_, let encryption, _):
            let trimmed = encryption.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && trimmed.caseInsensitiveCompare("None") != .orderedSame
        case .urlOrText, .contact:
            return false
        }
    }

    private enum Kind: String, Codable, Sendable {
        case urlOrText
        case wifi
        case contact
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case content
        case ssid
        case encryption
        case isHidden
        case name
        case organization
        case title
        case phone
        case email
        case website
        case address
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kindRaw = try container.decodeIfPresent(String.self, forKey: .kind) ?? Kind.urlOrText.rawValue
        let kind = Kind(rawValue: kindRaw) ?? .urlOrText

        switch kind {
        case .urlOrText:
            let content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
            self = .urlOrText(content: content)

        case .wifi:
            let ssid = try container.decodeIfPresent(String.self, forKey: .ssid) ?? ""
            let encryption = try container.decodeIfPresent(String.self, forKey: .encryption) ?? "WPA/WPA2"
            let isHidden = try container.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
            self = .wifi(ssid: ssid, encryption: encryption, isHidden: isHidden)

        case .contact:
            let name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
            let organization = try container.decodeIfPresent(String.self, forKey: .organization) ?? ""
            let title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
            let phone = try container.decodeIfPresent(String.self, forKey: .phone) ?? ""
            let email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
            let website = try container.decodeIfPresent(String.self, forKey: .website) ?? ""
            let address = try container.decodeIfPresent(String.self, forKey: .address) ?? ""
            self = .contact(
                name: name,
                organization: organization,
                title: title,
                phone: phone,
                email: email,
                website: website,
                address: address
            )
        }
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .urlOrText(let content):
            try container.encode(Kind.urlOrText.rawValue, forKey: .kind)
            try container.encode(content, forKey: .content)

        case .wifi(let ssid, let encryption, let isHidden):
            try container.encode(Kind.wifi.rawValue, forKey: .kind)
            try container.encode(ssid, forKey: .ssid)
            try container.encode(encryption, forKey: .encryption)
            try container.encode(isHidden, forKey: .isHidden)

        case .contact(let name, let organization, let title, let phone, let email, let website, let address):
            try container.encode(Kind.contact.rawValue, forKey: .kind)
            try container.encode(name, forKey: .name)
            try container.encode(organization, forKey: .organization)
            try container.encode(title, forKey: .title)
            try container.encode(phone, forKey: .phone)
            try container.encode(email, forKey: .email)
            try container.encode(website, forKey: .website)
            try container.encode(address, forKey: .address)
        }
    }
}

// MARK: - Versioned Offline QR History Entry

/// Forward-compatible, privacy-first offline QR history entry.
///
/// Captures the active QR payload (with Wi-Fi passwords structurally omitted),
/// caption text, and `QRDesignSnapshot` referencing any custom center logo
/// strictly via an external UUID (`logoAssetID`) inside `HistoryLogos/`.
struct QRHistoryEntry: Identifiable, Codable, Sendable, Equatable {
    nonisolated static let currentSchemaVersion: Int = 1

    var schemaVersion: Int
    var id: UUID
    var createdAt: Date
    var payload: QRHistoryPayloadSnapshot
    var captionText: String
    var designSnapshot: QRDesignSnapshot

    nonisolated init(
        schemaVersion: Int = QRHistoryEntry.currentSchemaVersion,
        id: UUID = UUID(),
        createdAt: Date = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.towardZero)),
        payload: QRHistoryPayloadSnapshot,
        captionText: String = "",
        designSnapshot: QRDesignSnapshot = .default
    ) {
        self.schemaVersion = schemaVersion > 0 ? schemaVersion : Self.currentSchemaVersion
        self.id = id
        self.createdAt = createdAt
        self.payload = payload
        self.captionText = captionText
        self.designSnapshot = designSnapshot
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case createdAt
        case payload
        case captionText
        case designSnapshot
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let decodedSchemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? Self.currentSchemaVersion
        let decodedID = try container.decodeIfPresent(UUID.self, forKey: .id)
            ?? UUID()
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
            ?? Date(timeIntervalSince1970: 0)
        let decodedPayload = try container.decodeIfPresent(QRHistoryPayloadSnapshot.self, forKey: .payload)
            ?? .urlOrText(content: "")
        let decodedCaptionText = try container.decodeIfPresent(String.self, forKey: .captionText)
            ?? ""
        let decodedDesignSnapshot = try container.decodeIfPresent(QRDesignSnapshot.self, forKey: .designSnapshot)
            ?? .default

        self.init(
            schemaVersion: decodedSchemaVersion,
            id: decodedID,
            createdAt: decodedCreatedAt,
            payload: decodedPayload,
            captionText: decodedCaptionText,
            designSnapshot: decodedDesignSnapshot
        )
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(payload, forKey: .payload)
        try container.encode(captionText, forKey: .captionText)
        try container.encode(designSnapshot, forKey: .designSnapshot)
    }

    // MARK: - Concise Display Helpers

    nonisolated var modeSymbolName: String {
        payload.modeSymbolName
    }

    nonisolated var isWiFiPasswordRedacted: Bool {
        payload.isWiFiPasswordRedacted
    }

    nonisolated var displayTitle: String {
        switch payload {
        case .urlOrText(let content):
            let singleLine = Self.singleLineTrimmed(content)
            return singleLine.isEmpty ? "URL / Text" : singleLine

        case .wifi(let ssid, _, _):
            let trimmed = Self.singleLineTrimmed(ssid)
            return trimmed.isEmpty ? "Wi-Fi Network" : trimmed

        case .contact(let name, let organization, _, let phone, let email, _, _):
            let candidates = [name, organization, email, phone].map(Self.singleLineTrimmed)
            return candidates.first(where: { !$0.isEmpty }) ?? "Contact"
        }
    }

    nonisolated var displaySubtitle: String {
        let trimmedCaption = Self.singleLineTrimmed(captionText)

        switch payload {
        case .urlOrText(let content):
            let trimmed = Self.singleLineTrimmed(content)
            let lowered = trimmed.lowercased()
            let kindLabel = (lowered.hasPrefix("http://") || lowered.hasPrefix("https://")) ? "URL" : "Text"
            if !trimmedCaption.isEmpty {
                return "\(kindLabel) • \(trimmedCaption)"
            }
            return kindLabel

        case .wifi(_, let encryption, let isHidden):
            let trimmedEncryption = Self.singleLineTrimmed(encryption)
            let isOpen = trimmedEncryption.isEmpty
                || trimmedEncryption.caseInsensitiveCompare("None") == .orderedSame

            var parts: [String] = []
            if isOpen {
                parts.append("Open Network")
            } else {
                parts.append(trimmedEncryption)
                parts.append("Password not stored")
            }
            if isHidden {
                parts.append("Hidden")
            }
            return parts.joined(separator: " • ")

        case .contact(_, let organization, let title, let phone, let email, let website, _):
            let primary = displayTitle
            let secondaryParts = [organization, title, email, phone, website]
                .map(Self.singleLineTrimmed)
                .filter { !$0.isEmpty && $0 != primary }

            if !secondaryParts.isEmpty {
                return secondaryParts.prefix(2).joined(separator: " • ")
            }
            if !trimmedCaption.isEmpty {
                return "Contact • \(trimmedCaption)"
            }
            return "Contact (vCard)"
        }
    }

    /// Returns a calm, static relative timestamp string without per-second jitter.
    nonisolated func formattedTimestamp(relativeTo now: Date = Date()) -> String {
        let elapsed = now.timeIntervalSince(createdAt)
        if elapsed < 60 {
            return "Just now"
        }

        let minutes = Int(elapsed / 60)
        if minutes < 60 {
            return "\(minutes)m ago"
        }

        let hours = Int(elapsed / 3600)
        if hours < 24 {
            return "\(hours)h ago"
        }

        let calendar = Calendar.current
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(createdAt, inSameDayAs: yesterday) {
            return "Yesterday"
        }

        let createdYear = calendar.component(.year, from: createdAt)
        let currentYear = calendar.component(.year, from: now)
        if createdYear == currentYear {
            return createdAt.formatted(.dateTime.month(.abbreviated).day())
        }
        return createdAt.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private nonisolated static func singleLineTrimmed(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
