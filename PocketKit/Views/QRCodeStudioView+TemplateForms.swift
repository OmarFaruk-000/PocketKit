//
//  QRCodeStudioView+TemplateForms.swift
//  PocketKit
//
//  Modular full-height form views for the Email, SMS, Phone, Event, and Location
//  QR Code Studio templates, matching the exact Bento layout, scroll safety,
//  Light/Dark contrast polish, and bottom Compatibility Info Strip of Wi-Fi & Contact.
//

import SwiftUI

// MARK: - Shared Full-Height Template Card Scaffold

private struct QRTemplateCardScaffold<FormContent: View>: View {
    let fillsAvailableHeight: Bool
    /// When `true`, the form content is stretched to at least the visible scroll
    /// height so a flexible child (multi-line editor / map) can fill the space down
    /// to the Compatibility Info Strip; content still scrolls safely when taller.
    var expandsFormContent: Bool = false
    let compatibilityText: String
    let compatibilitySymbol: String
    let clearAccessibilityLabel: String
    let canClear: Bool
    let onClear: () -> Void
    @ViewBuilder let formContent: () -> FormContent

    @Environment(\.colorScheme) private var colorScheme

    private var subtleSurfaceBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.04)
    }

    private var subtleSurfaceBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.18) : Color.white.opacity(0.10)
    }

    var body: some View {
        if fillsAvailableHeight {
            VStack(alignment: .leading, spacing: 10) {
                if expandsFormContent {
                    GeometryReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            formContent()
                                .padding(.horizontal, 14)
                                .padding(.vertical, 3)
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: proxy.size.height,
                                    alignment: .top
                                )
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        formContent()
                            .padding(.horizontal, 14)
                            .padding(.vertical, 3)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }

                VStack(alignment: .leading, spacing: 10) {
                    compatibilityStrip
                    footerRow
                }
                .padding(.horizontal, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                formContent()
                compatibilityStrip
                footerRow
            }
            .padding(.horizontal, 14)
        }
    }

    private var compatibilityStrip: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: compatibilitySymbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 14, alignment: .center)

            Text(compatibilityText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(subtleSurfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(subtleSurfaceBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Compatibility: \(compatibilityText)")
    }

    private var footerRow: some View {
        HStack {
            Button("Clear", action: onClear)
                .disabled(!canClear)
                .accessibilityLabel(clearAccessibilityLabel)
            Spacer()
        }
    }
}

// MARK: - Shared Multi-Line Template TextEditor

private struct QRTemplateMultilineField: View {
    let label: String
    @Binding var text: String
    let minHeight: CGFloat
    let maxHeight: CGFloat
    let accessibilityLabel: String

    @Environment(\.colorScheme) private var colorScheme

    private var borderColor: Color {
        let base = colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
        return colorScheme == .light ? base : base.opacity(0.85)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $text)
                .font(.body)
                .textFieldStyle(.plain)
                .frame(minHeight: minHeight, maxHeight: maxHeight)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                )
                .accessibilityLabel(accessibilityLabel)
        }
        // Let the editor container absorb leftover vertical space so no empty gap
        // remains above the Compatibility Info Strip.
        .frame(maxWidth: .infinity, maxHeight: maxHeight == .infinity ? .infinity : nil, alignment: .top)
    }
}

// MARK: - A. Email (`mailto:` — RFC 6068)

