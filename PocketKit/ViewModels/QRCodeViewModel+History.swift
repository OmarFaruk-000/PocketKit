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

        let logoPersistenceFailed = baseSnapshot.centerMark.type == .image
            && activeLogoImage != nil
            && resolvedLogoAssetID == nil
        var finalSnapshot = captureDesignSnapshot(
            includeCenterMark: true,
            logoAssetID: resolvedLogoAssetID
        )
        if logoPersistenceFailed {
            finalSnapshot.centerMark.type = .none
            finalSnapshot.centerMark.logoAssetID = nil
        }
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
            let security = QRWiFiSecurityType.from(rawOrWireValue: encryption, hasPassword: false)
            switch security {
            case .none:
                postFeedback("Restored Wi-Fi QR from History")
            case .wpa2EAP:
                postFeedback("Restored Wi-Fi QR — re-enter credentials for privacy")
            default:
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
            if folders.isEmpty,
               !historyStore.hasQuarantinedCorruptBackups(),
               !folderStore.hasQuarantinedCorruptBackups() {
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

        let logoPersistenceFailed = baseSnapshot.centerMark.type == .image
            && activeLogoImage != nil
            && resolvedLogoAssetID == nil
        var finalSnapshot = captureDesignSnapshot(
            includeCenterMark: true,
            logoAssetID: resolvedLogoAssetID
        )
        if logoPersistenceFailed {
            finalSnapshot.centerMark.type = .none
            finalSnapshot.centerMark.logoAssetID = nil
        }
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
            if logoPersistenceFailed {
                postFeedback("Saved to \(folderName) (custom logo couldn't be saved)", isError: true)
            } else {
                postFeedback("Saved to \(folderName)")
            }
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
            let security = QRWiFiSecurityType.from(rawOrWireValue: encryption, hasPassword: false)
            switch security {
            case .none:
                postFeedback("Opened \"\(item.title)\"")
            case .wpa2EAP:
                postFeedback("Opened Wi-Fi QR — re-enter credentials for privacy")
            default:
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

    /// Renders a saved folder QR thumbnail off the main actor using only matrix extraction
    /// and CoreGraphics rasterization (skipping unused PNG encoding and SVG serialization).
    @MainActor
    func renderSavedQRThumbnailAsync(
        for item: QRSavedQRItem,
        dimension: CGFloat = 320
    ) async -> NSImage? {
        let entry = item.entry
        let snapshot = entry.designSnapshot
        let payloadString = Self.encodedRedactedPayload(for: entry)

        let resolvedLogo: NSImage?
        let centerSymbolName: String?
        switch snapshot.centerMark.type {
        case .none:
            resolvedLogo = nil
            centerSymbolName = nil
        case .image:
            if let assetID = snapshot.centerMark.logoAssetID {
                resolvedLogo = historyStore.loadLogoImage(assetID: assetID)
            } else {
                resolvedLogo = nil
            }
            centerSymbolName = nil
        case .symbol:
            resolvedLogo = nil
            let trimmedSymbol = snapshot.centerMark.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
            centerSymbolName = trimmedSymbol.isEmpty ? nil : trimmedSymbol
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
            centerSymbolName: centerSymbolName,
            centerImageFitMode: snapshot.centerMark.centerImageFitMode,
            captionText: entry.captionText,
            captionPosition: snapshot.captionStyle.position,
            captionFontStyle: snapshot.captionStyle.fontStyle,
            captionWeight: snapshot.captionStyle.weight,
            captionSize: snapshot.captionStyle.size,
            useCustomCaptionColor: snapshot.captionStyle.useCustomColor,
            captionColor: snapshot.captionStyle.customColor.color
        )

        if let job = QRCodeService.shared.prepareRenderJob(
            payload: payloadString,
            correctionLevel: snapshot.correctionLevel,
            foregroundColor: snapshot.foregroundColor.color,
            backgroundColor: snapshot.backgroundColor.color,
            dimension: dimension,
            margin: CGFloat(snapshot.margin),
            logo: resolvedLogo,
            style: style,
            autoBoostErrorCorrection: snapshot.centerMark.autoBoostErrorCorrection
        ) {
            let workerTask = Task.detached(priority: .utility) { () -> CGImage? in
                guard !Task.isCancelled else { return nil }
                let matrix = QRCodeService.extractPDFQRMatrix(
                    payload: job.payload,
                    correctionLevel: job.correctionLevel,
                    hasCenterMark: job.centerMark != nil,
                    autoBoostErrorCorrection: job.autoBoostErrorCorrection
                )
                guard !Task.isCancelled, !matrix.isEmpty else { return nil }
                return QRCodeService.renderCGImageCore(
                    matrix: matrix,
                    foregroundRGBA: job.foregroundRGBA,
                    backgroundRGBA: job.backgroundRGBA,
                    gradientEndRGBA: job.gradientEndRGBA,
                    captionRGBA: job.captionRGBA,
                    pixelDimension: job.pixelDimension,
                    margin: job.margin,
                    centerMark: job.centerMark,
                    caption: job.caption,
                    style: job.style,
                    geometry: job.geometry
                )
            }

            let cgImage = await withTaskCancellationHandler {
                await workerTask.value
            } onCancel: {
                workerTask.cancel()
            }

            guard !Task.isCancelled else { return nil }
            if let cgImage {
                return NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: cgImage.width, height: cgImage.height)
                )
            }
        }

        guard !Task.isCancelled else { return nil }
        return Self.renderFallbackPreviewImage(for: entry, dimension: dimension)
    }

    /// Renders a saved QR item's PNG image in memory (skipping unused SVG serialization)
    /// and copies it directly to the system clipboard.
    /// Returns `false` for password-redacted Wi-Fi items so credential-stripped QR codes
    /// are never silently copied to the clipboard.
    @MainActor
    @discardableResult
    func copySavedQRPNG(_ item: QRSavedQRItem) -> Bool {
        guard !item.entry.isWiFiPasswordRedacted else {
            return false
        }

        let targetDimension = CGFloat(max(512.0, min(item.entry.designSnapshot.outputDimension, 2048.0)))
        let entry = item.entry
        let snapshot = entry.designSnapshot
        let payloadString = Self.encodedRedactedPayload(for: entry)

        let resolvedLogo: NSImage?
        let centerSymbolName: String?
        switch snapshot.centerMark.type {
        case .none:
            resolvedLogo = nil
            centerSymbolName = nil
        case .image:
            if let assetID = snapshot.centerMark.logoAssetID {
                resolvedLogo = historyStore.loadLogoImage(assetID: assetID)
            } else {
                resolvedLogo = nil
            }
            centerSymbolName = nil
        case .symbol:
            resolvedLogo = nil
            let trimmedSymbol = snapshot.centerMark.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
            centerSymbolName = trimmedSymbol.isEmpty ? nil : trimmedSymbol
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
            centerSymbolName: centerSymbolName,
            centerImageFitMode: snapshot.centerMark.centerImageFitMode,
            captionText: entry.captionText,
            captionPosition: snapshot.captionStyle.position,
            captionFontStyle: snapshot.captionStyle.fontStyle,
            captionWeight: snapshot.captionStyle.weight,
            captionSize: snapshot.captionStyle.size,
            useCustomCaptionColor: snapshot.captionStyle.useCustomColor,
            captionColor: snapshot.captionStyle.customColor.color
        )

        var renderedImage: NSImage?
        if let job = QRCodeService.shared.prepareRenderJob(
            payload: payloadString,
            correctionLevel: snapshot.correctionLevel,
            foregroundColor: snapshot.foregroundColor.color,
            backgroundColor: snapshot.backgroundColor.color,
            dimension: targetDimension,
            margin: CGFloat(snapshot.margin),
            logo: resolvedLogo,
            style: style,
            autoBoostErrorCorrection: snapshot.centerMark.autoBoostErrorCorrection
        ) {
            let matrix = QRCodeService.extractPDFQRMatrix(
                payload: job.payload,
                correctionLevel: job.correctionLevel,
                hasCenterMark: job.centerMark != nil,
                autoBoostErrorCorrection: job.autoBoostErrorCorrection
            )
            if !matrix.isEmpty,
               let cgImage = QRCodeService.renderCGImageCore(
                   matrix: matrix,
                   foregroundRGBA: job.foregroundRGBA,
                   backgroundRGBA: job.backgroundRGBA,
                   gradientEndRGBA: job.gradientEndRGBA,
                   captionRGBA: job.captionRGBA,
                   pixelDimension: job.pixelDimension,
                   margin: job.margin,
                   centerMark: job.centerMark,
                   caption: job.caption,
                   style: job.style,
                   geometry: job.geometry
               ) {
                renderedImage = NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: cgImage.width, height: cgImage.height)
                )
            }
        }

        guard let imageToCopy = renderedImage,
              let pngBytes = QRHistoryStore.encodePNGData(from: imageToCopy),
              let image = NSImage(data: pngBytes) else {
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

    /// Asynchronously renders a saved QR item's PNG image off the MainActor and copies it to the clipboard.
    /// Returns `false` for password-redacted Wi-Fi items or if QR rendering fails (never copies a fallback placeholder).
    @MainActor
    @discardableResult
    func copySavedQRPNGAsync(_ item: QRSavedQRItem) async -> Bool {
        guard !item.entry.isWiFiPasswordRedacted else {
            return false
        }

        let targetDimension = CGFloat(max(512.0, min(item.entry.designSnapshot.outputDimension, 2048.0)))
        let entry = item.entry
        let snapshot = entry.designSnapshot
        let payloadString = Self.encodedRedactedPayload(for: entry)

        let resolvedLogo: NSImage?
        let centerSymbolName: String?
        switch snapshot.centerMark.type {
        case .none:
            resolvedLogo = nil
            centerSymbolName = nil
        case .image:
            if let assetID = snapshot.centerMark.logoAssetID {
                resolvedLogo = historyStore.loadLogoImage(assetID: assetID)
            } else {
                resolvedLogo = nil
            }
            centerSymbolName = nil
        case .symbol:
            resolvedLogo = nil
            let trimmedSymbol = snapshot.centerMark.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
            centerSymbolName = trimmedSymbol.isEmpty ? nil : trimmedSymbol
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
            centerSymbolName: centerSymbolName,
            centerImageFitMode: snapshot.centerMark.centerImageFitMode,
            captionText: entry.captionText,
            captionPosition: snapshot.captionStyle.position,
            captionFontStyle: snapshot.captionStyle.fontStyle,
            captionWeight: snapshot.captionStyle.weight,
            captionSize: snapshot.captionStyle.size,
            useCustomCaptionColor: snapshot.captionStyle.useCustomColor,
            captionColor: snapshot.captionStyle.customColor.color
        )

        guard let job = QRCodeService.shared.prepareRenderJob(
            payload: payloadString,
            correctionLevel: snapshot.correctionLevel,
            foregroundColor: snapshot.foregroundColor.color,
            backgroundColor: snapshot.backgroundColor.color,
            dimension: targetDimension,
            margin: CGFloat(snapshot.margin),
            logo: resolvedLogo,
            style: style,
            autoBoostErrorCorrection: snapshot.centerMark.autoBoostErrorCorrection
        ) else {
            return false
        }

        let workerTask = Task.detached(priority: .userInitiated) { () -> Data? in
            guard !Task.isCancelled else { return nil }
            let matrix = QRCodeService.extractPDFQRMatrix(
                payload: job.payload,
                correctionLevel: job.correctionLevel,
                hasCenterMark: job.centerMark != nil,
                autoBoostErrorCorrection: job.autoBoostErrorCorrection
            )
            guard !Task.isCancelled, !matrix.isEmpty,
                  let cgImage = QRCodeService.renderCGImageCore(
                      matrix: matrix,
                      foregroundRGBA: job.foregroundRGBA,
                      backgroundRGBA: job.backgroundRGBA,
                      gradientEndRGBA: job.gradientEndRGBA,
                      captionRGBA: job.captionRGBA,
                      pixelDimension: job.pixelDimension,
                      margin: job.margin,
                      centerMark: job.centerMark,
                      caption: job.caption,
                      style: job.style,
                      geometry: job.geometry
                  ) else {
                return nil
            }
            guard !Task.isCancelled else { return nil }
            return QRCodeService.encodePNGData(from: cgImage)
        }

        let pngBytes = await withTaskCancellationHandler {
            await workerTask.value
        } onCancel: {
            workerTask.cancel()
        }

        guard !Task.isCancelled,
              let pngBytes,
              let image = NSImage(data: pngBytes) else {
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
            locationMapFocusNonce &+= 1

        case .whatsapp(let whatsapp):
            selectedType = .whatsapp
            applyWhatsAppPayload(whatsapp)

        case .social(let social):
            selectedType = .social
            applySocialPayload(social)
        }

        performUndoableStyleMutation(actionName: actionName, trackCaptionText: true) {
            captionText = entry.captionText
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
        guard !historyStore.hasQuarantinedCorruptBackups(),
              !folderStore.hasQuarantinedCorruptBackups() else {
            return
        }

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
        let centerSymbolName: String?
        switch snapshot.centerMark.type {
        case .none:
            resolvedLogo = nil
            centerSymbolName = nil
        case .image:
            if let assetID = snapshot.centerMark.logoAssetID {
                resolvedLogo = historyStore.loadLogoImage(assetID: assetID)
            } else {
                resolvedLogo = nil
            }
            centerSymbolName = nil
        case .symbol:
            resolvedLogo = nil
            let trimmedSymbol = snapshot.centerMark.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
            centerSymbolName = trimmedSymbol.isEmpty ? nil : trimmedSymbol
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
            centerSymbolName: centerSymbolName,
            centerImageFitMode: snapshot.centerMark.centerImageFitMode,
            captionText: entry.captionText,
            captionPosition: snapshot.captionStyle.position,
            captionFontStyle: snapshot.captionStyle.fontStyle,
            captionWeight: snapshot.captionStyle.weight,
            captionSize: snapshot.captionStyle.size,
            useCustomCaptionColor: snapshot.captionStyle.useCustomColor,
            captionColor: snapshot.captionStyle.customColor.color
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

    /// Encodes a `QRHistoryEntry`'s already-redacted payload snapshot into its wire QR string
    /// for in-memory live thumbnail rendering. Never includes Wi-Fi passwords or EAP identities.
    private nonisolated static func encodedRedactedPayload(for entry: QRHistoryEntry) -> String {
        switch entry.payload {
        case .urlOrText(let content):
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "PocketKit" : content

        case .wifi(let ssid, let encryption, let isHidden, let eapMethod, let eapPhase2Method):
            let security = QRWiFiSecurityType.from(rawOrWireValue: encryption)
            let escapedSSID = QRCodeService.escapeWifiString(ssid.trimmingCharacters(in: .whitespacesAndNewlines))
            var fields = ["T:\(security.wireToken)", "S:\(escapedSSID)"]
            if security == .wpa2EAP {
                if !eapMethod.isEmpty {
                    fields.append("E:\(QRCodeService.escapeWifiString(eapMethod))")
                }
                if let phase2Token = QRWiFiPhase2Method.from(rawValue: eapPhase2Method).wireToken {
                    fields.append("PH2:\(phase2Token)")
                }
            }
            fields.append("H:\(isHidden ? "true" : "false")")
            return "WIFI:\(fields.joined(separator: ";"));;"

        case .contact(let contact):
            return Self.encodeVCardPayload(contact, fallbackIfEmpty: "PocketKit")

        case .email(let email):
            let encoded = QRCodeService.encodeEmailPayload(email)
            return encoded.isEmpty ? "PocketKit" : encoded

        case .phoneSMS(let phoneSMS):
            let encoded = QRCodeService.encodePhoneSMSPayload(phoneSMS)
            return encoded.isEmpty ? "PocketKit" : encoded

        case .event(let event):
            let encoded = QRCodeService.encodeEventPayload(event)
            return encoded.isEmpty ? "PocketKit" : encoded

        case .location(let location):
            let encoded = QRCodeService.encodeLocationPayload(location)
            return encoded.isEmpty ? "PocketKit" : encoded

        case .whatsapp(let whatsapp):
            let encoded = QRCodeService.encodeWhatsAppPayload(whatsapp)
            return encoded.isEmpty ? "PocketKit" : encoded

        case .social(let social):
            let encoded = QRCodeService.encodeSocialPayload(social)
            return encoded.isEmpty ? "PocketKit" : encoded
        }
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
