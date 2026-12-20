//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Focused Scene Menu Bar Command Target

/// Stable scene-level reference target published via `.focusedSceneValue` while
/// `QRCodeStudioView` is active. Keeping object identity (`===`) constant across
/// view updates prevents macOS `Edit` menu re-diffing and flickering while open.
@Observable
@MainActor
final class QRStudioCommandTarget: Equatable {
    var viewModel: QRCodeViewModel?

    nonisolated static func == (lhs: QRStudioCommandTarget, rhs: QRStudioCommandTarget) -> Bool {
        lhs === rhs
    }

    var canExportOrPrint: Bool {
        guard let viewModel else { return false }
        return viewModel.qrImage != nil && viewModel.isPayloadValid
    }

    var canResetVisualStyle: Bool {
        viewModel?.canResetVisualStyle ?? false
    }

    func savePNG() {
        guard let viewModel else { return }
        Task { @MainActor in
            let success = await viewModel.exportPNG()
            viewModel.postFeedback(
                success ? "Saved as PNG" : "Save cancelled or failed",
                isError: !success
            )
        }
    }

    func printQRCode() {
        viewModel?.printQRCode()
    }

    func copyQRImage() {
        guard let viewModel else { return }
        let success = viewModel.copyToClipboard()
        viewModel.postFeedback(
            success ? "Copied to clipboard" : "Failed to copy",
            isError: !success
        )
    }

    func pasteAndDecodeQRImage() {
        viewModel?.pasteAndDecodeQRImage()
    }

    func resetVisualStyle() {
        viewModel?.resetVisualStyle()
    }
}

private struct QRStudioCommandTargetKey: FocusedValueKey {
    typealias Value = QRStudioCommandTarget
}

extension FocusedValues {
    var qrStudioCommandTarget: QRStudioCommandTarget? {
        get { self[QRStudioCommandTargetKey.self] }
        set { self[QRStudioCommandTargetKey.self] = newValue }
    }
}

private struct QRStudioHostSizeKey: EnvironmentKey {
    static let defaultValue: CGSize? = nil
}

extension EnvironmentValues {
    var qrStudioHostSize: CGSize? {
        get { self[QRStudioHostSizeKey.self] }
        set { self[QRStudioHostSizeKey.self] = newValue }
    }
}