struct QREmailTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            expandsFormContent: true,
            compatibilityText: "iOS & Android Camera Ready • Opens default Mail app",
            compatibilitySymbol: "camera.viewfinder",
            clearAccessibilityLabel: "Clear email fields",
            canClear: viewModel.hasEmailFormInput,
            onClear: { viewModel.clearEmailFields() }
        ) {
            VStack(alignment: .leading, spacing: 9) {
                TextField("To (e.g. hello@example.com)", text: $viewModel.emailTo)
                    .accessibilityLabel("Email recipient To")

                HStack(spacing: 8) {
                    TextField("CC (Optional)", text: $viewModel.emailCC)
                        .accessibilityLabel("Email CC")

                    TextField("BCC (Optional)", text: $viewModel.emailBCC)
                        .accessibilityLabel("Email BCC")
                }

                TextField("Subject (Optional)", text: $viewModel.emailSubject)
                    .accessibilityLabel("Email subject")

                QRTemplateMultilineField(
                    label: "Body (Optional)",
                    text: $viewModel.emailBody,
                    minHeight: 110,
                    maxHeight: .infinity,
                    accessibilityLabel: "Email body"
                )
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

// MARK: - B. Unified Phone / SMS (`tel:` & `SMSTO:`)

struct QRPhoneSMSTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    private var sanitizedPreviewNumber: String? {
        let trimmed = viewModel.phoneSMSNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let sanitized = QRCodeService.sanitizePhoneNumber(trimmed)
        guard !sanitized.isEmpty, sanitized != trimmed else { return nil }
        return sanitized
    }

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            expandsFormContent: viewModel.phoneActionMode == .sms,
            compatibilityText: viewModel.phoneActionMode.compatibilitySummary,
            compatibilitySymbol: "camera.viewfinder",
            clearAccessibilityLabel: "Clear phone and SMS fields",
            canClear: viewModel.hasPhoneSMSFormInput,
            onClear: { viewModel.clearPhoneSMSFields() }
        ) {
            VStack(alignment: .leading, spacing: 9) {
                Picker("Action", selection: $viewModel.phoneActionMode) {
                    ForEach(QRPhoneActionMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Phone or SMS action mode")

                TextField("Phone Number (e.g. +1 (555) 012-3456)", text: $viewModel.phoneSMSNumber)
                    .accessibilityLabel("Phone number")

                if viewModel.phoneActionMode == .sms {
                    QRTemplateMultilineField(
                        label: "Message (Optional)",
                        text: $viewModel.phoneSMSMessage,
                        minHeight: 110,
                        maxHeight: .infinity,
                        accessibilityLabel: "SMS message"
                    )
                } else if let sanitized = sanitizedPreviewNumber {
                    Text("Normalized dial target: \(sanitized)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .textFieldStyle(.roundedBorder)
            .frame(
                maxWidth: .infinity,
                maxHeight: viewModel.phoneActionMode == .sms ? .infinity : nil,
                alignment: .top
            )
        }
    }
}

// MARK: - D. Event (`VCALENDAR` / `VEVENT` — RFC 5545)

struct QREventTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var subtleSurfaceBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.04)
    }

    private var subtleSurfaceBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.18) : Color.white.opacity(0.10)
    }

    @State private var activeDateField: QREventDateField?

    private var summaryRowBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
    }

    private func formattedSummary(for date: Date) -> String {
        date.formatted(date: .abbreviated, time: viewModel.eventIsAllDay ? .omitted : .shortened)
    }

    /// Clickable Start/End summary row that opens the spacious Date & Time picker sheet.
    private func dateSummaryRow(title: String, field: QREventDateField, date: Date) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .leading)

            Button {
                activeDateField = field
            } label: {
                HStack(spacing: 6) {
                    Text(formattedSummary(for: date))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 4)

                    Image(systemName: "calendar")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(summaryRowBorder, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(field == .start ? "Event start date and time" : "Event end date and time")
            .accessibilityValue(formattedSummary(for: date))
            .accessibilityHint("Opens the date and time picker")
        }
    }

    @ViewBuilder
    private func datePickerSheet(for field: QREventDateField) -> some View {
        switch field {
        case .start:
            QREventDateTimePickerSheet(
                field: .start,
                initialDate: viewModel.eventStartDate,
                isAllDay: viewModel.eventIsAllDay,
                minimumDate: nil
            ) { newDate in
                viewModel.eventStartDate = newDate
            }
        case .end:
            QREventDateTimePickerSheet(
                field: .end,
                initialDate: viewModel.eventEndDate,
                isAllDay: viewModel.eventIsAllDay,
                minimumDate: viewModel.eventStartDate
            ) { newDate in
                // The view model clamps `End` to `>= Start`.
                viewModel.eventEndDate = newDate
            }
        }
    }

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            expandsFormContent: true,
            compatibilityText: "iOS & Android Camera Ready • Adds event to Calendar",
            compatibilitySymbol: "camera.viewfinder",
            clearAccessibilityLabel: "Clear event fields",
            canClear: viewModel.hasEventFormInput,
            onClear: { viewModel.clearEventFields() }
        ) {
            VStack(alignment: .leading, spacing: 9) {
                TextField("Event Title", text: $viewModel.eventTitle)
                    .accessibilityLabel("Event title")

                TextField("Location (Optional)", text: $viewModel.eventLocation)
                    .accessibilityLabel("Event location")

                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $viewModel.eventIsAllDay) {
                        Text("All-Day Event")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel("All-day event")

                    dateSummaryRow(title: "Start", field: .start, date: viewModel.eventStartDate)

                    dateSummaryRow(title: "End", field: .end, date: viewModel.eventEndDate)
                }
                .padding(10)
                .background(subtleSurfaceBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(subtleSurfaceBorder, lineWidth: 1)
                )

                QRTemplateMultilineField(
                    label: "Description (Optional)",
                    text: $viewModel.eventDescription,
                    minHeight: 110,
                    maxHeight: .infinity,
                    accessibilityLabel: "Event description"
                )
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .sheet(item: $activeDateField) { field in
            datePickerSheet(for: field)
        }
    }
}

