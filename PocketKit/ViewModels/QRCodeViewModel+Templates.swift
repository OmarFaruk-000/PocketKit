//
//  QRCodeViewModel+Templates.swift
//  PocketKit
//
//  Modular form bindings, validation, sample loaders, clear actions, and payload
//  builders for the Email, SMS, Phone, Event, and Location QR templates.
//

import Foundation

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

    // MARK: - SMS (`SMSTO:`)

    var smsPhoneNumber: String {
        get { smsDraft.phoneNumber }
        set {
            guard smsDraft.phoneNumber != newValue else { return }
            smsDraft.phoneNumber = newValue
        }
    }

    var smsMessage: String {
        get { smsDraft.message }
        set {
            guard smsDraft.message != newValue else { return }
            smsDraft.message = newValue
        }
    }

    var currentSMSPayload: QRSMSPayload {
        smsDraft
    }

    var hasSMSFormInput: Bool {
        !smsDraft.phoneNumber.isEmpty || !smsDraft.message.isEmpty
    }

    func applySMSPayload(_ payload: QRSMSPayload) {
        smsDraft = payload
    }

    func clearSMSFields() {
        smsDraft = QRSMSPayload()
    }

    // MARK: - Phone (`tel:`)

    var phoneNumber: String {
        get { phoneDraft.phoneNumber }
        set {
            guard phoneDraft.phoneNumber != newValue else { return }
            phoneDraft.phoneNumber = newValue
        }
    }

    var currentPhonePayload: QRPhonePayload {
        phoneDraft
    }

    var hasPhoneFormInput: Bool {
        !phoneDraft.phoneNumber.isEmpty
    }

    func applyPhonePayload(_ payload: QRPhonePayload) {
        phoneDraft = payload
    }

    func clearPhoneFields() {
        phoneDraft = QRPhonePayload()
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

    func clearLocationFields() {
        locationDraft = QRLocationPayload()
    }

    // MARK: - Unified Template Payload & Sample Helpers

    func encodedTemplatePayload(for mode: QRType) -> String {
        switch mode {
        case .email:
            return QRCodeService.encodeEmailPayload(emailDraft)
        case .sms:
            return QRCodeService.encodeSMSPayload(smsDraft)
        case .phone:
            return QRCodeService.encodePhonePayload(phoneDraft)
        case .event:
            return QRCodeService.encodeEventPayload(eventDraft)
        case .location:
            return QRCodeService.encodeLocationPayload(locationDraft)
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

        case .sms:
            applySMSPayload(
                QRSMSPayload(
                    phoneNumber: "+1 (212) 555-0173",
                    message: "Hi! Checking in from PocketKit QR Code Studio."
                )
            )

        case .phone:
            applyPhonePayload(
                QRPhonePayload(phoneNumber: "+1 (212) 555-0142")
            )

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

        case .urlText, .wifi, .vcard:
            break
        }
    }
}
