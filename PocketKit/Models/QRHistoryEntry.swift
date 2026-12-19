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
        isHidden: Bool,
        eapIdentity: String = "",
        eapMethod: String = "",
        eapPhase2Method: String = "",
        eapAnonymousIdentity: String = ""
    )
    case contact(QRContactPayload)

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
    /// omitted for privacy (always `true` for password-protected Wi-Fi entries,
    /// including `WPA2-Enterprise (EAP)`).
    nonisolated var isWiFiPasswordRedacted: Bool {
        switch self {
        case .wifi(_, let encryption, _, _, _, _, _):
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
        case eapIdentity
        case eapMethod
        case eapPhase2Method
        case eapAnonymousIdentity
        // Legacy & structured contact keys
        case name
        case firstName
        case lastName
        case organization
        case department
        case title
        case phone
        case mobilePhone
        case workPhone
        case homePhone
        case email
        case website
        case address
        case street
        case city
        case state
        case postalCode
        case country
        case nickname
        case birthday
        case linkedIn
        case gitHub
        case notes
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
            let encryption = try container.decodeIfPresent(String.self, forKey: .encryption) ?? QRWiFiSecurityType.wpa.rawValue
            let isHidden = try container.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
            let eapIdentity = try container.decodeIfPresent(String.self, forKey: .eapIdentity) ?? ""
            let eapMethod = try container.decodeIfPresent(String.self, forKey: .eapMethod) ?? ""
            let eapPhase2Method = try container.decodeIfPresent(String.self, forKey: .eapPhase2Method) ?? ""
            let eapAnonymousIdentity = try container.decodeIfPresent(String.self, forKey: .eapAnonymousIdentity) ?? ""
            self = .wifi(
                ssid: ssid,
                encryption: encryption,
                isHidden: isHidden,
                eapIdentity: eapIdentity,
                eapMethod: eapMethod,
                eapPhase2Method: eapPhase2Method,
                eapAnonymousIdentity: eapAnonymousIdentity
            )

        case .contact:
            let decodedFirstName = try container.decodeIfPresent(String.self, forKey: .firstName)
            let decodedLastName = try container.decodeIfPresent(String.self, forKey: .lastName)
            let legacyName = try container.decodeIfPresent(String.self, forKey: .name) ?? ""

            let firstName: String
            let lastName: String
            if decodedFirstName != nil || decodedLastName != nil {
                firstName = decodedFirstName ?? ""
                lastName = decodedLastName ?? ""
            } else {
                let split = QRCodeService.splitFullName(legacyName)
                firstName = split.firstName
                lastName = split.lastName
            }

            let organization = try container.decodeIfPresent(String.self, forKey: .organization) ?? ""
            let department = try container.decodeIfPresent(String.self, forKey: .department) ?? ""
            let title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""

            let decodedMobile = try container.decodeIfPresent(String.self, forKey: .mobilePhone)
            let legacyPhone = try container.decodeIfPresent(String.self, forKey: .phone) ?? ""
            let mobilePhone = decodedMobile ?? legacyPhone
            let workPhone = try container.decodeIfPresent(String.self, forKey: .workPhone) ?? ""
            let homePhone = try container.decodeIfPresent(String.self, forKey: .homePhone) ?? ""

            let email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
            let website = try container.decodeIfPresent(String.self, forKey: .website) ?? ""

            let decodedStreet = try container.decodeIfPresent(String.self, forKey: .street)
            let decodedCity = try container.decodeIfPresent(String.self, forKey: .city)
            let decodedState = try container.decodeIfPresent(String.self, forKey: .state)
            let decodedPostalCode = try container.decodeIfPresent(String.self, forKey: .postalCode)
            let decodedCountry = try container.decodeIfPresent(String.self, forKey: .country)
            let legacyAddress = try container.decodeIfPresent(String.self, forKey: .address) ?? ""

            let hasStructuredAddressKeys = decodedStreet != nil
                || decodedCity != nil
                || decodedState != nil
                || decodedPostalCode != nil
                || decodedCountry != nil

            let street = hasStructuredAddressKeys ? (decodedStreet ?? "") : legacyAddress
            let city = decodedCity ?? ""
            let state = decodedState ?? ""
            let postalCode = decodedPostalCode ?? ""
            let country = decodedCountry ?? ""

            let nickname = try container.decodeIfPresent(String.self, forKey: .nickname) ?? ""
            let birthday = try container.decodeIfPresent(String.self, forKey: .birthday) ?? ""
            let linkedIn = try container.decodeIfPresent(String.self, forKey: .linkedIn) ?? ""
            let gitHub = try container.decodeIfPresent(String.self, forKey: .gitHub) ?? ""
            let notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""

            self = .contact(
                QRContactPayload(
                    firstName: firstName,
                    lastName: lastName,
                    organization: organization,
                    department: department,
                    title: title,
                    mobilePhone: mobilePhone,
                    workPhone: workPhone,
                    homePhone: homePhone,
                    email: email,
                    website: website,
                    street: street,
                    city: city,
                    state: state,
                    postalCode: postalCode,
                    country: country,
                    nickname: nickname,
                    birthday: birthday,
                    linkedIn: linkedIn,
                    gitHub: gitHub,
                    notes: notes
                )
            )
        }
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .urlOrText(let content):
            try container.encode(Kind.urlOrText.rawValue, forKey: .kind)
            try container.encode(content, forKey: .content)

        case .wifi(let ssid, let encryption, let isHidden, let eapIdentity, let eapMethod, let eapPhase2Method, let eapAnonymousIdentity):
            try container.encode(Kind.wifi.rawValue, forKey: .kind)
            try container.encode(ssid, forKey: .ssid)
            try container.encode(encryption, forKey: .encryption)
            try container.encode(isHidden, forKey: .isHidden)
            if !eapIdentity.isEmpty {
                try container.encode(eapIdentity, forKey: .eapIdentity)
            }
            if !eapMethod.isEmpty {
                try container.encode(eapMethod, forKey: .eapMethod)
            }
            if !eapPhase2Method.isEmpty {
                try container.encode(eapPhase2Method, forKey: .eapPhase2Method)
            }
            if !eapAnonymousIdentity.isEmpty {
                try container.encode(eapAnonymousIdentity, forKey: .eapAnonymousIdentity)
            }

        case .contact(let contact):
            try container.encode(Kind.contact.rawValue, forKey: .kind)
            try container.encode(contact.fullName, forKey: .name)
            try container.encode(contact.firstName, forKey: .firstName)
            try container.encode(contact.lastName, forKey: .lastName)
            try container.encode(contact.organization, forKey: .organization)
            if !contact.department.isEmpty {
                try container.encode(contact.department, forKey: .department)
            }
            try container.encode(contact.title, forKey: .title)
            try container.encode(contact.primaryPhone, forKey: .phone)
            try container.encode(contact.mobilePhone, forKey: .mobilePhone)
            if !contact.workPhone.isEmpty {
                try container.encode(contact.workPhone, forKey: .workPhone)
            }
            if !contact.homePhone.isEmpty {
                try container.encode(contact.homePhone, forKey: .homePhone)
            }
            try container.encode(contact.email, forKey: .email)
            try container.encode(contact.website, forKey: .website)
            try container.encode(contact.formattedAddress, forKey: .address)
            try container.encode(contact.street, forKey: .street)
            if !contact.city.isEmpty {
                try container.encode(contact.city, forKey: .city)
            }
            if !contact.state.isEmpty {
                try container.encode(contact.state, forKey: .state)
            }
            if !contact.postalCode.isEmpty {
                try container.encode(contact.postalCode, forKey: .postalCode)
            }
            if !contact.country.isEmpty {
                try container.encode(contact.country, forKey: .country)
            }
            if !contact.nickname.isEmpty {
                try container.encode(contact.nickname, forKey: .nickname)
            }
            if !contact.birthday.isEmpty {
                try container.encode(contact.birthday, forKey: .birthday)
            }
            if !contact.linkedIn.isEmpty {
                try container.encode(contact.linkedIn, forKey: .linkedIn)
            }
            if !contact.gitHub.isEmpty {
                try container.encode(contact.gitHub, forKey: .gitHub)
            }
            if !contact.notes.isEmpty {
                try container.encode(contact.notes, forKey: .notes)
            }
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

        case .wifi(let ssid, _, _, _, _, _, _):
            let trimmed = Self.singleLineTrimmed(ssid)
            return trimmed.isEmpty ? "Wi-Fi Network" : trimmed

        case .contact(let contact):
            let candidates = [
                contact.fullName,
                contact.organization,
                contact.nickname,
                contact.email,
                contact.primaryPhone
            ].map(Self.singleLineTrimmed)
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

        case .wifi(_, let encryption, let isHidden, _, _, _, _):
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

        case .contact(let contact):
            let primary = displayTitle
            let secondaryParts = [
                contact.organization,
                contact.department,
                contact.title,
                contact.email,
                contact.primaryPhone,
                contact.website
            ]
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
