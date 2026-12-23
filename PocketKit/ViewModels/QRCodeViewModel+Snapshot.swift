//
//  QRCodeViewModel+Snapshot.swift
//  PocketKit
//

import Foundation
import SwiftUI
import AppKit

extension QRCodeViewModel {
    // MARK: - Design Snapshot Bridge

    /// Captures the active QR visual styling along with the active mode's center mark
    /// and caption visual style into a versioned, forward-compatible `QRDesignSnapshot`.
    /// User-entered payload and caption text are intentionally excluded.
    @MainActor
    func captureDesignSnapshot(
        for mode: QRType? = nil,
        includeCenterMark: Bool = true,
        logoAssetID: String? = nil
    ) -> QRDesignSnapshot {
        let targetMode = mode ?? selectedType
        let centerMarkSnapshot: QRCenterMarkStyleSnapshot
        if includeCenterMark {
            let markConfig = centerMarkConfig(for: targetMode)
            centerMarkSnapshot = QRCenterMarkStyleSnapshot(
                type: markConfig.type,
                symbolName: markConfig.symbolPreset.symbolName,
                symbolColor: QRColorRGBA(color: foregroundColor, fallback: .black),
                backingShape: markConfig.backingShape,
                scale: markConfig.scale,
                autoBoostErrorCorrection: autoBoostErrorCorrectionForCenterMark,
                centerImageFitMode: markConfig.imageFitMode,
                logoAssetID: markConfig.type == .image ? logoAssetID : nil
            )
        } else {
            centerMarkSnapshot = .default
        }

        let caption = captionConfig(for: targetMode)
        let captionStyleSnapshot = QRCaptionStyleSnapshot(
            position: caption.position,
            fontStyle: caption.fontStyle,
            weight: caption.weight,
            size: caption.size,
            useCustomColor: caption.useCustomColor,
            customColor: QRColorRGBA(color: caption.color, fallback: .black)
        )

        return QRDesignSnapshot(
            schemaVersion: QRDesignSnapshot.currentSchemaVersion,
            foregroundColor: QRColorRGBA(color: foregroundColor, fallback: .black),
            backgroundColor: QRColorRGBA(color: backgroundColor, fallback: .white),
            isTransparentBackground: isTransparentBackground,
            useGradient: useGradient,
            gradientEndColor: QRColorRGBA(color: gradientEndColor, fallback: .defaultGradientEnd),
            gradientDirection: gradientDirection,
            moduleStyle: moduleStyle,
            finderEyeStyle: finderEyeStyle,
            correctionLevel: storedCorrectionLevel,
            outputDimension: Double(outputDimension),
            margin: Double(margin),
            centerMark: centerMarkSnapshot,
            captionStyle: captionStyleSnapshot
        )
    }