struct QRCodeStudioView: View {
    @Bindable var viewModel: QRCodeViewModel
    @State private var commandTarget = QRStudioCommandTarget()
    @State private var exportSize: CGFloat = 1024
    @State private var selectedInspectorTab: InspectorTab = .style
    @State var showFeedback: Bool = false
    @State var feedbackMessage: String = ""
    @State var feedbackIsError: Bool = false
    @State var feedbackDismissTask: Task<Void, Never>?

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.undoManager) private var undoManager

    enum InspectorTab: String, CaseIterable, Identifiable {
        case style = "Style"
        case center = "Center"
        case caption = "Caption"

        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geometry in
            let measuredSize: CGSize? = (geometry.size.width > 0 && geometry.size.height > 0)
                ? geometry.size
                : nil

            Group {
                // Keep the two-column Studio Workspace side-by-side down to 680pt
                // (so 960x600 with the sidebar expanded stays two-column).
                if geometry.size.width < 680 {
                    compactLayout(size: geometry.size)
                } else {
                    wideLayout(size: geometry.size)
                }
            }
            .environment(\.qrStudioHostSize, measuredSize)
        }
        .frame(minWidth: 680, minHeight: 540)
        .focusedSceneValue(\.qrStudioCommandTarget, commandTarget)
        .onAppear {
            exportSize = viewModel.outputDimension
            commandTarget.viewModel = viewModel
            viewModel.attachUndoManager(undoManager)
        }
        .onChange(of: undoManager) { _, newUndoManager in
            viewModel.attachUndoManager(newUndoManager)
        }
        .onDisappear {
            viewModel.detachUndoManager()
            commandTarget.viewModel = nil
            feedbackDismissTask?.cancel()
            feedbackDismissTask = nil
        }
    }

    // MARK: - Responsive Geometry Helpers

    /// Computes responsive left/right column widths targeting a 55% / 45% split
    /// across the inner usable width while clamping the right column to a safe
    /// non-truncating minimum width and preserving comfortable width for the
    /// left form workspace at 960×600 with the sidebar expanded.
    private func wideColumnWidths(
        for totalWidth: CGFloat,
        horizontalPadding: CGFloat,
        columnSpacing: CGFloat
    ) -> (left: CGFloat, right: CGFloat) {
        let usableWidth = max(0, totalWidth - horizontalPadding * 2 - columnSpacing)
        let minLeftWidth: CGFloat = 310
        let minRightWidth: CGFloat = 406
        let maxRightWidth = max(0, usableWidth - minLeftWidth)
        let rightWidth = min(max(usableWidth * 0.45, minRightWidth), maxRightWidth).rounded(.down)
        let leftWidth = max(0, usableWidth - rightWidth)
        return (left: leftWidth, right: rightWidth)
    }

    // MARK: - Wide Layout (2-Column Studio Workspace)

    private func wideLayout(size: CGSize) -> some View {
        let isCompactHeight = size.height < 680
        let isCompactSpacing = size.width < 840 || isCompactHeight
        let outerPadding: CGFloat = isCompactSpacing ? 14 : 20
        let columnSpacing: CGFloat = isCompactSpacing ? 14 : 16
        let columnWidths = wideColumnWidths(
            for: size.width,
            horizontalPadding: outerPadding,
            columnSpacing: columnSpacing
        )
        let innerHeight = max(0, size.height - outerPadding * 2)

        return HStack(alignment: .top, spacing: columnSpacing) {
            // Left Column (~55%): Full-Height Content Card (flush top & bottom)
            leftWorkspaceContent(
                isCompactHeight: isCompactHeight,
                fillsAvailableHeight: true
            )
            .frame(width: columnWidths.left, height: innerHeight, alignment: .top)
            .padding(.vertical, outerPadding)

            // Right Column (~45%): Single Smooth ScrollView (Preview + Full-Height Inspector + Export Resolution)
            rightWorkspaceColumn(
                columnWidth: columnWidths.right,
                availableHeight: size.height,
                verticalPadding: outerPadding,
                isCompactHeight: isCompactHeight
            )
            .frame(width: columnWidths.right)
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, outerPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Compact Layout (Stacked Fallback < 680pt)

    private func compactLayout(size: CGSize) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 16) {
                leftWorkspaceContent(
                    isCompactHeight: true,
                    fillsAvailableHeight: false
                )
                .padding(.horizontal, 14)
                .padding(.top, 14)

                Divider()
                    .padding(.horizontal, 14)

                VStack(alignment: .center, spacing: 14) {
                    previewCard(
                        columnWidth: max(0, size.width - 28),
                        availableHeight: size.height,
                        isCompactHeight: true,
                        fixedImageSize: 220,
                        fillsAvailableHeight: false
                    )

                    StudioInspectorCard(
                        viewModel: viewModel,
                        selectedTab: $selectedInspectorTab,
                        isCompactHeight: true
                    )
                    .fixedSize(horizontal: false, vertical: true)

                    ExportResolutionCard(
                        viewModel: viewModel,
                        exportSize: $exportSize,
                        isCompactHeight: true
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(feedbackOverlay)
    }

    // MARK: - Left Column: Full-Height Content Workspace

    private func leftWorkspaceContent(
        isCompactHeight: Bool,
        fillsAvailableHeight: Bool
    ) -> some View {
        DynamicInputCard(
            viewModel: viewModel,
            fillsAvailableHeight: fillsAvailableHeight
        )
        .frame(
            maxWidth: .infinity,
            maxHeight: fillsAvailableHeight ? .infinity : nil,
            alignment: .topLeading
        )
    }

    // MARK: - Right Column: Single Smooth ScrollView (Preview + Full-Height Inspector + Export Resolution)

    private func rightWorkspaceColumn(
        columnWidth: CGFloat,
        availableHeight: CGFloat,
        verticalPadding: CGFloat,
        isCompactHeight: Bool
    ) -> some View {
        let cardSpacing: CGFloat = isCompactHeight ? 14 : 16

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .center, spacing: cardSpacing) {
                previewCard(
                    columnWidth: columnWidth,
                    availableHeight: availableHeight,
                    isCompactHeight: isCompactHeight,
                    fixedImageSize: nil,
                    fillsAvailableHeight: false
                )
                .fixedSize(horizontal: false, vertical: true)

                StudioInspectorCard(
                    viewModel: viewModel,
                    selectedTab: $selectedInspectorTab,
                    isCompactHeight: isCompactHeight
                )
                .fixedSize(horizontal: false, vertical: true)

                ExportResolutionCard(
                    viewModel: viewModel,
                    exportSize: $exportSize,
                    isCompactHeight: isCompactHeight
                )
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.vertical, verticalPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: columnWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(feedbackOverlay)
    }

    // MARK: - Computed Properties for Adaptive Colors

    var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
    }

    var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    var qrPreviewHairlineBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.18) : Color.white.opacity(0.16)
    }
}