// MARK: - E. Location (Smart Cross-Platform Map QR)

struct QRLocationTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            expandsFormContent: true,
            compatibilityText: viewModel.locationFormat.compatibilitySummary,
            compatibilitySymbol: viewModel.locationFormat.compatibilitySymbol,
            clearAccessibilityLabel: "Clear location fields",
            canClear: viewModel.hasLocationFormInput,
            onClear: { viewModel.clearLocationFields() }
        ) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Latitude (-90 to 90)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)

                        TextField("23.8103", text: $viewModel.locationLatitude)
                            .accessibilityLabel("Location latitude")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Longitude (-180 to 180)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)

                        TextField("90.4125", text: $viewModel.locationLongitude)
                            .accessibilityLabel("Location longitude")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let validationMessage = viewModel.locationCoordinateValidationMessage {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.orange)

                        Text(validationMessage)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Coordinate validation warning: \(validationMessage)")
                }

                TextField("Place Label (Optional)", text: $viewModel.locationLabel)
                    .accessibilityLabel("Location place label")

                Picker("Format", selection: $viewModel.locationFormat) {
                    ForEach(QRLocationFormat.allCases) { format in
                        Text(format.label).tag(format)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Location QR format")

                // Interactive map (online) / calm placeholder (offline) filling the
                // remaining height above the Compatibility Info Strip.
                QRLocationMapPreview(viewModel: viewModel)
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
// MARK: - F. WhatsApp (`https://wa.me/...`)

struct QRWhatsAppTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            expandsFormContent: true,
            compatibilityText: "iOS & Android Camera Ready • Opens WhatsApp chat",
            compatibilitySymbol: "camera.viewfinder",
            clearAccessibilityLabel: "Clear WhatsApp fields",
            canClear: viewModel.hasWhatsAppFormInput,
            onClear: { viewModel.clearWhatsAppFields() }
        ) {
            VStack(alignment: .leading, spacing: 9) {
                TextField(
                    "Phone Number with country code (e.g. +1 (555) 012-3456)",
                    text: $viewModel.whatsappPhoneNumber
                )
                .accessibilityLabel("WhatsApp phone number")

                QRTemplateMultilineField(
                    label: "Message (Optional)",
                    text: $viewModel.whatsappMessage,
                    minHeight: 110,
                    maxHeight: .infinity,
                    accessibilityLabel: "WhatsApp message"
                )
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

// MARK: - G. Social Profile (9 Offline Platforms)

struct QRSocialTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var subtleSurfaceBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.04)
    }

    private var subtleSurfaceBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.18) : Color.white.opacity(0.10)
    }

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            expandsFormContent: false,
            compatibilityText: viewModel.socialPlatform.compatibilitySummary,
            compatibilitySymbol: "camera.viewfinder",
            clearAccessibilityLabel: "Clear social profile fields",
            canClear: viewModel.hasSocialFormInput,
            onClear: { viewModel.clearSocialFields() }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Platform", selection: $viewModel.socialPlatform) {
                    ForEach(QRSocialPlatform.allCases) { platform in
                        Text(platform.label).tag(platform)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Social platform")

                VStack(alignment: .leading, spacing: 4) {
                    Text("Username / Handle")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField(
                        viewModel.socialPlatform.handlePlaceholder,
                        text: $viewModel.socialHandle
                    )
                    .accessibilityLabel("\(viewModel.socialPlatform.label) username or handle")
                }

                if !viewModel.encodedSocialPayload.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Generated Link")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Text(viewModel.encodedSocialPayload)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(subtleSurfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(subtleSurfaceBorder, lineWidth: 1)
                    )
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Generated link: \(viewModel.encodedSocialPayload)")
                }
            }
            .textFieldStyle(.roundedBorder)
        }
    }
}

