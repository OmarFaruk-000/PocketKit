//
//  QRCodeViewModel+Presets.swift
//  PocketKit
//

import Foundation
import AppKit

extension QRCodeViewModel {
    // MARK: - Custom Style Presets

    /// Opens the "Save Style Preset" popover (triggered by `+ Save Style` or `File → Save QR Style Preset...`).
    @MainActor
    func presentSavePresetSheet() {
        resignActiveTextFieldFocusIfNeeded()
        isSavePresetSheetPresented = true
    }

    /// Saves the active QR visual styling as a reusable custom preset on disk.
    /// When `includeCenterMark` is `true` and a custom center image is active,
    /// writes the logo externally to `PresetLogos/<logoAssetID>.png` rather than
    /// embedding Base64 data in `presets.json`.
    @MainActor
    func saveCurrentStyleAsPreset(name: String, includeCenterMark: Bool) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        var savedLogoAssetID: String? = nil
        if includeCenterMark, centerMarkType == .image, let customLogo = activeCenterImage {
            guard let assetID = presetStore.saveLogoImage(customLogo) else {
                postFeedback("Failed to save preset logo", isError: true)
                return
            }
            savedLogoAssetID = assetID
        }

        let snapshot = captureDesignSnapshot(
            includeCenterMark: includeCenterMark,
            logoAssetID: savedLogoAssetID
        )
        let preset = QRStylePreset(
            name: trimmedName,
            includesCenterMark: includeCenterMark,
            snapshot: snapshot
        )

        var updatedPresets = customPresets
        updatedPresets.insert(preset, at: 0)

        do {
            try presetStore.savePresets(updatedPresets)
            customPresets = updatedPresets
            postFeedback("Saved Preset \"\(trimmedName)\"")
        } catch {
            if let savedLogoAssetID {
                presetStore.deleteLogoImage(assetID: savedLogoAssetID)
            }
            postFeedback("Failed to save preset", isError: true)
        }
    }

    /// Applies a saved custom preset inside a single undoable style mutation (`⌘Z` reverts cleanly),
    /// strictly preserving user QR payload, `captionText`, and (when `preset.includesCenterMark == false`)
    /// the user's active center mark.
    @MainActor
    func applyCustomPreset(_ preset: QRStylePreset) {
        resignActiveTextFieldFocusIfNeeded()

        let resolvedLogo: NSImage?
        if preset.includesCenterMark,
           preset.snapshot.centerMark.type == .image,
           let assetID = preset.snapshot.centerMark.logoAssetID {
            resolvedLogo = presetStore.loadLogoImage(assetID: assetID)
        } else {
            resolvedLogo = nil
        }

        let isMissingPresetLogo = preset.includesCenterMark
            && preset.snapshot.centerMark.type == .image
            && preset.snapshot.centerMark.logoAssetID != nil
            && resolvedLogo == nil

        var effectiveSnapshot = preset.snapshot
        if isMissingPresetLogo {
            effectiveSnapshot.centerMark.type = .none
            effectiveSnapshot.centerMark.logoAssetID = nil
        }

        performUndoableStyleMutation(actionName: "Apply Preset \(preset.name)") {
            applyDesignSnapshot(
                effectiveSnapshot,
                includeCenterMark: preset.includesCenterMark,
                resolvedLogoImage: resolvedLogo
            )
        }

        if isMissingPresetLogo {
            postFeedback("Applied \"\(preset.name)\" (custom logo file missing)", isError: true)
        } else {
            postFeedback("Applied \"\(preset.name)\"")
        }
    }

    /// Renames an existing custom preset and persists the updated list.
    @MainActor
    func renameCustomPreset(id: UUID, newName: String) {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let index = customPresets.firstIndex(where: { $0.id == id }) else {
            return
        }

        guard customPresets[index].name != trimmedName else { return }

        var updatedPresets = customPresets
        updatedPresets[index].name = trimmedName

        do {
            try presetStore.savePresets(updatedPresets)
            customPresets = updatedPresets
            postFeedback("Renamed Preset to \"\(trimmedName)\"")
        } catch {
            postFeedback("Failed to rename preset", isError: true)
        }
    }

    /// Deletes a custom preset, persists the updated list, and removes its external
    /// logo PNG file from `PresetLogos/` if no other preset shares that `logoAssetID`.
    @MainActor
    func deleteCustomPreset(id: UUID) {
        guard let index = customPresets.firstIndex(where: { $0.id == id }) else {
            return
        }

        let removed = customPresets[index]
        var updatedPresets = customPresets
        updatedPresets.remove(at: index)

        do {
            try presetStore.savePresets(updatedPresets)
            customPresets = updatedPresets

            if let assetID = removed.snapshot.centerMark.logoAssetID {
                let isShared = updatedPresets.contains {
                    $0.snapshot.centerMark.logoAssetID == assetID
                }
                if !isShared {
                    presetStore.deleteLogoImage(assetID: assetID)
                }
            }

            postFeedback("Deleted Preset")
        } catch {
            postFeedback("Failed to delete preset", isError: true)
        }
    }
}
