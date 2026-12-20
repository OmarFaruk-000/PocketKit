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

    /// Finds an existing folder whose trimmed name matches `name` case-insensitively,
    /// optionally excluding a folder by ID (used when renaming a folder).
    @MainActor
    func existingFolder(named name: String, excluding excludedID: UUID? = nil) -> QRFolder? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        return folders.first { folder in
            if let excludedID, folder.id == excludedID {
                return false
            }
            return folder.name
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(trimmed) == .orderedSame
        }
    }

    /// Creates a new offline QR folder with a trimmed, case-insensitively unique name and persists it.
    /// Returns `nil` if the name is empty or already matches an existing folder.
    @MainActor
    @discardableResult
    func createFolder(name: String) -> QRFolder? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, existingFolder(named: trimmed) == nil else { return nil }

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

    /// Replaces an existing conflicting folder with a clean empty folder of the given trimmed name,
    /// persisting atomically and pruning any logo assets no longer referenced.
    @MainActor
    @discardableResult
    func replaceFolder(id existingFolderID: UUID, withNewName name: String) -> QRFolder? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let existingIndex = folders.firstIndex(where: { $0.id == existingFolderID }),
              existingFolder(named: trimmed, excluding: existingFolderID) == nil else {
            return nil
        }

        let replacement = QRFolder(name: trimmed)
        var updatedFolders = folders
        updatedFolders[existingIndex] = replacement

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            pruneUnusedHistoryLogos(for: historyEntries, folders: updatedFolders)
            return replacement
        } catch {
            postFeedback("Failed to replace folder", isError: true)
            return nil
        }
    }

    /// Renames an existing saved QR folder and persists the change to disk.
    /// Refuses duplicate names matching another folder case-insensitively unless confirmed via
    /// `renameFolderReplacingDuplicate(id:newName:replacingFolderID:)`.
    @MainActor
    func renameFolder(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = folders.firstIndex(where: { $0.id == id }),
              existingFolder(named: trimmed, excluding: id) == nil else {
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

    /// Removes a conflicting folder and renames `sourceID` to the trimmed `newName` in one atomic save,
    /// cleaning up any logo assets orphaned by the replaced folder.
    @MainActor
    func renameFolderReplacingDuplicate(
        id sourceID: UUID,
        newName: String,
        replacingFolderID conflictID: UUID
    ) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              sourceID != conflictID,
              let sourceIndex = folders.firstIndex(where: { $0.id == sourceID }),
              let conflictIndex = folders.firstIndex(where: { $0.id == conflictID }) else {
            return
        }

        let hasOtherConflict = folders.contains { folder in
            folder.id != sourceID
                && folder.id != conflictID
                && folder.name
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .localizedCaseInsensitiveCompare(trimmed) == .orderedSame
        }
        guard !hasOtherConflict else { return }

        var updatedFolders = folders
        updatedFolders[sourceIndex].name = trimmed
        updatedFolders.remove(at: conflictIndex)

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            pruneUnusedHistoryLogos(for: historyEntries, folders: updatedFolders)
            postFeedback("Renamed folder to \"\(trimmed)\"")
        } catch {
            postFeedback("Failed to rename folder", isError: true)
        }
    }

    /// Deletes a saved QR folder and cleans up any unreferenced logo assets.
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
            pruneUnusedHistoryLogos(for: historyEntries, folders: updatedFolders)
            postFeedback("Removed from \(folderName)")
        } catch {
            postFeedback("Failed to remove saved QR", isError: true)
        }
    }

    /// Atomically deletes multiple saved QR items from a folder in a single disk write
    /// and prunes any logo assets no longer referenced by History or Folders.
    @MainActor
    func deleteSavedQRs(itemIDs: Set<UUID>, inFolder folderID: UUID) {
        guard !itemIDs.isEmpty,
              let folderIndex = folders.firstIndex(where: { $0.id == folderID }) else {
            return
        }

        var updatedFolders = folders
        let folderName = updatedFolders[folderIndex].name
        let originalCount = updatedFolders[folderIndex].items.count
        updatedFolders[folderIndex].items.removeAll { itemIDs.contains($0.id) }
        let removedCount = originalCount - updatedFolders[folderIndex].items.count
        guard removedCount > 0 else { return }

        do {
            try folderStore.saveFolders(updatedFolders)
            folders = updatedFolders
            pruneUnusedHistoryLogos(for: historyEntries, folders: updatedFolders)
            if removedCount == 1 {
                postFeedback("Removed from \(folderName)")
            } else {
                postFeedback("Removed \(removedCount) items from \(folderName)")
            }
        } catch {
            postFeedback(
                removedCount == 1 ? "Failed to remove saved QR" : "Failed to remove saved QR codes",
                isError: true
            )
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

    /// Renders a live, full-fidelity in-memory `NSImage` preview for a saved QR item
    /// strictly from its already-redacted `QRSavedQRItem.entry` snapshot (never persisted to disk).
    @MainActor
    func savedQRThumbnailImage(for item: QRSavedQRItem) -> NSImage? {
        renderLiveSavedQR(for: item.entry, dimension: 320).image
    }

    /// Renders a saved QR item's PNG image in memory and copies it directly to the system clipboard.
    @MainActor
    @discardableResult
    func copySavedQRPNG(_ item: QRSavedQRItem) -> Bool {
        let targetDimension = max(512, min(item.entry.designSnapshot.outputDimension, 2048))
        let rendered = renderLiveSavedQR(for: item.entry, dimension: targetDimension)
        let pngBytes = rendered.pngData ?? rendered.image.flatMap { QRHistoryStore.encodePNGData(from: $0) }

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

    @MainActor
    private func renderLiveSavedQR(
        for entry: QRHistoryEntry,
        dimension: CGFloat
    ) -> (image: NSImage?, pngData: Data?) {
        let snapshot = entry.designSnapshot
        let payloadString = Self.encodedRedactedPayload(for: entry)

        let resolvedLogo: NSImage?
        switch snapshot.centerMark.type {
        case .none:
            resolvedLogo = nil
        case .image:
            if let assetID = snapshot.centerMark.logoAssetID {
                resolvedLogo = historyStore.loadLogoImage(assetID: assetID)
            } else {
                resolvedLogo = nil
            }
        case .symbol:
            resolvedLogo = Self.renderSymbolCenterImage(
                symbolName: snapshot.centerMark.symbolName,
                color: snapshot.centerMark.symbolColor.color
            )
        }

        let style = QRStyleOptions(
            moduleStyle: snapshot.moduleStyle,
            finderEyeStyle: snapshot.finderEyeStyle,
            isTransparentBackground: snapshot.isTransparentBackground,
            useGradient: snapshot.useGradient,
            gradientEndColor: snapshot.gradientEndColor.color,
            gradientDirection: snapshot.gradientDirection,
            centerBackingShape: snapshot.centerMark.backingShape,
            centerScale: snapshot.centerMark.scale,
            centerImageFitMode: snapshot.centerMark.centerImageFitMode,
            captionText: entry.captionText,
            captionPosition: snapshot.captionStyle.position,
            captionFontStyle: snapshot.captionStyle.fontStyle,
            captionWeight: snapshot.captionStyle.weight,
            captionSize: snapshot.captionStyle.size,
            captionColor: snapshot.captionStyle.useCustomColor
                ? snapshot.captionStyle.customColor.color
                : snapshot.foregroundColor.color
        )

        let generated = QRCodeService.shared.generate(
            payload: payloadString,
            correctionLevel: snapshot.correctionLevel,
            foregroundColor: snapshot.foregroundColor.color,
            backgroundColor: snapshot.backgroundColor.color,
            dimension: dimension,
            margin: CGFloat(snapshot.margin),
            logo: resolvedLogo,
            style: style,
            autoBoostErrorCorrection: snapshot.centerMark.autoBoostErrorCorrection
        )

        if let image = generated.image {
            return (image, generated.data)
        }

        let fallback = Self.renderFallbackPreviewImage(for: entry, dimension: dimension)
        return (fallback, fallback.flatMap { QRHistoryStore.encodePNGData(from: $0) })
    }

    @MainActor
    private static func renderSymbolCenterImage(symbolName: String, color: Color) -> NSImage? {
        let trimmed = symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let baseSymbol = NSImage(systemSymbolName: trimmed, accessibilityDescription: nil) else {
            return nil
        }

        let config = NSImage.SymbolConfiguration(pointSize: 96, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(color)]))
        let configured = baseSymbol.withSymbolConfiguration(config) ?? baseSymbol

        let targetSize = NSSize(width: 128, height: 128)
        let rendered = NSImage(size: targetSize)
        rendered.lockFocus()
        defer { rendered.unlockFocus() }

        let symbolSize = configured.size
        if symbolSize.width > 0, symbolSize.height > 0 {
            let scale = min(targetSize.width / symbolSize.width, targetSize.height / symbolSize.height) * 0.82
            let drawWidth = symbolSize.width * scale
            let drawHeight = symbolSize.height * scale
            let drawRect = NSRect(
                x: (targetSize.width - drawWidth) / 2,
                y: (targetSize.height - drawHeight) / 2,
                width: drawWidth,
                height: drawHeight
            )
            configured.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        return rendered
    }

    /// Encodes a `QRHistoryEntry`'s already-redacted payload snapshot into its wire QR string
    /// for in-memory live thumbnail rendering. Never includes Wi-Fi passwords or EAP identities.
    private nonisolated static func encodedRedactedPayload(for entry: QRHistoryEntry) -> String {
        switch entry.payload {
        case .urlOrText(let content):
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "PocketKit" : content

        case .wifi(let ssid, let encryption, let isHidden, let eapMethod, let eapPhase2Method):
            let security = QRWiFiSecurityType.from(rawOrWireValue: encryption)
            let escapedSSID = escapeWiFiField(ssid)
            var fields = ["T:\(security.wireToken)", "S:\(escapedSSID)"]
            if security == .wpa2EAP {
                if !eapMethod.isEmpty {
                    fields.append("E:\(escapeWiFiField(eapMethod))")
                }
                if let phase2Token = QRWiFiPhase2Method.from(rawValue: eapPhase2Method).wireToken {
                    fields.append("PH2:\(phase2Token)")
                }
            }
            fields.append("H:\(isHidden ? "true" : "false")")
            return "WIFI:\(fields.joined(separator: ";"));;"

        case .contact(let contact):
            var lines: [String] = ["BEGIN:VCARD", "VERSION:3.0"]
            let first = contact.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
            let last = contact.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
            let fullName = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
            if !first.isEmpty || !last.isEmpty {
                lines.append("N:\(escapeVCardField(last));\(escapeVCardField(first));;;")
                lines.append("FN:\(escapeVCardField(fullName))")
            }
            let org = contact.organization.trimmingCharacters(in: .whitespacesAndNewlines)
            let dept = contact.department.trimmingCharacters(in: .whitespacesAndNewlines)
            if !org.isEmpty || !dept.isEmpty {
                if dept.isEmpty {
                    lines.append("ORG:\(escapeVCardField(org))")
                } else {
                    lines.append("ORG:\(escapeVCardField(org));\(escapeVCardField(dept))")
                }
            }
            if !contact.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("TITLE:\(escapeVCardField(contact.title))")
            }
            if !contact.mobilePhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("TEL;TYPE=CELL:\(escapeVCardField(contact.mobilePhone))")
            }
            if !contact.workPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("TEL;TYPE=WORK:\(escapeVCardField(contact.workPhone))")
            }
            if !contact.homePhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("TEL;TYPE=HOME:\(escapeVCardField(contact.homePhone))")
            }
            if !contact.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("EMAIL;TYPE=INTERNET:\(escapeVCardField(contact.email))")
            }
            if !contact.website.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("URL:\(contact.website)")
            }
            let addressFields = [contact.street, contact.city, contact.state, contact.postalCode, contact.country]
            if addressFields.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                let escapedAddress = addressFields.map { escapeVCardField($0) }.joined(separator: ";")
                lines.append("ADR;TYPE=WORK:;;\(escapedAddress)")
            }
            if !contact.nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("NICKNAME:\(escapeVCardField(contact.nickname))")
            }
            if !contact.birthday.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("BDAY:\(contact.birthday)")
            }
            if !contact.linkedIn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("X-SOCIALPROFILE;type=linkedin:\(contact.linkedIn)")
            }
            if !contact.gitHub.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("X-SOCIALPROFILE;type=github:\(contact.gitHub)")
            }
            if !contact.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("NOTE:\(escapeVCardField(contact.notes))")
            }
            lines.append("END:VCARD")
            return lines.count > 3 ? lines.joined(separator: "\r\n") : "PocketKit"

        case .email(let email):
            let to = email.to.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !to.isEmpty else { return "PocketKit" }
            var queryItems: [String] = []
            if !email.cc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                queryItems.append("cc=\(percentEncodeQueryValue(email.cc))")
            }
            if !email.bcc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                queryItems.append("bcc=\(percentEncodeQueryValue(email.bcc))")
            }
            if !email.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                queryItems.append("subject=\(percentEncodeQueryValue(email.subject))")
            }
            if !email.body.isEmpty {
                queryItems.append("body=\(percentEncodeQueryValue(email.body))")
            }
            return queryItems.isEmpty ? "mailto:\(to)" : "mailto:\(to)?\(queryItems.joined(separator: "&"))"

        case .phoneSMS(let phoneSMS):
            let sanitized = sanitizePhoneNumber(phoneSMS.phoneNumber)
            guard !sanitized.isEmpty else { return "PocketKit" }
            switch phoneSMS.action {
            case .call:
                return "tel:\(sanitized)"
            case .sms:
                return "SMSTO:\(sanitized):\(phoneSMS.message)"
            }

        case .event(let event):
            let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return "PocketKit" }
            var lines: [String] = [
                "BEGIN:VCALENDAR",
                "VERSION:2.0",
                "BEGIN:VEVENT",
                "SUMMARY:\(escapeVCardField(title))"
            ]
            if event.isAllDay {
                let calendar = Calendar(identifier: .gregorian)
                let startDay = calendar.startOfDay(for: event.startDate)
                let endDay = max(startDay, calendar.startOfDay(for: event.endDate))
                let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: endDay) ?? endDay
                lines.append("DTSTART;VALUE=DATE:\(formatICalDate(startDay, allDay: true))")
                lines.append("DTEND;VALUE=DATE:\(formatICalDate(exclusiveEnd, allDay: true))")
            } else {
                let endDate = max(event.startDate, event.endDate)
                lines.append("DTSTART:\(formatICalDate(event.startDate, allDay: false))")
                lines.append("DTEND:\(formatICalDate(endDate, allDay: false))")
            }
            if !event.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("LOCATION:\(escapeVCardField(event.location))")
            }
            if !event.eventDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("DESCRIPTION:\(escapeVCardField(event.eventDescription))")
            }
            lines.append("END:VEVENT")
            lines.append("END:VCALENDAR")
            return lines.joined(separator: "\r\n")

        case .location(let location):
            let lat = location.latitude.trimmingCharacters(in: .whitespacesAndNewlines)
            let lon = location.longitude.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !lat.isEmpty, !lon.isEmpty else { return "PocketKit" }
            let label = location.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let encodedLabel = percentEncodeQueryValue(label)
            switch location.format {
            case .googleMaps:
                return label.isEmpty
                    ? "https://maps.google.com/?q=\(lat),\(lon)"
                    : "https://maps.google.com/?q=\(lat),\(lon)(\(encodedLabel))"
            case .appleMaps:
                return label.isEmpty
                    ? "https://maps.apple.com/?ll=\(lat),\(lon)"
                    : "https://maps.apple.com/?ll=\(lat),\(lon)&q=\(encodedLabel)"
            case .geoURI:
                return label.isEmpty
                    ? "geo:\(lat),\(lon)"
                    : "geo:\(lat),\(lon)?q=\(lat),\(lon)(\(encodedLabel))"
            }

        case .whatsapp(let whatsapp):
            var digits = whatsapp.phoneNumber.filter(\.isNumber)
            if digits.hasPrefix("00"), digits.count > 2 {
                digits.removeFirst(2)
            }
            guard !digits.isEmpty else { return "PocketKit" }
            if whatsapp.message.isEmpty {
                return "https://wa.me/\(digits)"
            }
            return "https://wa.me/\(digits)?text=\(percentEncodeQueryValue(whatsapp.message))"

        case .social(let social):
            let handle = social.handle.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "@/"))
            guard !handle.isEmpty else { return "PocketKit" }
            switch social.platform {
            case .linkedin: return "https://www.linkedin.com/in/\(handle)"
            case .github: return "https://github.com/\(handle)"
            case .instagram: return "https://www.instagram.com/\(handle)"
            case .x: return "https://x.com/\(handle)"
            case .threads: return "https://www.threads.com/@\(handle)"
            case .reddit: return "https://www.reddit.com/user/\(handle)"
            case .youtube: return "https://www.youtube.com/@\(handle)"
            case .facebook: return "https://www.facebook.com/\(handle)"
            case .telegram: return "https://t.me/\(handle)"
            }
        }
    }

    private nonisolated static func escapeWiFiField(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: ":", with: "\\:")
    }

    private nonisolated static func escapeVCardField(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
    }

    private nonisolated static func percentEncodeQueryValue(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+#()")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private nonisolated static func sanitizePhoneNumber(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasLeadingPlus = trimmed.hasPrefix("+")
        let digits = trimmed.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        return hasLeadingPlus ? "+\(digits)" : digits
    }

    private nonisolated static func formatICalDate(_ date: Date, allDay: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        if allDay {
            formatter.timeZone = .current
            formatter.dateFormat = "yyyyMMdd"
        } else {
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        }
        return formatter.string(from: date)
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
