//
//  QRCodeViewModel+History.swift
//  PocketKit
//

import Foundation
import SwiftUI
import AppKit

extension QRCodeViewModel {
    // MARK: - Privacy-First Offline QR History

    /// Toggles the History popover cleanly (triggered by the preview clock button or `⌘Y`).
    @MainActor
    func toggleHistoryPopover() {
        if !isHistoryPopoverPresented {
            resignActiveTextFieldFocusIfNeeded()
        }
        isHistoryPopoverPresented.toggle()
    }

    /// Captures the active QR payload into a privacy-first `QRHistoryPayloadSnapshot`.
    /// For `.wifi`, captures strictly non-sensitive network metadata — NEVER `wifiPassword`,
    /// `wifiEAPIdentity`, or `wifiEAPAnonymousIdentity`.
    @MainActor
    func currentHistoryPayloadSnapshot() -> QRHistoryPayloadSnapshot? {
        guard isPayloadValid else { return nil }

        switch selectedType {
        case .urlText:
            return .urlOrText(content: inputText)

        case .wifi:
            let isEAP = wifiSecurityType == .wpa2EAP
            return .wifi(
                ssid: wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines),
                encryption: wifiEncryption,
                isHidden: wifiIsHidden,
                eapMethod: isEAP ? wifiEAPMethod.rawValue : "",
                eapPhase2Method: isEAP && wifiEAPMethod.supportsPhase2 ? wifiEAPPhase2Method.rawValue : ""
            )

        case .vcard:
            return .contact(currentContactPayload)

        case .email:
            return .email(currentEmailPayload)

        case .phoneSMS:
            let current = currentPhoneSMSPayload
            return .phoneSMS(
                QRPhoneSMSPayload(
                    action: current.action,
                    phoneNumber: current.phoneNumber,
                    message: current.action == .sms ? current.message : ""
                )
            )

        case .event:
            return .event(currentEventPayload)

        case .location:
            return .location(currentLocationPayload)

        case .whatsapp:
            return .whatsapp(currentWhatsAppPayload)

        case .social:
            return .social(currentSocialPayload)
        }
    }

    /// Records the current QR code in offline history with smart deduplication,
    /// external logo PNG storage, a strict 30-entry cap, and immediate orphan logo cleanup.
    ///
    /// - Parameter force: When `true` (manual "Save Current" action), records even if
    ///   automatic history recording is paused and displays a confirmation toast.
    @MainActor
    func recordCurrentQRInHistory(force: Bool = false) {
        guard isHistoryEnabled || force else { return }
        guard let payloadSnapshot = currentHistoryPayloadSnapshot() else { return }

        let currentCaption = captionText
        let baseSnapshot = captureDesignSnapshot(includeCenterMark: true, logoAssetID: nil)
        let activeLogoImage = activeCenterImage
        let activeLogoPNGData = activeLogoImage.flatMap { QRHistoryStore.encodePNGData(from: $0) }

        var duplicateIndices: [Int] = []
        var reusedLogoAssetID: String? = nil

        for (index, existing) in historyEntries.enumerated() {
            guard existing.payload == payloadSnapshot,
                  existing.captionText == currentCaption,
                  Self.designSnapshotsMatchForHistory(existing.designSnapshot, baseSnapshot) else {
                continue
            }

            if baseSnapshot.centerMark.type == .image, activeLogoImage != nil {
                if let existingAssetID = existing.designSnapshot.centerMark.logoAssetID,
                   let currentPNG = activeLogoPNGData,
                   let existingPNG = historyStore.loadLogoPNGData(assetID: existingAssetID),
                   existingPNG == currentPNG {
                    duplicateIndices.append(index)
                    if reusedLogoAssetID == nil {
                        reusedLogoAssetID = existingAssetID
                    }
                }
            } else {
                duplicateIndices.append(index)
            }
        }

        var newlySavedLogoAssetID: String? = nil
        let resolvedLogoAssetID: String?
        if baseSnapshot.centerMark.type == .image, let activeLogoImage {
            if let reusedLogoAssetID {
                resolvedLogoAssetID = reusedLogoAssetID
            } else {
                let savedID = historyStore.saveLogoImage(activeLogoImage)
                newlySavedLogoAssetID = savedID
                resolvedLogoAssetID = savedID
            }
        } else {
            resolvedLogoAssetID = nil
        }

        let finalSnapshot = captureDesignSnapshot(
            includeCenterMark: true,
            logoAssetID: resolvedLogoAssetID
        )
        let entry = QRHistoryEntry(
            payload: payloadSnapshot,
            captionText: currentCaption,
            designSnapshot: finalSnapshot
        )

        var updatedEntries = historyEntries
        for index in duplicateIndices.sorted(by: >) {
            updatedEntries.remove(at: index)
        }
        updatedEntries.insert(entry, at: 0)

        if updatedEntries.count > QRHistoryStore.maxEntries {
            updatedEntries = Array(updatedEntries.prefix(QRHistoryStore.maxEntries))
        }

        do {
            try historyStore.saveEntries(updatedEntries)
            historyEntries = updatedEntries
            pruneUnusedHistoryLogos(for: updatedEntries)
            if force {
                postFeedback("Saved QR to History")
            }
        } catch {
            if let newlySavedLogoAssetID {
                historyStore.deleteLogoImage(assetID: newlySavedLogoAssetID)
            }
            if force {
                postFeedback("Failed to save QR to History", isError: true)
            }
        }
    }

    /// Restores a saved history entry's payload, caption text, and visual design snapshot.
    ///
    /// - For `.wifi`, explicitly resets `wifiPassword`, `wifiEAPIdentity`, and
    ///   `wifiEAPAnonymousIdentity` to `""` so a previous network's credentials or
    ///   identities never leak into the restored SSID.
    /// - Wraps the design snapshot restoration inside Step 2's undoable style mutation
    ///   (`"Restore History"`) so `⌘Z` cleanly reverts the visual styling.
    @MainActor
    func restoreHistoryEntry(_ entry: QRHistoryEntry) {
        resignActiveTextFieldFocusIfNeeded()

        let resolvedLogo: NSImage?
        if entry.designSnapshot.centerMark.type == .image,
           let assetID = entry.designSnapshot.centerMark.logoAssetID {
            resolvedLogo = historyStore.loadLogoImage(assetID: assetID)
        } else {
            resolvedLogo = nil
        }

        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true

        switch entry.payload {
        case .urlOrText(let content):
            selectedType = .urlText
            inputText = content

        case .wifi(
            let ssid,
            let encryption,
            let isHidden,
            let eapMethod,
            let eapPhase2Method
        ):
            selectedType = .wifi
            wifiSSID = ssid
            wifiPassword = ""
            wifiEncryption = encryption
            wifiIsHidden = isHidden
            wifiEAPIdentity = ""
            wifiEAPMethod = QRWiFiEAPMethod.from(rawValue: eapMethod) ?? .peap
            wifiEAPPhase2Method = QRWiFiPhase2Method.from(rawValue: eapPhase2Method)
            wifiEAPAnonymousIdentity = ""

        case .contact(let contact):
            selectedType = .vcard
            applyContactPayload(contact)

        case .email(let email):
            selectedType = .email
            applyEmailPayload(email)

        case .phoneSMS(let phoneSMS):
            selectedType = .phoneSMS
            applyPhoneSMSPayload(phoneSMS)

        case .event(let event):
            selectedType = .event
            applyEventPayload(event)

        case .location(let location):
            selectedType = .location
            applyLocationPayload(location)

        case .whatsapp(let whatsapp):
            selectedType = .whatsapp
            applyWhatsAppPayload(whatsapp)

        case .social(let social):
            selectedType = .social
            applySocialPayload(social)
        }

        captionText = entry.captionText

        performUndoableStyleMutation(actionName: "Restore History") {
            applyDesignSnapshot(
                entry.designSnapshot,
                includeCenterMark: true,
                resolvedLogoImage: resolvedLogo
            )
        }

        isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            generateQRCode()
        }

        isHistoryPopoverPresented = false
        switch entry.payload {
        case .wifi(_, let encryption, _, _, _):
            if QRWiFiSecurityType.from(rawOrWireValue: encryption) == .wpa2EAP {
                postFeedback("Restored Wi-Fi QR — re-enter credentials for privacy")
            } else {
                postFeedback("Restored Wi-Fi QR — re-enter password for privacy")
            }
        case .urlOrText, .contact, .email, .phoneSMS, .event, .location, .whatsapp, .social:
            postFeedback("Restored QR from History")
        }
    }

    /// Deletes a single history entry, persists the updated list, and cleans up any
    /// unreferenced logo PNG files in `HistoryLogos/`.
    @MainActor
    func deleteHistoryEntry(id: UUID) {
        guard let index = historyEntries.firstIndex(where: { $0.id == id }) else {
            return
        }

        var updatedEntries = historyEntries
        updatedEntries.remove(at: index)

        do {
            try historyStore.saveEntries(updatedEntries)
            historyEntries = updatedEntries
            pruneUnusedHistoryLogos(for: updatedEntries)
            postFeedback("Removed from History")
        } catch {
            postFeedback("Failed to remove history entry", isError: true)
        }
    }

    /// Permanently removes all saved history entries and all cached logo PNG copies.
    @MainActor
    func clearAllHistory() {
        do {
            try historyStore.saveEntries([])
            historyEntries = []
            historyStore.deleteAllLogoImages()
            postFeedback("Cleared QR History")
        } catch {
            postFeedback("Failed to clear QR History", isError: true)
        }
    }

    // MARK: - Internal Deduplication & Cleanup Helpers

    @MainActor
    private func pruneUnusedHistoryLogos(for entries: [QRHistoryEntry]) {
        let activeAssetIDs = Set(
            entries.compactMap { $0.designSnapshot.centerMark.logoAssetID }
        )
        historyStore.pruneUnusedLogos(keeping: activeAssetIDs)
    }

    /// Compares two `QRDesignSnapshot` values for history deduplication, ignoring
    /// `centerMark.logoAssetID` and using tiny sRGB/float tolerances so `Color` <-> `Double`
    /// round-trip precision never creates false duplicates.
    private nonisolated static func designSnapshotsMatchForHistory(
        _ lhs: QRDesignSnapshot,
        _ rhs: QRDesignSnapshot
    ) -> Bool {
        let colorTolerance = 0.0005
        let scalarTolerance = 0.0001

        func colorsMatch(_ a: QRColorRGBA, _ b: QRColorRGBA) -> Bool {
            abs(a.red - b.red) <= colorTolerance
                && abs(a.green - b.green) <= colorTolerance
                && abs(a.blue - b.blue) <= colorTolerance
                && abs(a.alpha - b.alpha) <= colorTolerance
        }

        guard colorsMatch(lhs.foregroundColor, rhs.foregroundColor),
              colorsMatch(lhs.backgroundColor, rhs.backgroundColor),
              lhs.isTransparentBackground == rhs.isTransparentBackground,
              lhs.useGradient == rhs.useGradient,
              colorsMatch(lhs.gradientEndColor, rhs.gradientEndColor),
              lhs.gradientDirection == rhs.gradientDirection,
              lhs.moduleStyle == rhs.moduleStyle,
              lhs.finderEyeStyle == rhs.finderEyeStyle,
              lhs.correctionLevel == rhs.correctionLevel,
              abs(lhs.outputDimension - rhs.outputDimension) <= scalarTolerance,
              abs(lhs.margin - rhs.margin) <= scalarTolerance else {
            return false
        }

        let lhsMark = lhs.centerMark
        let rhsMark = rhs.centerMark
        guard lhsMark.type == rhsMark.type,
              lhsMark.symbolName == rhsMark.symbolName,
              colorsMatch(lhsMark.symbolColor, rhsMark.symbolColor),
              lhsMark.backingShape == rhsMark.backingShape,
              abs(lhsMark.scale - rhsMark.scale) <= scalarTolerance,
              lhsMark.autoBoostErrorCorrection == rhsMark.autoBoostErrorCorrection,
              lhsMark.centerImageFitMode == rhsMark.centerImageFitMode else {
            return false
        }

        let lhsCaption = lhs.captionStyle
        let rhsCaption = rhs.captionStyle
        return lhsCaption.position == rhsCaption.position
            && lhsCaption.fontStyle == rhsCaption.fontStyle
            && lhsCaption.weight == rhsCaption.weight
            && abs(lhsCaption.size - rhsCaption.size) <= scalarTolerance
            && lhsCaption.useCustomColor == rhsCaption.useCustomColor
            && colorsMatch(lhsCaption.customColor, rhsCaption.customColor)
    }
}
