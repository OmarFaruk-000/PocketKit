//
//  QRCodeViewModel+Templates.swift
//  PocketKit
//
//  Modular form bindings, validation, sample loaders, clear actions, and payload
//  builders for the Email, Phone / SMS, Event, Location, WhatsApp, and Social QR templates.
//

import Foundation
import AppKit

extension QRCodeViewModel {
    // MARK: - Email (`mailto:` — RFC 6068)

    var emailTo: String {
        get { emailDraft.to }
        set {
            guard emailDraft.to != newValue else { return }
            emailDraft.to = newValue
        }
    }

    var emailCC: String {
        get { emailDraft.cc }
        set {
            guard emailDraft.cc != newValue else { return }
            emailDraft.cc = newValue
        }
    }

    var emailBCC: String {
        get { emailDraft.bcc }
        set {
            guard emailDraft.bcc != newValue else { return }
            emailDraft.bcc = newValue
        }
    }

    var emailSubject: String {
        get { emailDraft.subject }
        set {
            guard emailDraft.subject != newValue else { return }
            emailDraft.subject = newValue
        }
    }

    var emailBody: String {
        get { emailDraft.body }
        set {
            guard emailDraft.body != newValue else { return }
            emailDraft.body = newValue
        }
    }

    var currentEmailPayload: QREmailPayload {
        emailDraft
    }

    var hasEmailFormInput: Bool {
        !emailDraft.to.isEmpty
            || !emailDraft.cc.isEmpty
            || !emailDraft.bcc.isEmpty
            || !emailDraft.subject.isEmpty
            || !emailDraft.body.isEmpty
    }

    func applyEmailPayload(_ payload: QREmailPayload) {
        emailDraft = payload
    }

    func clearEmailFields() {
        emailDraft = QREmailPayload()
    }

    // MARK: - Unified Phone / SMS (`tel:` & `SMSTO:`)

    var phoneActionMode: QRPhoneActionMode {
        get { phoneSMSDraft.action }
        set {
            guard phoneSMSDraft.action != newValue else { return }
            phoneSMSDraft.action = newValue
        }
    }

    var phoneSMSNumber: String {
        get { phoneSMSDraft.phoneNumber }
        set {
            guard phoneSMSDraft.phoneNumber != newValue else { return }
            phoneSMSDraft.phoneNumber = newValue
        }
    }

    var phoneSMSMessage: String {
        get { phoneSMSDraft.message }
        set {
            guard phoneSMSDraft.message != newValue else { return }
            phoneSMSDraft.message = newValue
        }
    }

    var currentPhoneSMSPayload: QRPhoneSMSPayload {
        phoneSMSDraft
    }

    var hasPhoneSMSFormInput: Bool {
        phoneSMSDraft.hasFormInput
    }

    func applyPhoneSMSPayload(_ payload: QRPhoneSMSPayload) {
        phoneSMSDraft = payload
    }

    func clearPhoneSMSFields() {
        phoneSMSDraft = QRPhoneSMSPayload(action: phoneSMSDraft.action)
    }

    // MARK: - Event (`VCALENDAR` / `VEVENT` — RFC 5545)

    var eventTitle: String {
        get { eventDraft.title }
        set {
            guard eventDraft.title != newValue else { return }
            eventDraft.title = newValue
        }
    }

    var eventLocation: String {
        get { eventDraft.location }
        set {
            guard eventDraft.location != newValue else { return }
            eventDraft.location = newValue
        }
    }

    var eventIsAllDay: Bool {
        get { eventDraft.isAllDay }
        set {
            guard eventDraft.isAllDay != newValue else { return }
            var updated = eventDraft
            updated.isAllDay = newValue
            if updated.endDate < updated.startDate {
                updated.endDate = updated.startDate
            }
            eventDraft = updated
        }
    }

    /// Auto-guards `eventEndDate` so moving `Start` past `End` automatically advances `End` to `Start`.
    var eventStartDate: Date {
        get { eventDraft.startDate }
        set {
            let normalized = QREventPayload.normalizeDate(newValue)
            var updated = eventDraft
            updated.startDate = normalized
            if updated.endDate < normalized {
                updated.endDate = normalized
            }
            eventHasCustomDateInput = true
            guard updated != eventDraft else { return }
            eventDraft = updated
        }
    }

    /// Auto-guards `eventEndDate` so moving `End` earlier than `Start` clamps `End` to `>= Start`.
    var eventEndDate: Date {
        get { eventDraft.endDate }
        set {
            let normalized = QREventPayload.normalizeDate(newValue)
            var updated = eventDraft
            updated.endDate = max(updated.startDate, normalized)
            eventHasCustomDateInput = true
            guard updated != eventDraft else { return }
            eventDraft = updated
        }
    }

    var eventDescription: String {
        get { eventDraft.eventDescription }
        set {
            guard eventDraft.eventDescription != newValue else { return }
            eventDraft.eventDescription = newValue
        }
    }

    var currentEventPayload: QREventPayload {
        eventDraft
    }

    var hasEventFormInput: Bool {
        !eventDraft.title.isEmpty
            || !eventDraft.location.isEmpty
            || !eventDraft.eventDescription.isEmpty
            || eventDraft.isAllDay
            || eventHasCustomDateInput
    }