// MARK: - Dynamic Input Card

private struct DynamicInputCard: View {
    @Bindable var viewModel: QRCodeViewModel
    let fillsAvailableHeight: Bool

    @State private var showMorePhonesAndAddress: Bool = false
    @State private var showPersonalSocialNotes: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
    }

    private var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    private var adaptiveSubtleSurfaceBackground: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.04)
    }

    private var adaptiveSubtleSurfaceBorder: Color {
        colorScheme == .light ? Color.black.opacity(0.18) : Color.white.opacity(0.10)
    }

    private var wifiCompatibilitySummary: String {
        switch viewModel.wifiSecurityType {
        case .wpa3:
            return "Android 10+ Camera Ready (SAE); iOS Camera support varies"
        case .wpa2EAP:
            return "ZXing Enterprise format — requires a compatible scanner app; built-in cameras may need manual sign-in"
        case .wep:
            return "Legacy router compatibility"
        case .wpa, .none:
            return "iOS 11+ & Android 10+ Camera Ready"
        }
    }

    private var wifiCompatibilitySymbol: String {
        switch viewModel.wifiSecurityType {
        case .wep:
            return "exclamationmark.triangle"
        case .wpa2EAP:
            return "info.circle"
        case .wpa, .wpa3, .none:
            return "camera.viewfinder"
        }
    }

    private var wifiHistoryPrivacySummary: String {
        viewModel.wifiSecurityType.isEnterpriseEAP
            ? "Wi-Fi passwords & EAP identities are never saved to History"
            : "Wi-Fi passwords are never saved to History"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.selectedType.sidebarIcon)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Text(viewModel.selectedType.displayTitle)
                        .font(PocketTypography.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Button("Sample") {
                    viewModel.applySample()
                }
                .font(PocketTypography.controlMedium)
                .controlSize(.regular)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Load sample \(viewModel.selectedType.displayTitle) data")
            }
            .padding(.horizontal, 16)

            switch viewModel.selectedType {
            case .urlText:
                VStack(spacing: 12) {
                    TextEditor(text: $viewModel.inputText)
                        .font(PocketTypography.control)
                        .frame(
                            minHeight: fillsAvailableHeight ? 96 : 124,
                            maxHeight: fillsAvailableHeight ? .infinity : 124
                        )
                        .textFieldStyle(.plain)
                        .padding(10)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )
                        .accessibilityLabel("QR Code content input")

                    HStack {
                        Button("Clear") { viewModel.inputText = "" }
                            .font(PocketTypography.controlMedium)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("Clear input")
                        Spacer()
                        Button("Paste") {
                            if let clipboard = NSPasteboard.general.string(forType: .string) {
                                viewModel.inputText = clipboard
                            }
                        }
                        .font(PocketTypography.controlMedium)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Paste from clipboard")
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxHeight: fillsAvailableHeight ? .infinity : nil, alignment: .top)

            case .wifi:
                if fillsAvailableHeight {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrollView(.vertical, showsIndicators: true) {
                            wifiFormFields
                                .padding(.horizontal, 16)
                                .padding(.vertical, 3)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                        VStack(alignment: .leading, spacing: 10) {
                            wifiScanningPrivacyStrip
                            wifiFooterRow
                        }
                        .padding(.horizontal, 16)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        wifiFormFields
                        wifiScanningPrivacyStrip
                        wifiFooterRow
                    }
                    .padding(.horizontal, 16)
                }

            case .vcard:
                if fillsAvailableHeight {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrollView(.vertical, showsIndicators: true) {
                            contactFormFields
                                .padding(.horizontal, 16)
                                .padding(.vertical, 3)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                        contactFooterRow
                            .padding(.horizontal, 16)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        contactFormFields
                        contactFooterRow
                    }
                    .padding(.horizontal, 16)
                }

            case .email:
                QREmailTemplateFormView(
                    viewModel: viewModel,
                    fillsAvailableHeight: fillsAvailableHeight
                )

            case .phoneSMS:
                QRPhoneSMSTemplateFormView(
                    viewModel: viewModel,
                    fillsAvailableHeight: fillsAvailableHeight
                )

            case .event:
                QREventTemplateFormView(
                    viewModel: viewModel,
                    fillsAvailableHeight: fillsAvailableHeight
                )

            case .location:
                QRLocationTemplateFormView(
                    viewModel: viewModel,
                    fillsAvailableHeight: fillsAvailableHeight
                )

            case .whatsapp:
                QRWhatsAppTemplateFormView(
                    viewModel: viewModel,
                    fillsAvailableHeight: fillsAvailableHeight
                )

            case .social:
                QRSocialTemplateFormView(
                    viewModel: viewModel,
                    fillsAvailableHeight: fillsAvailableHeight
                )
            }
        }
        .padding(.vertical, 16)
        .frame(
            maxWidth: .infinity,
            maxHeight: fillsAvailableHeight ? .infinity : nil,
            alignment: .top
        )
        .background(adaptiveCardBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
    }

    private var wifiScanningPrivacyStrip: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: wifiCompatibilitySymbol)
                    .font(PocketTypography.meta)
                    .foregroundStyle(viewModel.wifiSecurityType == .wep ? .orange : .secondary)
                    .frame(width: 15, alignment: .center)

                Text(wifiCompatibilitySummary)
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "lock.shield")
                    .font(PocketTypography.meta)
                    .foregroundStyle(.secondary)
                    .frame(width: 15, alignment: .center)

                Text(wifiHistoryPrivacySummary)
                    .font(PocketTypography.helper)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(adaptiveSubtleSurfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(adaptiveSubtleSurfaceBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Scanning and privacy: \(wifiCompatibilitySummary). \(wifiHistoryPrivacySummary).")
    }

    private var wifiFooterRow: some View {
        HStack {
            Button("Clear") {
                viewModel.clearWiFiFields()
            }
            .font(PocketTypography.controlMedium)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!viewModel.hasWiFiFormInput)
            .accessibilityLabel("Clear Wi-Fi fields")
            Spacer()
        }
    }

    private var wifiFormFields: some View {
        VStack(spacing: 11) {
            TextField("Network Name (SSID)", text: $viewModel.wifiSSID)
                .accessibilityLabel("WiFi network name")

            SecureField("Password", text: $viewModel.wifiPassword)
                .accessibilityLabel("WiFi password")

            Picker("Security", selection: $viewModel.wifiEncryption) {
                ForEach(QRType.wifi.encryptionOptions, id: \.self) { option in
                    Text(option).tag(option)
                }
            }
            .pickerStyle(.menu)
            .accessibilityLabel("WiFi encryption type")

            if viewModel.wifiSecurityType.isEnterpriseEAP {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Identity (Username)", text: $viewModel.wifiEAPIdentity)
                        .accessibilityLabel("EAP identity username")

                    Picker("EAP Method", selection: $viewModel.wifiEAPMethod) {
                        ForEach(QRWiFiEAPMethod.allCases) { method in
                            Text(method.label).tag(method)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityLabel("EAP method")

                    if viewModel.wifiEAPMethod.supportsPhase2 {
                        Picker("Phase 2 Method", selection: $viewModel.wifiEAPPhase2Method) {
                            ForEach(QRWiFiPhase2Method.allCases) { method in
                                Text(method.label).tag(method)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityLabel("EAP Phase 2 method")
                    }

                    TextField("Anonymous Identity (Optional)", text: $viewModel.wifiEAPAnonymousIdentity)
                        .accessibilityLabel("EAP anonymous identity")
                }
                .padding(12)
                .background(adaptiveSubtleSurfaceBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(adaptiveSubtleSurfaceBorder, lineWidth: 1)
                )
            }

            Toggle(isOn: $viewModel.wifiIsHidden) {
                Text("Hidden Network")
                    .font(PocketTypography.control)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityLabel("Hidden network")
        }
        .font(PocketTypography.control)
        .textFieldStyle(.roundedBorder)
    }

    private var contactFooterRow: some View {
        HStack {
            Button("Clear") {
                viewModel.clearContactFields()
            }
            .font(PocketTypography.controlMedium)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!viewModel.hasContactFormInput)
            .accessibilityLabel("Clear contact fields")
            Spacer()
        }
    }

    private var contactFormFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Primary Fields (Always Visible)
            HStack(spacing: 8) {
                TextField("First Name", text: $viewModel.contactFirstName)
                    .accessibilityLabel("Contact first name")
                TextField("Last Name", text: $viewModel.contactLastName)
                    .accessibilityLabel("Contact last name")
            }

            TextField("Organization", text: $viewModel.contactOrganization)
                .accessibilityLabel("Contact organization")

            TextField("Job Title", text: $viewModel.contactTitle)
                .accessibilityLabel("Contact job title")

            TextField("Mobile Phone", text: $viewModel.contactPhone)
                .accessibilityLabel("Contact mobile phone")

            TextField("Email", text: $viewModel.contactEmail)
                .accessibilityLabel("Contact email")

            TextField("Website", text: $viewModel.contactWebsite)
                .accessibilityLabel("Contact website")

            // Collapsible Section 1: More Phones & Address
            contactDisclosureSection(
                title: "More Phones & Address",
                filledCount: viewModel.contactMorePhonesAndAddressFilledCount,
                isExpanded: $showMorePhonesAndAddress
            ) {
                VStack(alignment: .leading, spacing: 9) {
                    TextField("Work Phone", text: $viewModel.contactWorkPhone)
                        .accessibilityLabel("Contact work phone")

                    TextField("Home Phone", text: $viewModel.contactHomePhone)
                        .accessibilityLabel("Contact home phone")

                    TextField("Department", text: $viewModel.contactDepartment)
                        .accessibilityLabel("Contact department")

                    TextField("Street", text: $viewModel.contactStreet)
                        .accessibilityLabel("Contact street address")

                    let subdivisionLabel = AddressRegionCatalog.subdivisionLabel(for: viewModel.contactCountry)
                    let availableSubdivisions = AddressRegionCatalog.subdivisions(for: viewModel.contactCountry)
                    let postalCodeLabel = AddressRegionCatalog.postalCodeLabel(for: viewModel.contactCountry)

                    HStack(spacing: 8) {
                        TextField("City", text: $viewModel.contactCity)
                            .accessibilityLabel("Contact city")

                        if let subdivisions = availableSubdivisions {
                            StateRegionPickerView(
                                selectedRegion: $viewModel.contactState,
                                label: subdivisionLabel,
                                subdivisions: subdivisions
                            )
                        } else {
                            TextField(subdivisionLabel, text: $viewModel.contactState)
                                .accessibilityLabel("Contact \(subdivisionLabel.lowercased())")
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(postalCodeLabel, text: $viewModel.contactPostalCode)
                            .accessibilityLabel("Contact \(postalCodeLabel.lowercased())")

                        CountryPickerView(
                            selectedCountry: Binding(
                                get: { viewModel.contactCountry },
                                set: { newCountry in
                                    viewModel.selectContactCountry(newCountry)
                                }
                            )
                        )
                    }
                }
                .padding(.top, 9)
            }
            .padding(.top, 2)

            // Collapsible Section 2: Personal, Social & Notes
            contactDisclosureSection(
                title: "Personal, Social & Notes",
                filledCount: viewModel.contactPersonalSocialNotesFilledCount,
                isExpanded: $showPersonalSocialNotes
            ) {
                VStack(alignment: .leading, spacing: 9) {
                    TextField("Nickname", text: $viewModel.contactNickname)
                        .accessibilityLabel("Contact nickname")

                    HStack(alignment: .center, spacing: 8) {
                        Toggle(isOn: $viewModel.contactIncludeBirthday) {
                            Text("Birthday")
                                .font(PocketTypography.control)
                                .foregroundStyle(.primary)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("Include birthday")

                        Spacer(minLength: 8)

                        if viewModel.contactIncludeBirthday {
                            DatePicker(
                                "Birthday",
                                selection: $viewModel.contactBirthday,
                                displayedComponents: .date
                            )
                            .labelsHidden()
                            .datePickerStyle(.field)
                            .controlSize(.regular)
                            .accessibilityLabel("Contact birthday date")
                        }
                    }

                    TextField("LinkedIn", text: $viewModel.contactLinkedIn)
                        .accessibilityLabel("Contact LinkedIn profile")

                    TextField("GitHub", text: $viewModel.contactGitHub)
                        .accessibilityLabel("Contact GitHub profile")

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Notes")
                            .font(PocketTypography.fieldLabel)
                            .foregroundStyle(.secondary)

                        TextEditor(text: $viewModel.contactNotes)
                            .font(PocketTypography.control)
                            .textFieldStyle(.plain)
                            .frame(minHeight: 68, maxHeight: 96)
                            .padding(8)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        colorScheme == .light ? adaptiveBorderColor : adaptiveBorderColor.opacity(0.85),
                                        lineWidth: 1
                                    )
                            )
                            .accessibilityLabel("Contact notes")
                    }
                }
                .padding(.top, 9)
            }
        }
        .font(PocketTypography.control)
        .textFieldStyle(.roundedBorder)
    }

    private func contactDisclosureSection<Content: View>(
        title: String,
        filledCount: Int,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ContactDisclosureSection(
            title: title,
            filledCount: filledCount,
            isExpanded: isExpanded,
            surfaceBackground: adaptiveSubtleSurfaceBackground,
            surfaceBorder: adaptiveSubtleSurfaceBorder,
            content: content
        )
    }
}