    /// Applies a `QRDesignSnapshot` to the view model in a single batched pass.
    ///
    /// - Parameters:
    ///   - snapshot: The visual design snapshot to apply.
    ///   - mode: Optional target mode for per-mode center mark and caption settings; defaults to `selectedType`.
    ///   - includeCenterMark: When `true`, updates the target mode's center mark settings
    ///     and auto-boost error correction toggle; when `false`, preserves the existing
    ///     center mark untouched.
    ///   - resolvedLogoImage: Optional logo image resolved externally from `logoAssetID`.
    ///     Applied only when `includeCenterMark == true` and `snapshot.centerMark.type == .image`.
    ///
    /// Never overwrites user payload fields or user-entered caption text, and triggers
    /// a single clean QR regeneration pass after all properties are updated.
    @MainActor
    func applyDesignSnapshot(
        _ snapshot: QRDesignSnapshot,
        for mode: QRType? = nil,
        includeCenterMark: Bool = true,
        resolvedLogoImage: NSImage? = nil
    ) {
        let targetMode = mode ?? selectedType
        let wasSuppressing = isSuppressingGeneration
        isSuppressingGeneration = true

        foregroundColor = snapshot.foregroundColor.color
        backgroundColor = snapshot.backgroundColor.color
        isTransparentBackground = snapshot.isTransparentBackground
        useGradient = snapshot.useGradient
        gradientEndColor = snapshot.gradientEndColor.color
        gradientDirection = snapshot.gradientDirection
        moduleStyle = snapshot.moduleStyle
        finderEyeStyle = snapshot.finderEyeStyle
        storedCorrectionLevel = snapshot.correctionLevel
        outputDimension = CGFloat(snapshot.outputDimension)
        margin = CGFloat(snapshot.margin)

        var caption = captionConfig(for: targetMode)
        caption.position = snapshot.captionStyle.position
        caption.fontStyle = snapshot.captionStyle.fontStyle
        caption.weight = snapshot.captionStyle.weight
        caption.size = QRStyleOptions.clampedCaptionSize(snapshot.captionStyle.size)
        caption.useCustomColor = snapshot.captionStyle.useCustomColor
        caption.color = snapshot.captionStyle.customColor.color
        captionByMode[targetMode] = caption

        if includeCenterMark {
            var mark = centerMarkConfig(for: targetMode)
            mark.type = snapshot.centerMark.type
            mark.symbolPreset = QRCenterSymbolPreset(rawValue: snapshot.centerMark.symbolName)
                ?? Self.defaultSymbolPreset(for: targetMode)
            mark.backingShape = snapshot.centerMark.backingShape
            mark.scale = QRStyleOptions.clampedCenterScale(snapshot.centerMark.scale)
            mark.imageFitMode = snapshot.centerMark.centerImageFitMode

            switch snapshot.centerMark.type {
            case .image:
                if let resolvedLogoImage {
                    mark.customImage = resolvedLogoImage
                } else if snapshot.centerMark.logoAssetID != nil {
                    // Snapshot referenced an external logo asset that was not resolved;
                    // clear any unrelated in-memory image rather than showing a stale logo.
                    mark.customImage = nil
                }
            case .none, .symbol:
                break
            }

            centerMarkByMode[targetMode] = mark
            autoBoostErrorCorrectionForCenterMark = snapshot.centerMark.autoBoostErrorCorrection
        }

        isSuppressingGeneration = wasSuppressing
        if !wasSuppressing {
            generateQRCode()
        }
    }

    /// Resets core visual styling and caption visual styling to factory defaults
    /// (`QRDesignSnapshot.default`) without erasing the user's payload, caption text,
    /// or custom uploaded center logo.
    @MainActor
    func resetVisualStyleToDefaults() {
        applyDesignSnapshot(.default, includeCenterMark: false)
    }

    /// Returns `true` when core visual styling and the active mode's caption visual
    /// styling match `QRDesignSnapshot.default`, ignoring user payload, caption text,
    /// and center mark settings. Uses small sRGB/float tolerances so `Color` <-> `Double`
    /// conversion precision never reports a false diff after resetting to defaults.
    @MainActor
    var hasDefaultVisualStyle: Bool {
        let current = captureDesignSnapshot(includeCenterMark: false)
        let defaults = QRDesignSnapshot.default
        let colorTolerance = 0.0005
        let scalarTolerance = 0.0001

        func colorsMatch(_ lhs: QRColorRGBA, _ rhs: QRColorRGBA) -> Bool {
            abs(lhs.red - rhs.red) <= colorTolerance
                && abs(lhs.green - rhs.green) <= colorTolerance
                && abs(lhs.blue - rhs.blue) <= colorTolerance
                && abs(lhs.alpha - rhs.alpha) <= colorTolerance
        }

        guard colorsMatch(current.foregroundColor, defaults.foregroundColor),
              colorsMatch(current.backgroundColor, defaults.backgroundColor),
              current.isTransparentBackground == defaults.isTransparentBackground,
              current.useGradient == defaults.useGradient,
              colorsMatch(current.gradientEndColor, defaults.gradientEndColor),
              current.gradientDirection == defaults.gradientDirection,
              current.moduleStyle == defaults.moduleStyle,
              current.finderEyeStyle == defaults.finderEyeStyle,
              current.correctionLevel == defaults.correctionLevel,
              abs(current.outputDimension - defaults.outputDimension) <= scalarTolerance,
              abs(current.margin - defaults.margin) <= scalarTolerance else {
            return false
        }

        let caption = current.captionStyle
        let defaultCaption = defaults.captionStyle
        return caption.position == defaultCaption.position
            && caption.fontStyle == defaultCaption.fontStyle
            && caption.weight == defaultCaption.weight
            && abs(caption.size - defaultCaption.size) <= scalarTolerance
            && caption.useCustomColor == defaultCaption.useCustomColor
            && colorsMatch(caption.customColor, defaultCaption.customColor)
    }
}