    func applyEventPayload(_ payload: QREventPayload) {
        eventHasCustomDateInput = payload.hasTextInput || payload.isAllDay
        eventDraft = payload
    }

    func clearEventFields() {
        eventHasCustomDateInput = false
        eventDraft = QREventPayload()
    }

    // MARK: - Location (Google Maps, Apple Maps & `geo:` URI)

    var locationLatitude: String {
        get { locationDraft.latitude }
        set {
            guard locationDraft.latitude != newValue else { return }
            locationDraft.latitude = newValue
        }
    }

    var locationLongitude: String {
        get { locationDraft.longitude }
        set {
            guard locationDraft.longitude != newValue else { return }
            locationDraft.longitude = newValue
        }
    }

    var locationLabel: String {
        get { locationDraft.label }
        set {
            guard locationDraft.label != newValue else { return }
            locationDraft.label = newValue
        }
    }

    var locationFormat: QRLocationFormat {
        get { locationDraft.format }
        set {
            guard locationDraft.format != newValue else { return }
            locationDraft.format = newValue
        }
    }

    var currentLocationPayload: QRLocationPayload {
        locationDraft
    }

    /// Subtle inline coordinate validation message when non-empty latitude/longitude
    /// input is non-numeric or outside `-90...90` / `-180...180`.
    var locationCoordinateValidationMessage: String? {
        QRCodeService.locationValidationError(
            latitude: locationDraft.latitude,
            longitude: locationDraft.longitude
        )
    }

    var hasLocationFormInput: Bool {
        !locationDraft.latitude.isEmpty
            || !locationDraft.longitude.isEmpty
            || !locationDraft.label.isEmpty
            || locationDraft.format != .googleMaps
    }

    func applyLocationPayload(_ payload: QRLocationPayload) {
        locationDraft = payload
    }

    /// Applies freshly fetched live GPS coordinates (6 decimal places) and clears
    /// any stale or sample `Place Label` so the pin and QR payload never display
    /// a mismatched location name while keeping the selected map format intact.
    @MainActor
    func applyCurrentLocation(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite else { return }

        let clampedLatitude = min(max(latitude, -90), 90)
        var normalizedLongitude = longitude.truncatingRemainder(dividingBy: 360)
        if normalizedLongitude > 180 {
            normalizedLongitude -= 360
        } else if normalizedLongitude < -180 {
            normalizedLongitude += 360
        }

        let posixLocale = Locale(identifier: "en_US_POSIX")
        locationDraft = QRLocationPayload(
            latitude: String(format: "%.6f", locale: posixLocale, clampedLatitude),
            longitude: String(format: "%.6f", locale: posixLocale, normalizedLongitude),
            label: "",
            format: locationDraft.format
        )
    }

    func clearLocationFields() {
        locationDraft = QRLocationPayload()
    }

    // MARK: - WhatsApp (Click-to-Chat — `https://wa.me/...`)

    var whatsappPhoneNumber: String {
        get { whatsappDraft.phoneNumber }
        set {
            guard whatsappDraft.phoneNumber != newValue else { return }
            whatsappDraft.phoneNumber = newValue
        }
    }

    var whatsappMessage: String {
        get { whatsappDraft.message }
        set {
            guard whatsappDraft.message != newValue else { return }
            whatsappDraft.message = newValue
        }
    }

    var currentWhatsAppPayload: QRWhatsAppPayload {
        whatsappDraft
    }

    var hasWhatsAppFormInput: Bool {
        whatsappDraft.hasFormInput
    }

    func applyWhatsAppPayload(_ payload: QRWhatsAppPayload) {
        whatsappDraft = payload
    }

    func clearWhatsAppFields() {
        whatsappDraft = QRWhatsAppPayload()
    }

    // MARK: - Social (Unified 9-Platform Profile Link Builder)

    var socialPlatform: QRSocialPlatform {
        get { socialDraft.platform }
        set {
            guard socialDraft.platform != newValue else { return }
            socialDraft.platform = newValue
        }
    }

    var socialHandle: String {
        get { socialDraft.handle }
        set {
            guard socialDraft.handle != newValue else { return }
            socialDraft.handle = newValue
        }
    }

    var currentSocialPayload: QRSocialPayload {
        socialDraft
    }

    var encodedSocialPayload: String {
        QRCodeService.encodeSocialPayload(socialDraft)
    }

    var hasSocialFormInput: Bool {
        socialDraft.hasFormInput
    }

    func applySocialPayload(_ payload: QRSocialPayload) {
        socialDraft = payload
    }

    func clearSocialFields() {
        socialDraft = QRSocialPayload()
    }

    /// Applies the active social platform's scan-safe solid brand foreground color
    /// as a single undoable style mutation (disabling gradient if active).
    @MainActor
    func applySocialBrandColor() {
        let platform = socialPlatform
        let targetColor = platform.brandForegroundColor
        guard useGradient || foregroundColor != targetColor else { return }
        performUndoableStyleMutation(actionName: "\(platform.shortName) Brand Color") {
            if useGradient {
                useGradient = false
            }
            foregroundColor = targetColor
        }
    }