// MARK: - Full-Width Clickable Contact Disclosure Section

private struct ContactDisclosureSection<Content: View>: View {
    let title: String
    let filledCount: Int
    @Binding var isExpanded: Bool
    let surfaceBackground: Color
    let surfaceBorder: Color
    @ViewBuilder let content: () -> Content

    @State private var isHeaderHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var headerHoverBackground: Color {
        guard isHeaderHovered else { return Color.clear }
        return Color.primary.opacity(colorScheme == .light ? 0.055 : 0.07)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 14, height: 14, alignment: .center)

                    Text(title)
                        .font(PocketTypography.sectionTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if !isExpanded && filledCount > 0 {
                        Text("\(filledCount)")
                            .font(PocketTypography.monoMeta)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(surfaceBorder.opacity(0.65))
                            .clipShape(Capsule())
                    }
                }
                .padding(.vertical, 7)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(headerHoverBackground)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHeaderHovered = hovering
            }
            .accessibilityLabel(isExpanded ? "Collapse \(title)" : "Expand \(title)")
            .accessibilityValue(filledCount > 0 ? "\(filledCount) filled" : "Empty")

            if isExpanded {
                content()
                    .padding(.horizontal, 7)
                    .padding(.bottom, 7)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .background(surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(surfaceBorder, lineWidth: 1)
        )
    }
}

