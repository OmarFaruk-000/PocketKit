//
//  QRCodeStudioView+TemplateForms.swift
//  PocketKit
//
//  Modular full-height form views for the Email, SMS, Phone, Event, and Location
//  QR Code Studio templates, matching the exact Bento layout, scroll safety,
//  Light/Dark contrast polish, and bottom Compatibility Info Strip of Wi-Fi & Contact.
//

import SwiftUI
import AppKit

// MARK: - Shared Full-Height Template Card Scaffold

private struct QRTemplateCardScaffold<FormContent: View>: View {
    let fillsAvailableHeight: Bool
    /// When `true`, the form content is stretched to at least the visible scroll
    /// height so a flexible child (multi-line editor / map) can fill the space down
    /// to the Compatibility Info Strip; content still scrolls safely when taller.
    var expandsFormContent: Bool = false
    /// When `false`, the form fills the available height directly without a nested
    /// `GeometryReader` + `ScrollView` wrapper so embedded `MapKit` views resize
    /// synchronously during full-screen zoom/unzoom transitions.
    var scrollsContent: Bool = true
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
            VStack(alignment: .leading, spacing: 12) {
                if !scrollsContent {
                    formContent()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else if expandsFormContent {
                    GeometryReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            formContent()
                                .padding(.horizontal, 16)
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
                            .padding(.horizontal, 16)
                            .padding(.vertical, 3)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }

                VStack(alignment: .leading, spacing: 10) {
                    compatibilityStrip
                    footerRow
                }
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                formContent()
                compatibilityStrip
                footerRow
            }
            .padding(.horizontal, 16)
        }
    }

    private var compatibilityStrip: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: compatibilitySymbol)
                .font(PocketTypography.meta)
                .foregroundStyle(.secondary)
                .frame(width: 15, alignment: .center)

            Text(compatibilityText)
                .font(PocketTypography.helper)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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
                .font(PocketTypography.controlMedium)
                .fixedSize(horizontal: true, vertical: false)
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
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(PocketTypography.fieldLabel)
                .foregroundStyle(.secondary)

            TextEditor(text: $text)
                .font(PocketTypography.control)
                .textFieldStyle(.plain)
                .frame(minHeight: minHeight, maxHeight: maxHeight)
                .padding(8)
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
            VStack(alignment: .leading, spacing: 11) {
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
            .font(PocketTypography.control)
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
            VStack(alignment: .leading, spacing: 11) {
                LiquidGlassSegmentedControl(
                    selection: $viewModel.phoneActionMode,
                    items: QRPhoneActionMode.allCases,
                    controlSize: .regular,
                    label: { $0.label }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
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
                        .font(PocketTypography.monoMeta)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .font(PocketTypography.control)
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
                .font(PocketTypography.fieldLabel)
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .leading)

            Button {
                activeDateField = field
            } label: {
                HStack(spacing: 6) {
                    Text(formattedSummary(for: date))
                        .font(PocketTypography.control)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)

                    Spacer(minLength: 4)

                    Image(systemName: "calendar")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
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
            VStack(alignment: .leading, spacing: 11) {
                TextField("Event Title", text: $viewModel.eventTitle)
                    .accessibilityLabel("Event title")

                TextField("Location (Optional)", text: $viewModel.eventLocation)
                    .accessibilityLabel("Event location")

                VStack(alignment: .leading, spacing: 9) {
                    Toggle(isOn: $viewModel.eventIsAllDay) {
                        Text("All-Day Event")
                            .font(PocketTypography.control)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel("All-day event")

                    dateSummaryRow(title: "Start", field: .start, date: viewModel.eventStartDate)

                    dateSummaryRow(title: "End", field: .end, date: viewModel.eventEndDate)
                }
                .padding(12)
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
            .font(PocketTypography.control)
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
            scrollsContent: false,
            compatibilityText: viewModel.locationFormat.compatibilitySummary,
            compatibilitySymbol: viewModel.locationFormat.compatibilitySymbol,
            clearAccessibilityLabel: "Clear location fields",
            canClear: viewModel.hasLocationFormInput,
            onClear: { viewModel.clearLocationFields() }
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Latitude (-90 to 90)")
                            .font(PocketTypography.fieldLabel)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)

                        TextField("23.8103", text: $viewModel.locationLatitude)
                            .accessibilityLabel("Location latitude")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Longitude (-180 to 180)")
                            .font(PocketTypography.fieldLabel)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)

                        TextField("90.4125", text: $viewModel.locationLongitude)
                            .accessibilityLabel("Location longitude")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let validationMessage = viewModel.locationCoordinateValidationMessage {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(PocketTypography.meta)
                            .foregroundStyle(.orange)

                        Text(validationMessage)
                            .font(PocketTypography.helper)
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
            .font(PocketTypography.control)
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
            VStack(alignment: .leading, spacing: 11) {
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
            .font(PocketTypography.control)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

// MARK: - G. Social Profile (9 Offline Platforms)

struct QRSocialTemplateFormView: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    private enum QuickBrandKitAction: Equatable {
        case brandColor
        case centerLogo
        case quickCaption
    }

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isHandleFieldFocused: Bool
    @State private var didCopyLink: Bool = false
    @State private var copyFeedbackTask: Task<Void, Never>?
    @State private var appliedKitAction: QuickBrandKitAction?
    @State private var kitFeedbackTask: Task<Void, Never>?

    private var validGeneratedSocialURL: URL? {
        let payload = viewModel.encodedSocialPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty,
              let url = URL(string: payload),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private let gridColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 9),
        count: 3
    )

    private var subtleSurfaceBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.04)
    }

    private var subtleSurfaceBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.18) : Color.white.opacity(0.10)
    }

    private var fieldBorderColor: Color {
        if isHandleFieldFocused {
            return Color.accentColor
        }
        return colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
    }

    private var prefixChipBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.065)
    }

    private func uiBrandAccentColor(for platform: QRSocialPlatform) -> Color {
        if platform.isDarkBrandAccent {
            return colorScheme == .light
                ? platform.brandForegroundColor
                : Color.white.opacity(0.92)
        }
        if colorScheme == .dark {
            switch platform {
            case .linkedin:
                return Color(red: 0x3B / 255.0, green: 0x93 / 255.0, blue: 0xE8 / 255.0)
            case .instagram:
                return Color(red: 0xE0 / 255.0, green: 0x55 / 255.0, blue: 0xA2 / 255.0)
            case .reddit:
                return Color(red: 0xFF / 255.0, green: 0x5A / 255.0, blue: 0x26 / 255.0)
            case .youtube:
                return Color(red: 0xFF / 255.0, green: 0x3B / 255.0, blue: 0x30 / 255.0)
            case .facebook:
                return Color(red: 0x45 / 255.0, green: 0x99 / 255.0, blue: 0xFF / 255.0)
            case .telegram:
                return Color(red: 0x29 / 255.0, green: 0xA9 / 255.0, blue: 0xEB / 255.0)
            case .github, .x, .threads:
                return Color.white.opacity(0.92)
            }
        }
        return platform.brandForegroundColor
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
            VStack(alignment: .leading, spacing: 14) {
                // A. 3×3 Offline Vector Brand Logo Grid
                LazyVGrid(columns: gridColumns, spacing: 9) {
                    ForEach(QRSocialPlatform.allCases) { platform in
                        SocialPlatformGridTile(
                            platform: platform,
                            isSelected: viewModel.socialPlatform == platform,
                            accentColor: uiBrandAccentColor(for: platform)
                        ) {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.socialPlatform = platform
                            }
                        }
                    }
                }

                // B. Smart Prefixed Handle Field + 1-Click Paste
                VStack(alignment: .leading, spacing: 6) {
                    Text("Username / Handle")
                        .font(PocketTypography.fieldLabel)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        HStack(spacing: 0) {
                            Text(viewModel.socialPlatform.urlDisplayPrefix)
                                .font(PocketTypography.monoMeta)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.head)
                                .minimumScaleFactor(0.85)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 7)
                                .background(prefixChipBackground)

                            Rectangle()
                                .fill(subtleSurfaceBorder)
                                .frame(width: 1)
                                .padding(.vertical, 4)

                            TextField(
                                viewModel.socialPlatform.inlineHandlePlaceholder,
                                text: $viewModel.socialHandle
                            )
                            .textFieldStyle(.plain)
                            .font(PocketTypography.control)
                            .focused($isHandleFieldFocused)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("\(viewModel.socialPlatform.label) username or handle")
                        }
                        .background(Color(nsColor: .textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    fieldBorderColor,
                                    lineWidth: isHandleFieldFocused ? 1.5 : 1
                                )
                        )

                        Button {
                            pasteHandleFromClipboard()
                        } label: {
                            Label("Paste", systemImage: "doc.on.clipboard")
                                .labelStyle(.titleAndIcon)
                                .font(PocketTypography.controlMedium)
                        }
                        .controlSize(.regular)
                        .fixedSize(horizontal: true, vertical: false)
                        .help("Paste handle or profile URL from clipboard")
                        .accessibilityLabel("Paste handle or profile URL from clipboard")
                    }
                }

                // C. Polished Generated Link Preview Card + Copy Link & Open
                if !viewModel.encodedSocialPayload.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ViewThatFits(in: .horizontal) {
                            generatedLinkHeaderRow(compact: false)
                            generatedLinkHeaderRow(compact: true)
                        }

                        Text(viewModel.encodedSocialPayload)
                            .font(PocketTypography.monoMeta)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(subtleSurfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(subtleSurfaceBorder, lineWidth: 1)
                    )
                }

                // D. Compact Offline Quick Brand Kit Panel (3 Undoable 1-Click Actions)
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Quick Brand Kit")
                            .font(PocketTypography.sectionTitle)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text("One-click styling for \(viewModel.socialPlatform.shortName) — Undo anytime with ⌘Z")
                            .font(PocketTypography.helper)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 8) {
                        QuickBrandKitActionButton(
                            title: "Brand Color",
                            isRecentlyApplied: appliedKitAction == .brandColor,
                            helpText: "Apply scan-safe \(viewModel.socialPlatform.shortName) brand color to the QR code (⌘Z to undo)",
                            accessibilityLabel: "Apply \(viewModel.socialPlatform.shortName) brand color"
                        ) {
                            viewModel.applySocialBrandColor()
                            triggerKitFeedback(.brandColor)
                        } icon: {
                            Circle()
                                .fill(viewModel.socialPlatform.brandForegroundColor)
                                .frame(width: 14, height: 14)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            colorScheme == .light
                                                ? Color.black.opacity(0.22)
                                                : Color.white.opacity(0.45),
                                            lineWidth: 1
                                        )
                                )
                        }

                        QuickBrandKitActionButton(
                            title: "Center Logo",
                            isRecentlyApplied: appliedKitAction == .centerLogo,
                            helpText: "Place \(viewModel.socialPlatform.shortName) vector brand badge in the QR center with High error correction (⌘Z to undo)",
                            accessibilityLabel: "Use \(viewModel.socialPlatform.shortName) brand logo in center"
                        ) {
                            applyBrandCenterLogo()
                        } icon: {
                            SocialBrandIcon(
                                platform: viewModel.socialPlatform,
                                color: uiBrandAccentColor(for: viewModel.socialPlatform)
                            )
                            .frame(width: 16, height: 16)
                        }

                        QuickBrandKitActionButton(
                            title: "Quick Caption",
                            isRecentlyApplied: appliedKitAction == .quickCaption,
                            helpText: "Set bottom caption to \"\(viewModel.suggestedSocialCaption)\" (⌘Z to undo)",
                            accessibilityLabel: "Apply quick caption \(viewModel.suggestedSocialCaption)"
                        ) {
                            viewModel.applySocialQuickCaption()
                            triggerKitFeedback(.quickCaption)
                        } icon: {
                            Image(systemName: "text.below.photo")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(uiBrandAccentColor(for: viewModel.socialPlatform))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(subtleSurfaceBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(subtleSurfaceBorder, lineWidth: 1)
                )
            }
            .padding(.bottom, 4)
        }
        .onChange(of: viewModel.encodedSocialPayload) { _, _ in
            resetCopyConfirmation()
        }
        .onChange(of: viewModel.socialPlatform) { _, _ in
            resetKitFeedback()
        }
        .onDisappear {
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
            kitFeedbackTask?.cancel()
            kitFeedbackTask = nil
        }
    }

    private func generatedLinkHeaderRow(compact: Bool) -> some View {
        HStack(alignment: .center, spacing: 6) {
            SocialBrandIcon(
                platform: viewModel.socialPlatform,
                color: uiBrandAccentColor(for: viewModel.socialPlatform)
            )
            .frame(width: 15, height: 15)

            Text("Generated Link")
                .font(compact ? PocketTypography.meta : PocketTypography.fieldLabel)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button {
                    copyGeneratedLink()
                } label: {
                    Label(
                        didCopyLink ? "Copied" : "Copy Link",
                        systemImage: didCopyLink ? "checkmark" : "doc.on.doc"
                    )
                    .labelStyle(.titleAndIcon)
                    .font(compact ? PocketTypography.meta : PocketTypography.fieldLabel)
                    .foregroundStyle(didCopyLink ? Color.green : Color.primary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Copy generated \(viewModel.socialPlatform.shortName) link")

                if let url = validGeneratedSocialURL {
                    Button {
                        _ = NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open", systemImage: "arrow.up.right.square")
                            .labelStyle(.titleAndIcon)
                            .font(compact ? PocketTypography.meta : PocketTypography.fieldLabel)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Open generated \(viewModel.socialPlatform.shortName) link in your browser to verify")
                    .accessibilityLabel("Open generated \(viewModel.socialPlatform.shortName) link in browser")
                }
            }
        }
    }

    @MainActor
    private func applyBrandCenterLogo() {
        let platform = viewModel.socialPlatform
        let renderer = ImageRenderer(content: SocialBrandCenterBadge(platform: platform))
        renderer.proposedSize = ProposedViewSize(width: 256, height: 256)
        renderer.scale = 1.0
        guard let cgImage = renderer.cgImage else { return }
        let badgeImage = NSImage(cgImage: cgImage, size: NSSize(width: 256, height: 256))
        viewModel.applySocialCenterLogo(badgeImage)
        triggerKitFeedback(.centerLogo)
    }

    private func triggerKitFeedback(_ action: QuickBrandKitAction) {
        kitFeedbackTask?.cancel()
        withAnimation(.easeInOut(duration: 0.15)) {
            appliedKitAction = action
        }
        kitFeedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                appliedKitAction = nil
            }
            kitFeedbackTask = nil
        }
    }

    private func resetKitFeedback() {
        kitFeedbackTask?.cancel()
        kitFeedbackTask = nil
        if appliedKitAction != nil {
            appliedKitAction = nil
        }
    }

    private func pasteHandleFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string) else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        viewModel.socialHandle = trimmed
    }

    private func copyGeneratedLink() {
        let payload = viewModel.encodedSocialPayload
        guard !payload.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(payload, forType: .string)

        copyFeedbackTask?.cancel()
        withAnimation(.easeInOut(duration: 0.15)) {
            didCopyLink = true
        }
        copyFeedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                didCopyLink = false
            }
            copyFeedbackTask = nil
        }
    }

    private func resetCopyConfirmation() {
        copyFeedbackTask?.cancel()
        copyFeedbackTask = nil
        if didCopyLink {
            didCopyLink = false
        }
    }
}