    /// Clean caption text for the active social profile (`"@<handle>"` when a handle
    /// is entered, or `"Follow on <Platform>"` when empty).
    var suggestedSocialCaption: String {
        let platform = socialPlatform
        let trimmedRaw = socialHandle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRaw.isEmpty else {
            return "Follow on \(platform.shortName)"
        }

        let extracted: String
        if let url = URL(string: encodedSocialPayload),
           let host = url.host,
           !host.isEmpty {
            let components = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            if let last = components.last, !last.isEmpty {
                extracted = last
            } else {
                extracted = trimmedRaw
            }
        } else {
            extracted = trimmedRaw
        }

        let cleaned = extracted
            .trimmingCharacters(in: CharacterSet(charactersIn: "@/"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else {
            return "Follow on \(platform.shortName)"
        }

        return String("@\(cleaned)".prefix(Self.maxCaptionLength))
    }

    /// Applies a rendered vector brand badge to the active mode's Center Logo slot
    /// as a single undoable style mutation, ensuring High error correction for scanning.
    @MainActor
    func applySocialCenterLogo(_ image: NSImage) {
        let platform = socialPlatform
        performUndoableStyleMutation(actionName: "\(platform.shortName) Center Logo") {
            let wasSuppressing = isSuppressingGeneration
            isSuppressingGeneration = true
            logo = image
            centerImageFitMode = .fit
            if !autoBoostErrorCorrectionForCenterMark && storedCorrectionLevel != .high {
                storedCorrectionLevel = .high
            }
            isSuppressingGeneration = wasSuppressing
            if !wasSuppressing {
                generateQRCode()
            }
        }
    }

    /// Enables and populates the active mode's bottom Caption with a clean handle or
    /// platform label as a single undoable style mutation.
    @MainActor
    func applySocialQuickCaption() {
        let platform = socialPlatform
        let targetCaption = suggestedSocialCaption
        guard captionText != targetCaption || captionPosition != .bottom else { return }
        performUndoableStyleMutation(actionName: "\(platform.shortName) Quick Caption") {
            let wasSuppressing = isSuppressingGeneration
            isSuppressingGeneration = true
            captionPosition = .bottom
            captionText = targetCaption
            isSuppressingGeneration = wasSuppressing
            if !wasSuppressing {
                generateQRCode()
            }
        }
    }

    // MARK: - Unified Template Payload & Sample Helpers

    func encodedTemplatePayload(for mode: QRType) -> String {
        switch mode {
        case .email:
            return QRCodeService.encodeEmailPayload(emailDraft)
        case .phoneSMS:
            return QRCodeService.encodePhoneSMSPayload(phoneSMSDraft)
        case .event:
            return QRCodeService.encodeEventPayload(eventDraft)
        case .location:
            return QRCodeService.encodeLocationPayload(locationDraft)
        case .whatsapp:
            return QRCodeService.encodeWhatsAppPayload(whatsappDraft)
        case .social:
            return QRCodeService.encodeSocialPayload(socialDraft)
        case .urlText, .wifi, .vcard:
            return ""
        }
    }

    func applyCoreTemplateSample(for mode: QRType) {
        switch mode {
        case .email:
            applyEmailPayload(
                QREmailPayload(
                    to: "hello@pocketkit.app",
                    cc: "team@pocketkit.app",
                    bcc: "",
                    subject: "PocketKit Studio Inquiry",
                    body: "Hi team,\n\nSharing quick feedback from PocketKit QR Code Studio."
                )
            )

        case .phoneSMS:
            switch phoneActionMode {
            case .call:
                applyPhoneSMSPayload(
                    QRPhoneSMSPayload(
                        action: .call,
                        phoneNumber: "+1 (212) 555-0142",
                        message: ""
                    )
                )
            case .sms:
                applyPhoneSMSPayload(
                    QRPhoneSMSPayload(
                        action: .sms,
                        phoneNumber: "+1 (212) 555-0173",
                        message: "Hi! Checking in from PocketKit QR Code Studio."
                    )
                )
            }

        case .event:
            let range = QREventPayload.defaultDateRange()
            applyEventPayload(
                QREventPayload(
                    title: "PocketKit Release Sync",
                    location: "Dhaka Studio • Conference Room A",
                    isAllDay: false,
                    startDate: range.start,
                    endDate: range.end,
                    eventDescription: "Review offline QR templates and scan verification."
                )
            )

        case .location:
            applyLocationPayload(
                QRLocationPayload(
                    latitude: "23.8103",
                    longitude: "90.4125",
                    label: "Dhaka, Bangladesh",
                    format: locationDraft.format
                )
            )

        case .whatsapp:
            applyWhatsAppPayload(
                QRWhatsAppPayload(
                    phoneNumber: "+1 (555) 012-3456",
                    message: "Hi! I scanned your PocketKit QR code."
                )
            )

        case .social:
            applySocialPayload(
                QRSocialPayload(
                    platform: .github,
                    handle: "pocketkit-app"
                )
            )

        case .urlText, .wifi, .vcard:
            break
        }
    }
}