// MARK: - Export Resolution Card

private struct ExportResolutionCard: View {
    @Bindable var viewModel: QRCodeViewModel
    @Binding var exportSize: CGFloat
    let isCompactHeight: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var adaptiveBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
    }

    private var adaptiveCardBackground: Color {
        colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }

    private func formattedResolutionLabel(_ size: Int) -> String {
        switch size {
        case 512: return "512 px"
        case 1024: return "1,024 px"
        case 2048: return "2,048 px"
        case 4096: return "4,096 px"
        default: return "\(size) px"
        }
    }

    var body: some View {
        let horizontalPadding: CGFloat = isCompactHeight ? 14 : 18
        let verticalPadding: CGFloat = isCompactHeight ? 14 : 18

        VStack(alignment: .leading, spacing: isCompactHeight ? 11 : 14) {
            Text("Export Resolution")
                .font(PocketTypography.cardTitle)
                .padding(.horizontal, horizontalPadding)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: isCompactHeight ? 8 : 10
            ) {
                ForEach([512, 1024, 2048, 4096], id: \.self) { size in
                    let isSelected = Int(Double(viewModel.outputDimension).rounded()) == size
                    Button {
                        let targetSize = CGFloat(size)
                        guard viewModel.outputDimension != targetSize else { return }
                        viewModel.performUndoableStyleMutation(actionName: "Export Resolution") {
                            exportSize = targetSize
                            viewModel.outputDimension = targetSize
                            viewModel.generateQRCode()
                        }
                    } label: {
                        Text(formattedResolutionLabel(size))
                            .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.controlMedium)
                            .monospacedDigit()
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: isCompactHeight ? 36 : 38)
                            .background(isSelected ? Color.accentColor.opacity(0.16) : adaptiveCardBackground)
                            .foregroundColor(isSelected ? .accentColor : .primary)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(isSelected ? Color.accentColor : adaptiveBorderColor, lineWidth: isSelected ? 1.25 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set export resolution to \(size) pixels")
                }
            }
            .padding(.horizontal, horizontalPadding)
        }
        .padding(.vertical, verticalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(adaptiveCardBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
        )
        .onChange(of: viewModel.outputDimension) { _, newDimension in
            exportSize = newDimension
        }
    }
}

#Preview {
    QRCodeStudioView(viewModel: QRCodeViewModel())
        .frame(width: 960, height: 600)
}