// MARK: - Private Quick Brand Kit Tile, Center Badge & 100%-Offline Vector Brand Marks

private struct QuickBrandKitActionButton<Icon: View>: View {
    let title: String
    let isRecentlyApplied: Bool
    let helpText: String
    let accessibilityLabel: String
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false

    private var buttonBackground: Color {
        if isHovered {
            return colorScheme == .light ? Color.black.opacity(0.06) : Color.white.opacity(0.10)
        }
        return colorScheme == .light
            ? Color(nsColor: .controlBackgroundColor)
            : Color.white.opacity(0.055)
    }

    private var buttonBorder: Color {
        if isRecentlyApplied {
            return Color.green.opacity(colorScheme == .light ? 0.65 : 0.75)
        }
        if isHovered {
            return colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.24)
        }
        return colorScheme == .light ? Color.black.opacity(0.16) : Color.white.opacity(0.12)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    if isRecentlyApplied {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.green)
                    } else {
                        icon()
                    }
                }
                .frame(width: 17, height: 17)

                Text(title)
                    .font(PocketTypography.controlMedium)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(buttonBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(buttonBorder, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(helpText)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// High-resolution `256 × 256` scan-safe white & brand-color vector badge rendered offline
/// via `ImageRenderer` for `QRCodeViewModel`'s Center Logo slot.
private struct SocialBrandCenterBadge: View {
    let platform: QRSocialPlatform

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 56, style: .continuous)
                .fill(Color.white)

            RoundedRectangle(cornerRadius: 56, style: .continuous)
                .strokeBorder(platform.brandForegroundColor.opacity(0.18), lineWidth: 6)

            SocialBrandIcon(
                platform: platform,
                color: platform.brandForegroundColor
            )
            .frame(width: 172, height: 172)
        }
        .frame(width: 256, height: 256)
    }
}

