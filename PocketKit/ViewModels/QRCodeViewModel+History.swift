//
//  QRCodeViewModel+History.swift
//  PocketKit
//

import Foundation
import SwiftUI
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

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
            pruneUnusedHistoryLogos(for: updatedEntries, folders: folders)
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
        applyRestoredEntry(entry, actionName: "Restore History")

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
            pruneUnusedHistoryLogos(for: updatedEntries, folders: folders)
            postFeedback("Removed from History")
        } catch {
            postFeedback("Failed to remove history entry", isError: true)
        }
    }

    /// Permanently removes all saved history entries and cleans up logo PNG copies
    /// not still referenced by any saved folder item.
    @MainActor
    func clearAllHistory() {
        do {
            try historyStore.saveEntries([])
            historyEntries = []
            if folders.isEmpty {
                historyStore.deleteAllLogoImages()
            } else {
                pruneUnusedHistoryLogos(for: [], folders: folders)
            }
            postFeedback("Cleared QR History")
        } catch {
            postFeedback("Failed to clear QR History", isError: true)
        }
    }

    // MARK: - Offline Saved QR Folders CRUD & Restore

    /// Creates a new offline QR folder with a trimmed non-empty name and persists it.
    @MainActor
    @discardableResult
    func createFolder(name: String) -> QRFolder? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let folder = QRFolder(name: trimmed)
        var updatedFolders = folders
        updatedFolders.append(folder)

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            return folder
        } catch {
            postFeedback("Failed to create folder", isError: true)
            return nil
        }
    }

    /// Renames an existing saved QR folder and persists the change to disk.
    @MainActor
    func renameFolder(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = folders.firstIndex(where: { $0.id == id }) else {
            return
        }
        guard folders[index].name != trimmed else { return }

        var updatedFolders = folders
        updatedFolders[index].name = trimmed

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            postFeedback("Renamed folder to \"\(trimmed)\"")
        } catch {
            postFeedback("Failed to rename folder", isError: true)
        }
    }

    /// Deletes a saved QR folder and cleans up any unreferenced logo and thumbnail assets.
    @MainActor
    func deleteFolder(id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else {
            return
        }

        let deletedFolder = folders[index]
        var updatedFolders = folders
        updatedFolders.remove(at: index)

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            for item in deletedFolder.items {
                folderStore.deleteThumbnail(for: item.id)
            }
            pruneUnusedHistoryLogos(for: historyEntries, folders: updatedFolders)
            postFeedback("Deleted folder \"\(deletedFolder.name)\"")
        } catch {
            postFeedback("Failed to delete folder", isError: true)
        }
    }

    /// Saves the active QR code's complete payload, caption, and design snapshot into
    /// the specified folder with an optional custom title (defaulting to a smart title).
    @MainActor
    @discardableResult
    func saveCurrentQR(toFolder folderID: UUID, customTitle: String? = nil) -> QRSavedQRItem? {
        guard let folderIndex = folders.firstIndex(where: { $0.id == folderID }),
              let payloadSnapshot = currentHistoryPayloadSnapshot() else {
            return nil
        }

        let baseSnapshot = captureDesignSnapshot(includeCenterMark: true, logoAssetID: nil)
        let activeLogoImage = activeCenterImage
        var newlySavedLogoAssetID: String? = nil
        let resolvedLogoAssetID: String?

        if baseSnapshot.centerMark.type == .image, let activeLogoImage {
            if let existingID = matchingExistingLogoAssetID(for: activeLogoImage) {
                resolvedLogoAssetID = existingID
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
            captionText: captionText,
            designSnapshot: finalSnapshot
        )

        let resolvedTitle = Self.resolvedSavedQRTitle(
            customTitle: customTitle,
            entry: entry,
            fallbackTemplateTitle: selectedType.displayTitle
        )
        let now = Date()
        let savedItem = QRSavedQRItem(
            title: resolvedTitle,
            createdAt: now,
            updatedAt: now,
            entry: entry
        )

        var updatedFolders = folders
        updatedFolders[folderIndex].items.insert(savedItem, at: 0)
        let folderName = updatedFolders[folderIndex].name

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            if let cachedPNG = pngData ?? qrImage.flatMap({ QRHistoryStore.encodePNGData(from: $0) }) {
                folderStore.saveThumbnailPNG(cachedPNG, for: savedItem.id)
            }
            postFeedback("Saved to \(folderName)")
            return savedItem
        } catch {
            if let newlySavedLogoAssetID {
                historyStore.deleteLogoImage(assetID: newlySavedLogoAssetID)
            }
            postFeedback("Failed to save QR to folder", isError: true)
            return nil
        }
    }

    /// Renames a saved QR item inside a folder and persists the updated folders.
    @MainActor
    func renameSavedQR(itemID: UUID, inFolder folderID: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let folderIndex = folders.firstIndex(where: { $0.id == folderID }),
              let itemIndex = folders[folderIndex].items.firstIndex(where: { $0.id == itemID }) else {
            return
        }
        guard folders[folderIndex].items[itemIndex].title != trimmed else { return }

        var updatedFolders = folders
        updatedFolders[folderIndex].items[itemIndex].title = trimmed
        updatedFolders[folderIndex].items[itemIndex].updatedAt = Date()

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            postFeedback("Renamed to \"\(trimmed)\"")
        } catch {
            postFeedback("Failed to rename saved QR", isError: true)
        }
    }

    /// Moves a saved QR item from one folder to another and persists the change.
    @MainActor
    func moveSavedQR(itemID: UUID, from sourceFolderID: UUID, to destinationFolderID: UUID) {
        guard sourceFolderID != destinationFolderID,
              let sourceIndex = folders.firstIndex(where: { $0.id == sourceFolderID }),
              let destinationIndex = folders.firstIndex(where: { $0.id == destinationFolderID }),
              let itemIndex = folders[sourceIndex].items.firstIndex(where: { $0.id == itemID }) else {
            return
        }

        var updatedFolders = folders
        var movedItem = updatedFolders[sourceIndex].items.remove(at: itemIndex)
        movedItem.updatedAt = Date()
        updatedFolders[destinationIndex].items.insert(movedItem, at: 0)
        let destinationName = updatedFolders[destinationIndex].name

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            postFeedback("Moved to \(destinationName)")
        } catch {
            postFeedback("Failed to move saved QR", isError: true)
        }
    }

    /// Deletes a saved QR item from a folder and cleans up unused assets on disk.
    @MainActor
    func deleteSavedQR(itemID: UUID, inFolder folderID: UUID) {
        guard let folderIndex = folders.firstIndex(where: { $0.id == folderID }),
              let itemIndex = folders[folderIndex].items.firstIndex(where: { $0.id == itemID }) else {
            return
        }

        var updatedFolders = folders
        let folderName = updatedFolders[folderIndex].name
        updatedFolders[folderIndex].items.remove(at: itemIndex)

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            folderStore.deleteThumbnail(for: itemID)
            pruneUnusedHistoryLogos(for: historyEntries, folders: updatedFolders)
            postFeedback("Removed from \(folderName)")
        } catch {
            postFeedback("Failed to remove saved QR", isError: true)
        }
    }

    /// Restores a saved folder QR item into QR Code Studio with full payload & design fidelity.
    @MainActor
    func openSavedQR(_ item: QRSavedQRItem) {
        applyRestoredEntry(item.entry, actionName: "Open Saved QR")

        switch item.entry.payload {
        case .wifi(_, let encryption, _, _, _):
            if QRWiFiSecurityType.from(rawOrWireValue: encryption) == .wpa2EAP {
                postFeedback("Opened Wi-Fi QR — re-enter credentials for privacy")
            } else {
                postFeedback("Opened Wi-Fi QR — re-enter password for privacy")
            }
        case .urlOrText, .contact, .email, .phoneSMS, .event, .location, .whatsapp, .social:
            postFeedback("Opened \"\(item.title)\"")
        }
    }

    /// Returns a crisp cached or fallback-rendered `NSImage` preview for a saved QR item.
    @MainActor
    func savedQRThumbnailImage(for item: QRSavedQRItem) -> NSImage? {
        if let cached = folderStore.loadThumbnailImage(for: item.id) {
            return cached
        }
        return Self.renderFallbackPreviewImage(for: item.entry, dimension: 320)
    }

    /// Copies a saved QR item's PNG image directly to the system clipboard.
    @MainActor
    @discardableResult
    func copySavedQRPNG(_ item: QRSavedQRItem) -> Bool {
        let pngBytes: Data?
        if let cached = folderStore.loadThumbnailPNG(for: item.id) {
            pngBytes = cached
        } else if let fallback = Self.renderFallbackPreviewImage(for: item.entry, dimension: 512) {
            pngBytes = QRHistoryStore.encodePNGData(from: fallback)
        } else {
            pngBytes = nil
        }

        guard let pngBytes, let image = NSImage(data: pngBytes) else {
            return false
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(pngBytes, forType: .png)
        if let tiffData = image.tiffRepresentation {
            pasteboard.setData(tiffData, forType: .tiff)
        }
        return true
    }

    // MARK: - Internal Restore, Deduplication & Cleanup Helpers

    @MainActor
    private func applyRestoredEntry(_ entry: QRHistoryEntry, actionName: String) {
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

        performUndoableStyleMutation(actionName: actionName) {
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
    }

    @MainActor
    private func matchingExistingLogoAssetID(for image: NSImage) -> String? {
        guard let candidatePNG = QRHistoryStore.encodePNGData(from: image) else {
            return nil
        }
        let existingIDs = Set(
            historyEntries.compactMap { $0.designSnapshot.centerMark.logoAssetID }
            + folders.flatMap { $0.items.compactMap { $0.entry.designSnapshot.centerMark.logoAssetID } }
        )
        for assetID in existingIDs {
            if let existingPNG = historyStore.loadLogoPNGData(assetID: assetID),
               existingPNG == candidatePNG {
                return assetID
            }
        }
        return nil
    }

    @MainActor
    private func pruneUnusedHistoryLogos(
        for entries: [QRHistoryEntry],
        folders: [QRFolder]
    ) {
        var activeAssetIDs = Set(
            entries.compactMap { $0.designSnapshot.centerMark.logoAssetID }
        )
        for folder in folders {
            for item in folder.items {
                if let assetID = item.entry.designSnapshot.centerMark.logoAssetID {
                    activeAssetIDs.insert(assetID)
                }
            }
        }
        historyStore.pruneUnusedLogos(keeping: activeAssetIDs)
    }

    private nonisolated static func resolvedSavedQRTitle(
        customTitle: String?,
        entry: QRHistoryEntry,
        fallbackTemplateTitle: String
    ) -> String {
        if let customTitle {
            let trimmed = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }

        let caption = entry.captionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let smartDisplay = entry.displayTitle
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let rawTitle = !smartDisplay.isEmpty ? smartDisplay : (!caption.isEmpty ? caption : fallbackTemplateTitle)
        if rawTitle.count > 48 {
            return String(rawTitle.prefix(48)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return rawTitle
    }

    private nonisolated static func renderFallbackPreviewImage(
        for entry: QRHistoryEntry,
        dimension: CGFloat
    ) -> NSImage? {
        let fallbackPayload: String
        switch entry.payload {
        case .urlOrText(let content):
            fallbackPayload = content.isEmpty ? "PocketKit" : content
        case .wifi(let ssid, let encryption, let isHidden, _, _):
            let wire = QRWiFiSecurityType.from(rawOrWireValue: encryption).wireToken
            fallbackPayload = "WIFI:T:\(wire);S:\(ssid);H:\(isHidden ? "true" : "false");;"
        case .contact, .email, .phoneSMS, .event, .location, .whatsapp, .social:
            fallbackPayload = entry.displayTitle.isEmpty ? "PocketKit" : entry.displayTitle
        }

        let qrFilter = CIFilter.qrCodeGenerator()
        qrFilter.message = Data(fallbackPayload.utf8)
        qrFilter.correctionLevel = entry.designSnapshot.correctionLevel.rawValue

        guard let baseImage = qrFilter.outputImage else { return nil }

        let fg = entry.designSnapshot.foregroundColor
        let bg = entry.designSnapshot.backgroundColor
        let colorFilter = CIFilter.falseColor()
        colorFilter.inputImage = baseImage
        colorFilter.color0 = CIColor(red: fg.red, green: fg.green, blue: fg.blue, alpha: fg.alpha)
        colorFilter.color1 = entry.designSnapshot.isTransparentBackground
            ? CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            : CIColor(red: bg.red, green: bg.green, blue: bg.blue, alpha: bg.alpha)

        guard let colored = colorFilter.outputImage else { return nil }
        let extent = colored.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        let scale = max(1, (dimension / max(extent.width, extent.height)).rounded(.down))
        let scaled = colored.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }

        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: scaled.extent.width, height: scaled.extent.height)
        )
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
