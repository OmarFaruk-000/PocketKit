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
                ScrollView(.vertical, showsIndicators: true) {
                    formContent()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 3)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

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
    }
}

// MARK: - A. Email (`mailto:` — RFC 6068)

struct QREmailTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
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
                    minHeight: 74,
                    maxHeight: 128,
                    accessibilityLabel: "Email body"
                )
            }
            .textFieldStyle(.roundedBorder)
        }
    }
}

// MARK: - B. SMS (`SMSTO:`)

struct QRSMSTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            compatibilityText: "iOS & Android Camera Ready • Pre-fills Messages app",
            compatibilitySymbol: "camera.viewfinder",
            clearAccessibilityLabel: "Clear SMS fields",
            canClear: viewModel.hasSMSFormInput,
            onClear: { viewModel.clearSMSFields() }
        ) {
            VStack(alignment: .leading, spacing: 9) {
                TextField("Phone Number (e.g. +8801712345678)", text: $viewModel.smsPhoneNumber)
                    .accessibilityLabel("SMS phone number")

                QRTemplateMultilineField(
                    label: "Message (Optional)",
                    text: $viewModel.smsMessage,
                    minHeight: 88,
                    maxHeight: 148,
                    accessibilityLabel: "SMS message"
                )
            }
            .textFieldStyle(.roundedBorder)
        }
    }
}

// MARK: - C. Phone (`tel:`)

struct QRPhoneTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    private var sanitizedPreviewNumber: String? {
        let trimmed = viewModel.phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let sanitized = QRCodeService.sanitizePhoneNumber(trimmed)
        guard !sanitized.isEmpty, sanitized != trimmed else { return nil }
        return sanitized
    }

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
            compatibilityText: "iOS & Android Camera Ready • Prompts to dial number",
            compatibilitySymbol: "camera.viewfinder",
            clearAccessibilityLabel: "Clear phone number",
            canClear: viewModel.hasPhoneFormInput,
            onClear: { viewModel.clearPhoneFields() }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Phone Number (e.g. +8801712345678)", text: $viewModel.phoneNumber)
                    .accessibilityLabel("Phone number")

                if let sanitized = sanitizedPreviewNumber {
                    Text("Normalized dial target: \(sanitized)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .textFieldStyle(.roundedBorder)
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

    private var datePickerComponents: DatePickerComponents {
        viewModel.eventIsAllDay ? [.date] : [.date, .hourAndMinute]
    }

    var body: some View {
        QRTemplateCardScaffold(
            fillsAvailableHeight: fillsAvailableHeight,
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

                    HStack(alignment: .center, spacing: 8) {
                        Text("Start")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .leading)

                        Spacer(minLength: 4)

                        DatePicker(
                            "Start",
                            selection: $viewModel.eventStartDate,
                            displayedComponents: datePickerComponents
                        )
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .controlSize(.small)
                        .accessibilityLabel("Event start date")
                    }

                    HStack(alignment: .center, spacing: 8) {
                        Text("End")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .leading)

                        Spacer(minLength: 4)

                        DatePicker(
                            "End",
                            selection: $viewModel.eventEndDate,
                            in: viewModel.eventStartDate...,
                            displayedComponents: datePickerComponents
                        )
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .controlSize(.small)
                        .accessibilityLabel("Event end date")
                    }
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
                    minHeight: 64,
                    maxHeight: 112,
                    accessibilityLabel: "Event description"
                )
            }
            .textFieldStyle(.roundedBorder)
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
            }
            .textFieldStyle(.roundedBorder)
        }
    }
}