private struct SocialPlatformGridTile: View {
    let platform: QRSocialPlatform
    let isSelected: Bool
    let accentColor: Color
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false

    private var tileBackground: Color {
        if isSelected {
            return accentColor.opacity(colorScheme == .light ? 0.11 : 0.18)
        }
        if isHovered {
            return colorScheme == .light ? Color.black.opacity(0.055) : Color.white.opacity(0.08)
        }
        return colorScheme == .light ? Color.black.opacity(0.025) : Color.white.opacity(0.035)
    }

    private var tileBorder: Color {
        if isSelected {
            return accentColor
        }
        if isHovered {
            return colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.24)
        }
        return colorScheme == .light ? Color.black.opacity(0.16) : Color.white.opacity(0.12)
    }

    private var iconColor: Color {
        if isSelected || isHovered {
            return accentColor
        }
        return accentColor.opacity(colorScheme == .light ? 0.88 : 0.85)
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 6) {
                SocialBrandIcon(platform: platform, color: iconColor)
                    .frame(width: 21, height: 21)

                Text(platform.shortName)
                    .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.controlMedium)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tileBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(tileBorder, lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel(platform.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 100%-offline pure SwiftUI vector brand marks rendered on a normalized `24 × 24` grid.
private struct SocialBrandIcon: View {
    let platform: QRSocialPlatform
    let color: Color

    var body: some View {
        let platform = self.platform
        let color = self.color

        Canvas { context, size in
            let scale = min(size.width, size.height) / 24.0
            let ox = (size.width - 24.0 * scale) * 0.5
            let oy = (size.height - 24.0 * scale) * 0.5

            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * scale, y: oy + y * scale)
            }

            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: ox + x * scale, y: oy + y * scale, width: w * scale, height: h * scale)
            }

            // Isolate `.destinationOut` cutouts inside a dedicated transparency layer so
            // offscreen `ImageRenderer` badges never punch through the white badge behind it.
            context.drawLayer { layerContext in
                Self.drawPlatform(
                    platform,
                    color: color,
                    in: &layerContext,
                    scale: scale,
                    pt: pt,
                    rect: rect
                )
            }
        }
        .accessibilityHidden(true)
    }

    nonisolated private static func drawPlatform(
        _ platform: QRSocialPlatform,
        color: Color,
        in context: inout GraphicsContext,
        scale: CGFloat,
        pt: (CGFloat, CGFloat) -> CGPoint,
        rect: (CGFloat, CGFloat, CGFloat, CGFloat) -> CGRect
    ) {
            switch platform {
            case .linkedin:
                let badge = Path(roundedRect: rect(2, 2, 20, 20), cornerRadius: 4.0 * scale)
                context.fill(badge, with: .color(color))

                context.blendMode = .destinationOut
                let iDot = Path(ellipseIn: rect(5.25, 5.25, 3.0, 3.0))
                let iStem = Path(rect(5.45, 9.9, 2.6, 8.3))
                var nPath = Path()
                nPath.move(to: pt(10.1, 18.2))
                nPath.addLine(to: pt(10.1, 9.9))
                nPath.addLine(to: pt(12.6, 9.9))
                nPath.addLine(to: pt(12.6, 11.15))
                nPath.addCurve(
                    to: pt(15.65, 9.65),
                    control1: pt(13.15, 10.2),
                    control2: pt(14.25, 9.65)
                )
                nPath.addCurve(
                    to: pt(18.65, 13.45),
                    control1: pt(17.7, 9.65),
                    control2: pt(18.65, 10.95)
                )
                nPath.addLine(to: pt(18.65, 18.2))
                nPath.addLine(to: pt(16.05, 18.2))
                nPath.addLine(to: pt(16.05, 13.9))
                nPath.addCurve(
                    to: pt(14.4, 11.95),
                    control1: pt(16.05, 12.65),
                    control2: pt(15.45, 11.95)
                )
                nPath.addCurve(
                    to: pt(12.7, 13.95),
                    control1: pt(13.2, 11.95),
                    control2: pt(12.7, 12.75)
                )
                nPath.addLine(to: pt(12.7, 18.2))
                nPath.closeSubpath()

                context.fill(iDot, with: .color(.black))
                context.fill(iStem, with: .color(.black))
                context.fill(nPath, with: .color(.black))

            case .github:
                // Classic circular GitHub Invertocat silhouette as a single closed vector contour.
                var path = Path()
                let startDeg: CGFloat = 108.5
                let endDeg: CGFloat = 431.5
                let steps = 36
                for step in 0...steps {
                    let deg = startDeg + (endDeg - startDeg) * (CGFloat(step) / CGFloat(steps))
                    let rad = deg * .pi / 180.0
                    let p = pt(12.0 + 10.0 * cos(rad), 12.0 + 10.0 * sin(rad))
                    if step == 0 {
                        path.move(to: p)
                    } else {
                        path.addLine(to: p)
                    }
                }
                // Right leg -> right cheek -> right ear -> crown -> left ear -> left cheek -> tail -> left leg
                path.addLine(to: pt(14.85, 19.3))
                path.addCurve(to: pt(14.15, 16.25), control1: pt(14.95, 17.8), control2: pt(14.85, 16.9))
                path.addCurve(to: pt(18.1, 12.0), control1: pt(17.15, 15.9), control2: pt(18.1, 14.2))
                path.addCurve(to: pt(17.3, 9.45), control1: pt(18.1, 10.95), control2: pt(17.8, 10.05))
                path.addCurve(to: pt(17.15, 6.75), control1: pt(17.55, 8.5), control2: pt(17.55, 7.5))
                path.addCurve(to: pt(14.6, 7.75), control1: pt(16.1, 6.85), control2: pt(15.25, 7.3))
                path.addCurve(to: pt(9.4, 7.75), control1: pt(13.0, 7.3), control2: pt(11.0, 7.3))
                path.addCurve(to: pt(6.85, 6.75), control1: pt(8.75, 7.3), control2: pt(7.9, 6.85))
                path.addCurve(to: pt(6.7, 9.45), control1: pt(6.45, 7.5), control2: pt(6.45, 8.5))
                path.addCurve(to: pt(5.9, 12.0), control1: pt(6.2, 10.05), control2: pt(5.9, 10.95))
                path.addCurve(to: pt(9.85, 16.25), control1: pt(5.9, 14.2), control2: pt(6.85, 15.9))
                path.addCurve(to: pt(9.18, 17.95), control1: pt(9.35, 16.7), control2: pt(9.18, 17.25))
                path.addCurve(to: pt(6.0, 17.85), control1: pt(8.05, 18.45), control2: pt(6.7, 18.4))
                path.addCurve(to: pt(4.35, 17.05), control1: pt(5.55, 17.2), control2: pt(4.9, 16.95))
                path.addCurve(to: pt(5.3, 18.35), control1: pt(4.1, 17.45), control2: pt(4.8, 17.75))
                path.addCurve(to: pt(9.15, 19.3), control1: pt(5.95, 19.55), control2: pt(7.6, 19.75))
                path.closeSubpath()

                context.fill(path, with: .color(color))

            case .instagram:
                let strokeStyle = StrokeStyle(lineWidth: 2.05 * scale, lineCap: .round, lineJoin: .round)
                let frame = Path(roundedRect: rect(3, 3, 18, 18), cornerRadius: 5.0 * scale)
                let lens = Path(ellipseIn: rect(7.9, 7.9, 8.2, 8.2))
                let flash = Path(ellipseIn: rect(15.85, 5.75, 2.4, 2.4))
                context.stroke(frame, with: .color(color), style: strokeStyle)
                context.stroke(lens, with: .color(color), style: strokeStyle)
                context.fill(flash, with: .color(color))

            case .x:
                var mainRibbon = Path()
                mainRibbon.move(to: pt(3.1, 3.0))
                mainRibbon.addLine(to: pt(8.3, 3.0))
                mainRibbon.addLine(to: pt(20.9, 21.0))
                mainRibbon.addLine(to: pt(15.7, 21.0))
                mainRibbon.closeSubpath()

                var topBar = Path()
                topBar.move(to: pt(19.9, 3.0))
                topBar.addLine(to: pt(17.5, 3.0))
                topBar.addLine(to: pt(12.25, 9.15))
                topBar.addLine(to: pt(13.45, 10.65))
                topBar.closeSubpath()

                var bottomBar = Path()
                bottomBar.move(to: pt(10.55, 13.35))
                bottomBar.addLine(to: pt(11.75, 14.85))
                bottomBar.addLine(to: pt(6.5, 21.0))
                bottomBar.addLine(to: pt(4.1, 21.0))
                bottomBar.closeSubpath()

                context.fill(mainRibbon, with: .color(color))
                context.fill(topBar, with: .color(color))
                context.fill(bottomBar, with: .color(color))

                context.blendMode = .destinationOut
                var cutout = Path()
                cutout.move(to: pt(5.8, 4.75))
                cutout.addLine(to: pt(7.35, 4.75))
                cutout.addLine(to: pt(18.2, 19.25))
                cutout.addLine(to: pt(16.65, 19.25))
                cutout.closeSubpath()
                context.fill(cutout, with: .color(.black))

            case .threads:
                var spiral = Path()
                spiral.move(to: pt(17.8, 8.2))
                spiral.addCurve(to: pt(12.0, 3.2), control1: pt(16.5, 4.8), control2: pt(14.5, 3.2))
                spiral.addCurve(to: pt(4.5, 12.0), control1: pt(7.3, 3.2), control2: pt(4.5, 6.9))
                spiral.addCurve(to: pt(12.0, 20.8), control1: pt(4.5, 17.2), control2: pt(7.4, 20.8))
                spiral.addCurve(to: pt(18.6, 15.8), control1: pt(15.6, 20.8), control2: pt(17.9, 18.8))
                spiral.addCurve(to: pt(18.8, 12.4), control1: pt(19.1, 14.5), control2: pt(19.2, 13.3))
                spiral.addCurve(to: pt(12.4, 10.6), control1: pt(17.7, 11.1), control2: pt(15.2, 10.4))
                spiral.addCurve(to: pt(8.8, 13.7), control1: pt(9.8, 10.8), control2: pt(8.6, 12.1))
                spiral.addCurve(to: pt(12.2, 15.8), control1: pt(9.0, 15.1), control2: pt(10.5, 15.9))
                spiral.addCurve(to: pt(15.3, 12.9), control1: pt(14.2, 15.7), control2: pt(15.3, 14.5))
                spiral.addCurve(to: pt(14.8, 8.7), control1: pt(15.3, 11.1), control2: pt(15.3, 9.6))
                spiral.addCurve(to: pt(10.2, 7.9), control1: pt(14.0, 7.7), control2: pt(11.9, 7.5))

                context.stroke(
                    spiral,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 2.0 * scale, lineCap: .round, lineJoin: .round)
                )

            case .reddit:
                var antenna = Path()
                antenna.move(to: pt(12.0, 9.4))
                antenna.addLine(to: pt(13.6, 4.4))
                antenna.addLine(to: pt(17.2, 5.1))
                context.stroke(
                    antenna,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 1.55 * scale, lineCap: .round, lineJoin: .round)
                )
                context.fill(Path(ellipseIn: rect(16.9, 3.7, 2.9, 2.9)), with: .color(color))
                context.fill(Path(ellipseIn: rect(2.4, 10.9, 4.0, 4.0)), with: .color(color))
                context.fill(Path(ellipseIn: rect(17.6, 10.9, 4.0, 4.0)), with: .color(color))
                context.fill(Path(ellipseIn: rect(4.5, 9.2, 15.0, 10.8)), with: .color(color))

                context.blendMode = .destinationOut
                context.fill(Path(ellipseIn: rect(7.8, 12.6, 2.5, 2.5)), with: .color(.black))
                context.fill(Path(ellipseIn: rect(13.7, 12.6, 2.5, 2.5)), with: .color(.black))

                var smile = Path()
                smile.move(to: pt(8.9, 16.55))
                smile.addQuadCurve(to: pt(15.1, 16.55), control: pt(12.0, 18.65))
                context.stroke(
                    smile,
                    with: .color(.black),
                    style: StrokeStyle(lineWidth: 1.35 * scale, lineCap: .round)
                )

            case .youtube:
                let pill = Path(roundedRect: rect(2.0, 5.0, 20.0, 14.0), cornerRadius: 4.3 * scale)
                context.fill(pill, with: .color(color))

                context.blendMode = .destinationOut
                var play = Path()
                play.move(to: pt(9.8, 8.75))
                play.addLine(to: pt(16.3, 12.0))
                play.addLine(to: pt(9.8, 15.25))
                play.closeSubpath()
                context.fill(play, with: .color(.black))

            case .facebook:
                let circle = Path(ellipseIn: rect(2.0, 2.0, 20.0, 20.0))
                context.fill(circle, with: .color(color))

                context.blendMode = .destinationOut
                var fPath = Path()
                fPath.move(to: pt(13.35, 22.3))
                fPath.addLine(to: pt(13.35, 14.35))
                fPath.addLine(to: pt(15.75, 14.35))
                fPath.addLine(to: pt(16.15, 11.7))
                fPath.addLine(to: pt(13.35, 11.7))
                fPath.addLine(to: pt(13.35, 10.05))
                fPath.addCurve(to: pt(14.85, 8.65), control1: pt(13.35, 9.15), control2: pt(13.85, 8.65))
                fPath.addLine(to: pt(16.25, 8.65))
                fPath.addLine(to: pt(16.25, 6.25))
                fPath.addLine(to: pt(14.3, 6.25))
                fPath.addCurve(to: pt(10.65, 9.75), control1: pt(11.9, 6.25), control2: pt(10.65, 7.65))
                fPath.addLine(to: pt(10.65, 11.7))
                fPath.addLine(to: pt(8.45, 11.7))
                fPath.addLine(to: pt(8.45, 14.35))
                fPath.addLine(to: pt(10.65, 14.35))
                fPath.addLine(to: pt(10.65, 22.3))
                fPath.closeSubpath()
                context.fill(fPath, with: .color(.black))

            case .telegram:
                var plane = Path()
                plane.move(to: pt(21.1, 4.3))
                plane.addLine(to: pt(17.85, 19.6))
                plane.addCurve(to: pt(16.55, 20.05), control1: pt(17.7, 20.3), control2: pt(17.1, 20.45))
                plane.addLine(to: pt(12.55, 17.0))
                plane.addLine(to: pt(10.45, 19.0))
                plane.addCurve(to: pt(9.5, 18.4), control1: pt(10.05, 19.35), control2: pt(9.5, 19.1))
                plane.addLine(to: pt(9.8, 14.3))
                plane.addLine(to: pt(2.9, 12.1))
                plane.addCurve(to: pt(2.95, 10.65), control1: pt(2.2, 11.85), control2: pt(2.25, 10.95))
                plane.addLine(to: pt(19.95, 3.7))
                plane.addCurve(to: pt(21.1, 4.3), control1: pt(20.6, 3.45), control2: pt(21.25, 3.7))
                plane.closeSubpath()
                context.fill(plane, with: .color(color))

                context.blendMode = .destinationOut
                var crease = Path()
                crease.move(to: pt(18.1, 6.95))
                crease.addLine(to: pt(9.75, 14.3))
                context.stroke(
                    crease,
                    with: .color(.black),
                    style: StrokeStyle(lineWidth: 1.05 * scale, lineCap: .round)
                )
            }
    }
}
