//
//  QRCodeViewModel+Generation.swift
//  PocketKit
//
//  Payload construction, QR image generation pipeline, debounce/task scheduling,
//  and Apple Vision scan verification helpers, moved verbatim from
//  QRCodeViewModel.swift (behavior unchanged).
//

import Foundation
import SwiftUI
import CoreImage
import AppKit

extension QRCodeViewModel {
    // MARK: - Payload Construction

    var isPayloadValid: Bool {
        switch selectedType {
        case .urlText:
            return !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .wifi:
            return !wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .vcard:
            return currentContactPayload.hasAnyContent
        case .email, .phoneSMS, .event, .location, .whatsapp, .social:
            return !encodedTemplatePayload(for: selectedType).isEmpty
        }
    }

    var payload: String {
        switch selectedType {
        case .urlText:
            return inputText
        case .wifi:
            let ssid = wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines)
            let escapedSSID = QRCodeService.escapeWifiString(ssid)
            let security = wifiSecurityType
            if security == .none {
                return "WIFI:T:nopass;S:\(escapedSSID);H:\(wifiIsHidden ? "true" : "false");;"
            }
            if security == .wpa2EAP {
                var tokens: [String] = [
                    "T:\(security.wireToken)",
                    "S:\(escapedSSID)"
                ]
                if !wifiPassword.isEmpty {
                    tokens.append("P:\(QRCodeService.escapeWifiString(wifiPassword))")
                }
                tokens.append("E:\(wifiEAPMethod.rawValue)")
                if wifiEAPMethod.supportsPhase2, let phase2Token = wifiEAPPhase2Method.wireToken {
                    tokens.append("PH2:\(phase2Token)")
                }
                let identity = wifiEAPIdentity.trimmingCharacters(in: .whitespacesAndNewlines)
                if !identity.isEmpty {
                    tokens.append("I:\(QRCodeService.escapeWifiString(identity))")
                }
                let anonymousIdentity = wifiEAPAnonymousIdentity.trimmingCharacters(in: .whitespacesAndNewlines)
                if !anonymousIdentity.isEmpty {
                    tokens.append("A:\(QRCodeService.escapeWifiString(anonymousIdentity))")
                }
                tokens.append("H:\(wifiIsHidden ? "true" : "false")")
                return "WIFI:\(tokens.joined(separator: ";"));;"
            }
            let escapedPassword = QRCodeService.escapeWifiString(wifiPassword)
            return "WIFI:T:\(security.wireToken);S:\(escapedSSID);P:\(escapedPassword);H:\(wifiIsHidden ? "true" : "false");;"
        case .vcard:
            var lines = ["BEGIN:VCARD", "VERSION:3.0"]
            let first = contactFirstName.trimmingCharacters(in: .whitespacesAndNewlines)
            let last = contactLastName.trimmingCharacters(in: .whitespacesAndNewlines)
            let org = contactOrganization.trimmingCharacters(in: .whitespacesAndNewlines)
            let dept = contactDepartment.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = contactTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let mobilePhone = contactPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let workPhone = contactWorkPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let homePhone = contactHomePhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let email = contactEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            let website = contactWebsite.trimmingCharacters(in: .whitespacesAndNewlines)
            let street = contactStreet.trimmingCharacters(in: .whitespacesAndNewlines)
            let city = contactCity.trimmingCharacters(in: .whitespacesAndNewlines)
            let state = contactState.trimmingCharacters(in: .whitespacesAndNewlines)
            let postal = contactPostalCode.trimmingCharacters(in: .whitespacesAndNewlines)
            let country = contactCountry.trimmingCharacters(in: .whitespacesAndNewlines)
            let nickname = contactNickname.trimmingCharacters(in: .whitespacesAndNewlines)
            let linkedIn = contactLinkedIn.trimmingCharacters(in: .whitespacesAndNewlines)
            let gitHub = contactGitHub.trimmingCharacters(in: .whitespacesAndNewlines)
            let notes = contactNotes.trimmingCharacters(in: .whitespacesAndNewlines)

            if !first.isEmpty || !last.isEmpty {
                lines.append("N:\(QRCodeService.escapeVCardString(last));\(QRCodeService.escapeVCardString(first));;;")
                let fullName = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
                lines.append("FN:\(QRCodeService.escapeVCardString(fullName))")
            }
            if !org.isEmpty && !dept.isEmpty {
                lines.append("ORG:\(QRCodeService.escapeVCardString(org));\(QRCodeService.escapeVCardString(dept))")
            } else if !org.isEmpty {
                lines.append("ORG:\(QRCodeService.escapeVCardString(org))")
            } else if !dept.isEmpty {
                lines.append("ORG:;\(QRCodeService.escapeVCardString(dept))")
            }
            if !title.isEmpty {
                lines.append("TITLE:\(QRCodeService.escapeVCardString(title))")
            }
            if !mobilePhone.isEmpty {
                lines.append("TEL;TYPE=CELL:\(QRCodeService.escapeVCardString(mobilePhone))")
            }
            if !workPhone.isEmpty {
                lines.append("TEL;TYPE=WORK:\(QRCodeService.escapeVCardString(workPhone))")
            }
            if !homePhone.isEmpty {
                lines.append("TEL;TYPE=HOME:\(QRCodeService.escapeVCardString(homePhone))")
            }
            if !email.isEmpty {
                lines.append("EMAIL;TYPE=INTERNET:\(QRCodeService.escapeVCardString(email))")
            }
            if !website.isEmpty {
                lines.append("URL:\(QRCodeService.escapeVCardString(website))")
            }
            if ![street, city, state, postal, country].allSatisfy(\.isEmpty) {
                // ADR: POBox;Extended;Street;Locality;Region;PostalCode;Country
                lines.append(
                    "ADR;TYPE=WORK:;;\(QRCodeService.escapeVCardString(street));\(QRCodeService.escapeVCardString(city));\(QRCodeService.escapeVCardString(state));\(QRCodeService.escapeVCardString(postal));\(QRCodeService.escapeVCardString(country))"
                )
            }
            if !nickname.isEmpty {
                lines.append("NICKNAME:\(QRCodeService.escapeVCardString(nickname))")
            }
            if contactIncludeBirthday {
                lines.append("BDAY:\(QRCodeService.formatVCardBirthday(contactBirthday))")
            }
            if !linkedIn.isEmpty {
                lines.append("X-SOCIALPROFILE;type=linkedin:\(QRCodeService.escapeVCardString(linkedIn))")
            }
            if !gitHub.isEmpty {
                lines.append("X-SOCIALPROFILE;type=github:\(QRCodeService.escapeVCardString(gitHub))")
            }
            if !notes.isEmpty {
                lines.append("NOTE:\(QRCodeService.escapeVCardString(notes))")
            }
            lines.append("END:VCARD")
            return lines.joined(separator: "\r\n")
        case .email, .phoneSMS, .event, .location, .whatsapp, .social:
            return encodedTemplatePayload(for: selectedType)
        }
    }

    /// Exact live encoded payload string for the active mode, or empty string
    /// when the active mode's form inputs are empty or incomplete.
    var rawEncodedPayload: String {
        guard isPayloadValid else { return "" }
        return payload
    }

    // MARK: - QR Image Generation Pipeline

    func generateQRCode() {
        guard !isSuppressingGeneration else { return }

        // Increment counter immediately to invalidate previous tasks
        let currentGeneration = generationCounter + 1
        generationCounter = currentGeneration
        verificationTask?.cancel()
        verificationTask = nil

        guard isPayloadValid else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            validationMessage = nil
            scanVerificationState = .idle
            return
        }

        let payloadBytes = payload.utf8.count
        let capacity = QRCodeService.byteCapacity(for: correctionLevel, hasLogo: isErrorCorrectionLocked)
        guard payloadBytes <= capacity else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            validationMessage = "Content exceeds QR capacity for current error correction level"
            scanVerificationState = .idle
            return
        }
        validationMessage = nil

        isGenerating = true

        let payload = self.payload
        let styleOptions = self.styleOptions
        let isDarkForeground = self.isDarkForegroundForTestBackdrop

        guard let job = QRCodeService.shared.prepareRenderJob(
            payload: payload,
            correctionLevel: self.correctionLevel,
            foregroundColor: self.foregroundColor,
            backgroundColor: self.backgroundColor,
            dimension: self.outputDimension,
            margin: self.margin,
            logo: self.activeCenterImage,
            style: styleOptions,
            autoBoostErrorCorrection: self.autoBoostErrorCorrectionForCenterMark
        ) else {
            qrImage = nil
            pngData = nil
            svgData = nil
            isGenerating = false
            scanVerificationState = .idle
            return
        }

        let isTransparentBackground = styleOptions.isTransparentBackground

        Task { @MainActor [weak self] in
            let output = await Task.detached(priority: .userInitiated) {
                QRCodeService.render(job: job)
            }.value

            guard let self, self.generationCounter == currentGeneration else { return }
            self.qrImage = output.cgImage.map { NSImage(cgImage: $0, size: output.imageSize) }
            self.pngData = output.pngData
            self.svgData = output.svgString
            self.isGenerating = false

            self.scheduleScanVerification(
                cgImage: output.cgImage,
                expectedPayload: payload,
                isTransparentBackground: isTransparentBackground,
                isDarkForeground: isDarkForeground,
                generation: currentGeneration
            )
        }
    }

    // MARK: - Vision Scan Verification Helpers

    private func scheduleScanVerification(
        cgImage: CGImage?,
        expectedPayload: String,
        isTransparentBackground: Bool,
        isDarkForeground: Bool,
        generation: UInt64
    ) {
        verificationTask?.cancel()
        verificationTask = nil

        guard let cgImage else {
            scanVerificationState = .idle
            return
        }

        scanVerificationState = .verifying

        verificationTask = Task { @MainActor [weak self] in
            // Short debounce so rapid slider or color-picker edits cancel cleanly at 60fps
            do {
                try await Task.sleep(nanoseconds: 100_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }

            let result = await Task.detached(priority: .utility) {
                QRCodeService.verifyQRCode(
                    cgImage: cgImage,
                    expectedPayload: expectedPayload,
                    isTransparentBackground: isTransparentBackground,
                    isDarkForeground: isDarkForeground
                )
            }.value

            guard !Task.isCancelled else { return }
            guard let self, self.generationCounter == generation else { return }
            self.scanVerificationState = result.isVerified ? .verified : .failed
        }
    }

    /// True when the active foreground (or gradient average) is dark enough to test against white.
    private var isDarkForegroundForTestBackdrop: Bool {
        let primaryLuminance = QRCodeService.shared.calculateRelativeLuminance(of: foregroundColor)
        if useGradient {
            let endLuminance = QRCodeService.shared.calculateRelativeLuminance(of: gradientEndColor)
            return ((primaryLuminance + endLuminance) / 2.0) < 0.5
        }
        return primaryLuminance < 0.5
    }

    /// Honest primary status message backed by real Apple Vision QR decoding.
    var scanStatusMessage: String {
        switch scanVerificationState {
        case .idle, .verifying:
            return "Verifying scan..."
        case .verified:
            if isTransparentBackground {
                return "Transparent BG • Geometry verified, check surface contrast"
            }
            let ratio = contrastRatio
            let formatted = String(format: "%.1f", ratio)
            if ratio >= 4.5 {
                return isForegroundDarkerThanBackground
                    ? "Scan-Verified • High Contrast (\(formatted):1)"
                    : "Scan-Verified • Inverted Colors (\(formatted):1)"
            } else {
                return "Scan-Verified • Low Contrast (\(formatted):1)"
            }
        case .failed:
            return "Hard to Scan"
        }
    }

    /// Actionable hint shown when Vision fails to decode the rendered QR code.
    var scanStatusHint: String? {
        guard scanVerificationState == .failed else { return nil }
        if margin < 2 {
            return "Increase Quiet Zone (2+)"
        }
        if !isTransparentBackground && contrastRatio < 4.5 {
            return "Increase color contrast"
        }
        if !isTransparentBackground && !isForegroundDarkerThanBackground {
            return "Swap to dark foreground on light background"
        }
        if hasActiveCenterMark && !autoBoostErrorCorrectionForCenterMark && correctionLevel != .high {
            return "Enable High EC or reduce center mark size"
        }
        if hasActiveCenterMark && centerScale > 0.22 {
            return "Reduce center mark size or adjust backing"
        }
        if hasActiveCenterMark && (moduleStyle == .dots || finderEyeStyle == .circle) {
            return "Try Rounded/Soft or smaller center mark"
        }
        if moduleStyle == .dots || finderEyeStyle == .circle {
            return "Try Rounded/Soft or higher Quiet Zone"
        }
        if hasActiveCenterMark {
            return "Try smaller center mark or higher Quiet Zone"
        }
        return "Try Rounded/Soft or higher Quiet Zone"
    }

    /// Full badge text combining verification status and any actionable hint.
    var scanStatusDisplayText: String {
        if let hint = scanStatusHint {
            return "\(scanStatusMessage) • \(hint)"
        }
        return scanStatusMessage
    }

    /// Badge tint color: Green only when Vision succeeds and contrast is healthy;
    /// Amber when Vision succeeds with low/inverted contrast; Red when Vision fails.
    var scanStatusColor: Color {
        switch scanVerificationState {
        case .idle, .verifying:
            return .secondary
        case .verified:
            if isTransparentBackground {
                return .secondary
            }
            return (contrastRatio >= 4.5 && isForegroundDarkerThanBackground) ? .green : .orange
        case .failed:
            return .red
        }
    }

    /// SF Symbol paired with the scan status badge.
    var scanStatusSymbolName: String? {
        switch scanVerificationState {
        case .idle, .verifying:
            return nil
        case .verified:
            if isTransparentBackground {
                return "checkmark.circle"
            }
            return (contrastRatio >= 4.5 && isForegroundDarkerThanBackground)
                ? "checkmark.seal.fill"
                : "exclamationmark.triangle.fill"
        case .failed:
            return "exclamationmark.triangle.fill"
        }
    }
}
