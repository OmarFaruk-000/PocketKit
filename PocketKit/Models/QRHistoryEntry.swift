//
//  QRHistoryEntry.swift
//  PocketKit
//

import Foundation

// MARK: - Privacy-First History Payload Snapshot

/// Privacy-first, version-stable snapshot of the QR payload saved in offline history.
///
/// **Strict Privacy Guarantee (Option A):**
/// The `.wifi` case intentionally omits password and EAP identity fields
/// (`wifiPassword`, `eapIdentity`, `eapAnonymousIdentity`) so it is structurally
/// impossible for Wi-Fi credentials or user identities to be stored in
/// `QRHistoryEntry`, serialized to `history.json`, or written anywhere on disk.
enum QRHistoryPayloadSnapshot: Codable, Sendable, Equatable {
    case urlOrText(content: String)
    case wifi(
        ssid: String,
        encryption: String,
        isHidden: Bool,
        eapMethod: String = "",
        eapPhase2Method: String = ""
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
        case .urlOrText:
            return .urlText
        case .wifi:
            return .wifi
        case .contact:
            return .vcard
        case .email:
            return .email
        case .phoneSMS:
            return .phoneSMS
        case .event:
            return .event
        case .location:
            return .location
        case .whatsapp:
            return .whatsapp
        case .social:
            return .social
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
        case .email:
            return "envelope"
        case .phoneSMS(let phoneSMS):
            return phoneSMS.action == .sms ? "message" : "phone"
        case .event:
            return "calendar"
        case .location:
            return "mappin.and.ellipse"
        case .whatsapp:
            return "bubble.left.and.bubble.right"
        case .social:
            return "at"
        }
    }

    /// True when this entry represents a Wi-Fi QR whose credentials were intentionally
    /// omitted for privacy (always `true` for password-protected Wi-Fi entries,
    /// including `WPA2-Enterprise (EAP)`).
    nonisolated var isWiFiPasswordRedacted: Bool {
        switch self {
        case .wifi(_, let encryption, _, _, _):
            let trimmed = encryption.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && trimmed.caseInsensitiveCompare("None") != .orderedSame
        case .urlOrText, .contact, .email, .phoneSMS, .event, .location, .whatsapp, .social:
            return false
        }
    }

    private enum Kind: String, Codable, Sendable {
        case urlOrText
        case wifi
        case contact
        case email
        case phoneSMS
        // Legacy pre-Phase-2 raw values preserved for 100% backward-compatible decoding.
        case sms
        case phone
        case event
        case location
        case whatsapp
        case social
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case content
        case ssid
        case encryption
        case isHidden
        case eapMethod
        case eapPhase2Method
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
        // Email template keys
        case to
        case cc
        case bcc
        case subject
        case body
        // Phone / SMS & WhatsApp template keys
        case phoneAction
        case phoneNumber
        case message
        // Event template keys
        case eventTitle
        case eventLocation
        case isAllDay
        case startDate
        case endDate
        case eventDescription
        // Location template keys
        case latitude
        case longitude
        case locationLabel
        case locationFormat
        // Social template keys
        case socialPlatform
        case socialHandle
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
            let eapMethod = try container.decodeIfPresent(String.self, forKey: .eapMethod) ?? ""
            let eapPhase2Method = try container.decodeIfPresent(String.self, forKey: .eapPhase2Method) ?? ""
            self = .wifi(
                ssid: ssid,
                encryption: encryption,
                isHidden: isHidden,
                eapMethod: eapMethod,
                eapPhase2Method: eapPhase2Method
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

        case .email:
            let to = try container.decodeIfPresent(String.self, forKey: .to) ?? ""
            let cc = try container.decodeIfPresent(String.self, forKey: .cc) ?? ""
            let bcc = try container.decodeIfPresent(String.self, forKey: .bcc) ?? ""
            let subject = try container.decodeIfPresent(String.self, forKey: .subject) ?? ""
            let body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
            self = .email(
                QREmailPayload(
                    to: to,
                    cc: cc,
                    bcc: bcc,
                    subject: subject,
                    body: body
                )
            )

        case .phoneSMS:
            let actionRaw = try container.decodeIfPresent(String.self, forKey: .phoneAction)
                ?? QRPhoneActionMode.call.rawValue
            let action = QRPhoneActionMode.from(rawValue: actionRaw) ?? .call
            let phoneNumber = try container.decodeIfPresent(String.self, forKey: .phoneNumber) ?? ""
            let message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
            self = .phoneSMS(
                QRPhoneSMSPayload(
                    action: action,
                    phoneNumber: phoneNumber,
                    message: message
                )
            )

        case .sms:
            // Legacy `"sms"` History JSON decodes seamlessly into unified `.phoneSMS` (`.sms`).
            let phoneNumber = try container.decodeIfPresent(String.self, forKey: .phoneNumber) ?? ""
            let message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
            self = .phoneSMS(
                QRPhoneSMSPayload(
                    action: .sms,
                    phoneNumber: phoneNumber,
                    message: message
                )
            )

        case .phone:
            // Legacy `"phone"` History JSON decodes seamlessly into unified `.phoneSMS` (`.call`).
            let phoneNumber = try container.decodeIfPresent(String.self, forKey: .phoneNumber) ?? ""
            self = .phoneSMS(
                QRPhoneSMSPayload(
                    action: .call,
                    phoneNumber: phoneNumber,
                    message: ""
                )
            )

        case .event:
            let defaultRange = QREventPayload.defaultDateRange()
            let title = try container.decodeIfPresent(String.self, forKey: .eventTitle) ?? ""
            let location = try container.decodeIfPresent(String.self, forKey: .eventLocation) ?? ""
            let isAllDay = try container.decodeIfPresent(Bool.self, forKey: .isAllDay) ?? false
            let startDate = try container.decodeIfPresent(Date.self, forKey: .startDate) ?? defaultRange.start
            let endDate = try container.decodeIfPresent(Date.self, forKey: .endDate) ?? max(startDate, defaultRange.end)
            let eventDescription = try container.decodeIfPresent(String.self, forKey: .eventDescription) ?? ""
            self = .event(
                QREventPayload(
                    title: title,
                    location: location,
                    isAllDay: isAllDay,
                    startDate: startDate,
                    endDate: endDate,
                    eventDescription: eventDescription
                )
            )

        case .location:
            let latitude = try container.decodeIfPresent(String.self, forKey: .latitude) ?? ""
            let longitude = try container.decodeIfPresent(String.self, forKey: .longitude) ?? ""
            let label = try container.decodeIfPresent(String.self, forKey: .locationLabel) ?? ""
            let formatRaw = try container.decodeIfPresent(String.self, forKey: .locationFormat)
                ?? QRLocationFormat.googleMaps.rawValue
            let format = QRLocationFormat(rawValue: formatRaw) ?? .googleMaps
            self = .location(
                QRLocationPayload(
                    latitude: latitude,
                    longitude: longitude,
                    label: label,
                    format: format
                )
            )

        case .whatsapp:
            let phoneNumber = try container.decodeIfPresent(String.self, forKey: .phoneNumber) ?? ""
            let message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
            self = .whatsapp(
                QRWhatsAppPayload(
                    phoneNumber: phoneNumber,
                    message: message
                )
            )

        case .social:
            let platformRaw = try container.decodeIfPresent(String.self, forKey: .socialPlatform)
                ?? QRSocialPlatform.linkedin.rawValue
            let platform = QRSocialPlatform.from(rawValue: platformRaw) ?? .linkedin
            let handle = try container.decodeIfPresent(String.self, forKey: .socialHandle) ?? ""
            self = .social(
                QRSocialPayload(
                    platform: platform,
                    handle: handle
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

        case .wifi(let ssid, let encryption, let isHidden, let eapMethod, let eapPhase2Method):
            try container.encode(Kind.wifi.rawValue, forKey: .kind)
            try container.encode(ssid, forKey: .ssid)
            try container.encode(encryption, forKey: .encryption)
            try container.encode(isHidden, forKey: .isHidden)
            if !eapMethod.isEmpty {
                try container.encode(eapMethod, forKey: .eapMethod)
            }
            if !eapPhase2Method.isEmpty {
                try container.encode(eapPhase2Method, forKey: .eapPhase2Method)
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

        case .email(let email):
            try container.encode(Kind.email.rawValue, forKey: .kind)
            try container.encode(email.to, forKey: .to)
            if !email.cc.isEmpty {
                try container.encode(email.cc, forKey: .cc)
            }
            if !email.bcc.isEmpty {
                try container.encode(email.bcc, forKey: .bcc)
            }
            if !email.subject.isEmpty {
                try container.encode(email.subject, forKey: .subject)
            }
            if !email.body.isEmpty {
                try container.encode(email.body, forKey: .body)
            }

        case .phoneSMS(let phoneSMS):
            try container.encode(Kind.phoneSMS.rawValue, forKey: .kind)
            try container.encode(phoneSMS.action.rawValue, forKey: .phoneAction)
            try container.encode(phoneSMS.phoneNumber, forKey: .phoneNumber)
            if phoneSMS.action == .sms, !phoneSMS.message.isEmpty {
                try container.encode(phoneSMS.message, forKey: .message)
            }

        case .event(let event):
            try container.encode(Kind.event.rawValue, forKey: .kind)
            try container.encode(event.title, forKey: .eventTitle)
            if !event.location.isEmpty {
                try container.encode(event.location, forKey: .eventLocation)
            }
            try container.encode(event.isAllDay, forKey: .isAllDay)
            try container.encode(event.startDate, forKey: .startDate)
            try container.encode(event.endDate, forKey: .endDate)
            if !event.eventDescription.isEmpty {
                try container.encode(event.eventDescription, forKey: .eventDescription)
            }

        case .location(let location):
            try container.encode(Kind.location.rawValue, forKey: .kind)
            try container.encode(location.latitude, forKey: .latitude)
            try container.encode(location.longitude, forKey: .longitude)
            if !location.label.isEmpty {
                try container.encode(location.label, forKey: .locationLabel)
            }
            try container.encode(location.format.rawValue, forKey: .locationFormat)

        case .whatsapp(let whatsapp):
            try container.encode(Kind.whatsapp.rawValue, forKey: .kind)
            try container.encode(whatsapp.phoneNumber, forKey: .phoneNumber)
            if !whatsapp.message.isEmpty {
                try container.encode(whatsapp.message, forKey: .message)
            }

        case .social(let social):
            try container.encode(Kind.social.rawValue, forKey: .kind)
            try container.encode(social.platform.rawValue, forKey: .socialPlatform)
            try container.encode(social.handle, forKey: .socialHandle)
        }
    }
}

// MARK: - Versioned Offline QR History Entry

/// Forward-compatible, privacy-first offline QR history entry.
///
/// Captures the active QR payload (with Wi-Fi passwords and EAP identities
/// structurally omitted), caption text, and `QRDesignSnapshot` referencing any
/// custom center logo strictly via an external UUID (`logoAssetID`) inside
/// `HistoryLogos/`.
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

        case .wifi(let ssid, _, _, _, _):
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

        case .email(let email):
            let recipient = Self.singleLineTrimmed(email.to)
            return recipient.isEmpty ? "Email" : recipient

        case .phoneSMS(let phoneSMS):
            let number = Self.singleLineTrimmed(phoneSMS.phoneNumber)
            if !number.isEmpty {
                return number
            }
            return phoneSMS.action == .sms ? "SMS" : "Phone"

        case .event(let event):
            let title = Self.singleLineTrimmed(event.title)
            return title.isEmpty ? "Event" : title

        case .location(let location):
            let label = Self.singleLineTrimmed(location.label)
            if !label.isEmpty {
                return label
            }
            let lat = Self.singleLineTrimmed(location.latitude)
            let lon = Self.singleLineTrimmed(location.longitude)
            if !lat.isEmpty && !lon.isEmpty {
                return "\(lat), \(lon)"
            }
            return "Location"

        case .whatsapp(let whatsapp):
            let phone = Self.singleLineTrimmed(whatsapp.phoneNumber)
            return phone.isEmpty ? "WhatsApp" : phone

        case .social(let social):
            let normalized = QRCodeService.normalizeSocialHandle(social.handle, for: social.platform)
            if !normalized.isEmpty {
                switch social.platform {
                case .reddit:
                    return "u/\(normalized)"
                case .threads, .youtube:
                    return "@\(normalized)"
                case .linkedin, .github, .instagram, .x, .facebook, .telegram:
                    return normalized
                }
            }
            let fallback = Self.singleLineTrimmed(social.handle)
            return fallback.isEmpty ? social.platform.label : fallback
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

        case .wifi(_, let encryption, let isHidden, _, _):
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

        case .email(let email):
            let subject = Self.singleLineTrimmed(email.subject)
            let body = Self.singleLineTrimmed(email.body)
            if !subject.isEmpty {
                return "Email • \(subject)"
            }
            if !body.isEmpty {
                return "Email • \(body)"
            }
            if !trimmedCaption.isEmpty {
                return "Email • \(trimmedCaption)"
            }
            return "Email"

        case .phoneSMS(let phoneSMS):
            switch phoneSMS.action {
            case .call:
                if !trimmedCaption.isEmpty {
                    return "Phone • \(trimmedCaption)"
                }
                return "Phone Call"
            case .sms:
                let message = Self.singleLineTrimmed(phoneSMS.message)
                if !message.isEmpty {
                    return "SMS • \(message)"
                }
                if !trimmedCaption.isEmpty {
                    return "SMS • \(trimmedCaption)"
                }
                return "SMS Message"
            }

        case .event(let event):
            let dateSummary: String
            if event.isAllDay {
                dateSummary = "\(event.startDate.formatted(.dateTime.month(.abbreviated).day().year())) (All-Day)"
            } else {
                dateSummary = event.startDate.formatted(.dateTime.month(.abbreviated).day().hour().minute())
            }
            let loc = Self.singleLineTrimmed(event.location)
            if !loc.isEmpty {
                return "\(dateSummary) • \(loc)"
            }
            if !trimmedCaption.isEmpty {
                return "\(dateSummary) • \(trimmedCaption)"
            }
            return dateSummary

        case .location(let location):
            let formatShort: String
            switch location.format {
            case .googleMaps:
                formatShort = "Google Maps"
            case .appleMaps:
                formatShort = "Apple Maps"
            case .geoURI:
                formatShort = "geo: URI"
            }
            let label = Self.singleLineTrimmed(location.label)
            let lat = Self.singleLineTrimmed(location.latitude)
            let lon = Self.singleLineTrimmed(location.longitude)
            if !label.isEmpty, !lat.isEmpty, !lon.isEmpty {
                return "\(formatShort) • \(lat), \(lon)"
            }
            if !trimmedCaption.isEmpty {
                return "\(formatShort) • \(trimmedCaption)"
            }
            return formatShort

        case .whatsapp(let whatsapp):
            let message = Self.singleLineTrimmed(whatsapp.message)
            if !message.isEmpty {
                return "WhatsApp • \(message)"
            }
            if !trimmedCaption.isEmpty {
                return "WhatsApp • \(trimmedCaption)"
            }
            return "WhatsApp Chat"

        case .social(let social):
            if !trimmedCaption.isEmpty {
                return "\(social.platform.label) • \(trimmedCaption)"
            }
            return "\(social.platform.label) Profile"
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
