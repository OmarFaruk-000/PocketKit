//
//  QRDesignSnapshot.swift
//  PocketKit
//

import Foundation
import SwiftUI
import AppKit
import CoreGraphics

// MARK: - Lossless sRGB Color Snapshot

/// Lightweight, version-stable sRGB RGBA color representation (`0...1` per channel)
/// with safe conversion helpers to and from `NSColor` and SwiftUI `Color`.
struct QRColorRGBA: Sendable, Codable, Equatable, Hashable {
    nonisolated static let black = QRColorRGBA(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
    nonisolated static let white = QRColorRGBA(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    nonisolated static let defaultGradientEnd = QRColorRGBA(red: 0.16, green: 0.35, blue: 0.78, alpha: 1.0)

    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    nonisolated static func clampedComponent(_ value: Double, default defaultValue: Double = 0.0) -> Double {
        guard value.isFinite else { return defaultValue }
        return min(max(value, 0.0), 1.0)
    }

    nonisolated init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = Self.clampedComponent(red)
        self.green = Self.clampedComponent(green)
        self.blue = Self.clampedComponent(blue)
        self.alpha = Self.clampedComponent(alpha, default: 1.0)
    }

    /// Safely converts any `NSColor` (including dynamic/system/catalog colors) into
    /// sRGB RGBA components, falling back to `fallback` if conversion is unavailable.
    nonisolated init(nsColor: NSColor, fallback: QRColorRGBA = .black) {
        if let srgb = nsColor.usingColorSpace(.sRGB) {
            self.init(
                red: Double(srgb.redComponent),
                green: Double(srgb.greenComponent),
                blue: Double(srgb.blueComponent),
                alpha: Double(srgb.alphaComponent)
            )
            return
        }

        if let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = nsColor.cgColor.converted(to: srgbSpace, intent: .defaultIntent, options: nil),
           let components = converted.components,
           components.count >= 3 {
            let alphaComponent = components.count >= 4 ? Double(components[3]) : Double(converted.alpha)
            self.init(
                red: Double(components[0]),
                green: Double(components[1]),
                blue: Double(components[2]),
                alpha: alphaComponent
            )
            return
        }

        self = fallback
    }

    /// Safely converts a SwiftUI `Color` into sRGB RGBA components.
    nonisolated init(color: Color, fallback: QRColorRGBA = .black) {
        self.init(nsColor: NSColor(color), fallback: fallback)
    }

    /// Lossless sRGB `NSColor` representation.
    nonisolated var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }

    /// Lossless sRGB SwiftUI `Color` representation.
    nonisolated var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    private enum CodingKeys: String, CodingKey {
        case red
        case green
        case blue
        case alpha
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let r = try container.decodeIfPresent(Double.self, forKey: .red) ?? 0.0
        let g = try container.decodeIfPresent(Double.self, forKey: .green) ?? 0.0
        let b = try container.decodeIfPresent(Double.self, forKey: .blue) ?? 0.0
        let a = try container.decodeIfPresent(Double.self, forKey: .alpha) ?? 1.0
        self.init(red: r, green: g, blue: b, alpha: a)
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(red, forKey: .red)
        try container.encode(green, forKey: .green)
        try container.encode(blue, forKey: .blue)
        try container.encode(alpha, forKey: .alpha)
    }
}

// MARK: - Center Mark Style Snapshot

/// Codable styling snapshot for the QR center mark.
/// References custom logos strictly via an external UUID (`logoAssetID`) and never
/// embeds raw image bytes or Base64 payloads inside JSON.
struct QRCenterMarkStyleSnapshot: Sendable, Codable, Equatable {
    nonisolated static let defaultScale: Double = 0.20
    nonisolated static let scaleRange: ClosedRange<Double> = 0.12...0.26
    nonisolated static let `default` = QRCenterMarkStyleSnapshot()

    var type: QRCenterMarkType
    var symbolName: String
    var symbolColor: QRColorRGBA
    var backingShape: QRCenterBackingShape
    var scale: Double
    var autoBoostErrorCorrection: Bool
    var centerImageFitMode: QRCenterImageFitMode
    var logoAssetID: String?

    nonisolated static func clampedScale(_ value: Double) -> Double {
        guard value.isFinite else { return defaultScale }
        return min(max(value, scaleRange.lowerBound), scaleRange.upperBound)
    }

    nonisolated init(
        type: QRCenterMarkType = .none,
        symbolName: String = QRCenterSymbolPreset.link.rawValue,
        symbolColor: QRColorRGBA = .black,
        backingShape: QRCenterBackingShape = .roundedSquare,
        scale: Double = QRCenterMarkStyleSnapshot.defaultScale,
        autoBoostErrorCorrection: Bool = true,
        centerImageFitMode: QRCenterImageFitMode = .fit,
        logoAssetID: String? = nil
    ) {
        self.type = type
        self.symbolName = symbolName
        self.symbolColor = symbolColor
        self.backingShape = backingShape
        self.scale = Self.clampedScale(scale)
        self.autoBoostErrorCorrection = autoBoostErrorCorrection
        self.centerImageFitMode = centerImageFitMode
        self.logoAssetID = logoAssetID
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case symbolName
        case symbolColor
        case backingShape
        case scale
        case autoBoostErrorCorrection
        case centerImageFitMode
        case logoAssetID
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default

        let typeRaw = try container.decodeIfPresent(String.self, forKey: .type)
        let decodedType = typeRaw.flatMap(QRCenterMarkType.init(rawValue:)) ?? defaults.type

        let decodedSymbolName = try container.decodeIfPresent(String.self, forKey: .symbolName) ?? defaults.symbolName
        let decodedSymbolColor = try container.decodeIfPresent(QRColorRGBA.self, forKey: .symbolColor) ?? defaults.symbolColor

        let backingRaw = try container.decodeIfPresent(String.self, forKey: .backingShape)
        let decodedBackingShape = backingRaw.flatMap(QRCenterBackingShape.init(rawValue:)) ?? defaults.backingShape

        let decodedScale = try container.decodeIfPresent(Double.self, forKey: .scale) ?? defaults.scale
        let decodedAutoBoost = try container.decodeIfPresent(Bool.self, forKey: .autoBoostErrorCorrection) ?? defaults.autoBoostErrorCorrection

        let fitRaw = try container.decodeIfPresent(String.self, forKey: .centerImageFitMode)
        let decodedFitMode = fitRaw.flatMap(QRCenterImageFitMode.init(rawValue:)) ?? defaults.centerImageFitMode

        let decodedLogoAssetID = try container.decodeIfPresent(String.self, forKey: .logoAssetID)

        self.init(
            type: decodedType,
            symbolName: decodedSymbolName,
            symbolColor: decodedSymbolColor,
            backingShape: decodedBackingShape,
            scale: decodedScale,
            autoBoostErrorCorrection: decodedAutoBoost,
            centerImageFitMode: decodedFitMode,
            logoAssetID: decodedLogoAssetID
        )
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type.rawValue, forKey: .type)
        try container.encode(symbolName, forKey: .symbolName)
        try container.encode(symbolColor, forKey: .symbolColor)
        try container.encode(backingShape.rawValue, forKey: .backingShape)
        try container.encode(scale, forKey: .scale)
        try container.encode(autoBoostErrorCorrection, forKey: .autoBoostErrorCorrection)
        try container.encode(centerImageFitMode.rawValue, forKey: .centerImageFitMode)
        try container.encodeIfPresent(logoAssetID, forKey: .logoAssetID)
    }
}

// MARK: - Caption Style Snapshot

/// Codable visual styling snapshot for the QR caption.
/// Intentionally excludes user-entered caption text so applying presets or
/// resetting styles never overwrites user copy.
struct QRCaptionStyleSnapshot: Sendable, Codable, Equatable {
    nonisolated static let defaultSize: Double = 0.055
    nonisolated static let sizeRange: ClosedRange<Double> = 0.035...0.085
    nonisolated static let `default` = QRCaptionStyleSnapshot()

    var position: QRCaptionPosition
    var fontStyle: QRCaptionFontStyle
    var weight: QRCaptionWeight
    var size: Double
    var useCustomColor: Bool
    var customColor: QRColorRGBA

    nonisolated static func clampedSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultSize }
        return min(max(value, sizeRange.lowerBound), sizeRange.upperBound)
    }

    nonisolated init(
        position: QRCaptionPosition = .bottom,
        fontStyle: QRCaptionFontStyle = .sfPro,
        weight: QRCaptionWeight = .semibold,
        size: Double = QRCaptionStyleSnapshot.defaultSize,
        useCustomColor: Bool = false,
        customColor: QRColorRGBA = .black
    ) {
        self.position = position
        self.fontStyle = fontStyle
        self.weight = weight
        self.size = Self.clampedSize(size)
        self.useCustomColor = useCustomColor
        self.customColor = customColor
    }

    private enum CodingKeys: String, CodingKey {
        case position
        case fontStyle
        case weight
        case size
        case useCustomColor
        case customColor
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default

        let positionRaw = try container.decodeIfPresent(String.self, forKey: .position)
        let decodedPosition = positionRaw.flatMap(QRCaptionPosition.init(rawValue:)) ?? defaults.position

        let fontRaw = try container.decodeIfPresent(String.self, forKey: .fontStyle)
        let decodedFontStyle = fontRaw.flatMap(QRCaptionFontStyle.init(rawValue:)) ?? defaults.fontStyle

        let weightRaw = try container.decodeIfPresent(String.self, forKey: .weight)
        let decodedWeight = weightRaw.flatMap(QRCaptionWeight.init(rawValue:)) ?? defaults.weight

        let decodedSize = try container.decodeIfPresent(Double.self, forKey: .size) ?? defaults.size
        let decodedUseCustomColor = try container.decodeIfPresent(Bool.self, forKey: .useCustomColor) ?? defaults.useCustomColor
        let decodedCustomColor = try container.decodeIfPresent(QRColorRGBA.self, forKey: .customColor) ?? defaults.customColor

        self.init(
            position: decodedPosition,
            fontStyle: decodedFontStyle,
            weight: decodedWeight,
            size: decodedSize,
            useCustomColor: decodedUseCustomColor,
            customColor: decodedCustomColor
        )
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(position.rawValue, forKey: .position)
        try container.encode(fontStyle.rawValue, forKey: .fontStyle)
        try container.encode(weight.rawValue, forKey: .weight)
        try container.encode(size, forKey: .size)
        try container.encode(useCustomColor, forKey: .useCustomColor)
        try container.encode(customColor, forKey: .customColor)
    }
}

// MARK: - Versioned QR Design Snapshot

/// Versioned, forward-compatible design snapshot backing Undo/Redo, Custom Style
/// Presets, Offline History, and Batch QR Export.
struct QRDesignSnapshot: Sendable, Codable, Equatable {
    nonisolated static let currentSchemaVersion: Int = 1
    nonisolated static let defaultOutputDimension: Double = 1024.0
    nonisolated static let defaultMargin: Double = 2.0
    nonisolated static let `default` = QRDesignSnapshot()

    var schemaVersion: Int
    var foregroundColor: QRColorRGBA
    var backgroundColor: QRColorRGBA
    var isTransparentBackground: Bool
    var useGradient: Bool
    var gradientEndColor: QRColorRGBA
    var gradientDirection: QRGradientDirection
    var moduleStyle: QRModuleStyle
    var finderEyeStyle: QRFinderEyeStyle
    var correctionLevel: QRCorrectionLevel
    var outputDimension: Double
    var margin: Double
    var centerMark: QRCenterMarkStyleSnapshot
    var captionStyle: QRCaptionStyleSnapshot

    nonisolated static func sanitizedOutputDimension(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return defaultOutputDimension }
        return value
    }

    nonisolated static func sanitizedMargin(_ value: Double) -> Double {
        guard value.isFinite else { return defaultMargin }
        return max(0.0, value)
    }

    nonisolated init(
        schemaVersion: Int = QRDesignSnapshot.currentSchemaVersion,
        foregroundColor: QRColorRGBA = .black,
        backgroundColor: QRColorRGBA = .white,
        isTransparentBackground: Bool = false,
        useGradient: Bool = false,
        gradientEndColor: QRColorRGBA = .defaultGradientEnd,
        gradientDirection: QRGradientDirection = .diagonal,
        moduleStyle: QRModuleStyle = .sharp,
        finderEyeStyle: QRFinderEyeStyle = .square,
        correctionLevel: QRCorrectionLevel = .medium,
        outputDimension: Double = QRDesignSnapshot.defaultOutputDimension,
        margin: Double = QRDesignSnapshot.defaultMargin,
        centerMark: QRCenterMarkStyleSnapshot = .default,
        captionStyle: QRCaptionStyleSnapshot = .default
    ) {
        self.schemaVersion = schemaVersion > 0 ? schemaVersion : Self.currentSchemaVersion
        self.foregroundColor = foregroundColor
        self.backgroundColor = backgroundColor
        self.isTransparentBackground = isTransparentBackground
        self.useGradient = useGradient
        self.gradientEndColor = gradientEndColor
        self.gradientDirection = gradientDirection
        self.moduleStyle = moduleStyle
        self.finderEyeStyle = finderEyeStyle
        self.correctionLevel = correctionLevel
        self.outputDimension = Self.sanitizedOutputDimension(outputDimension)
        self.margin = Self.sanitizedMargin(margin)
        self.centerMark = centerMark
        self.captionStyle = captionStyle
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case foregroundColor
        case backgroundColor
        case isTransparentBackground
        case useGradient
        case gradientEndColor
        case gradientDirection
        case moduleStyle
        case finderEyeStyle
        case correctionLevel
        case outputDimension
        case margin
        case centerMark
        case captionStyle
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default

        let decodedSchemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? defaults.schemaVersion
        let decodedForeground = try container.decodeIfPresent(QRColorRGBA.self, forKey: .foregroundColor) ?? defaults.foregroundColor
        let decodedBackground = try container.decodeIfPresent(QRColorRGBA.self, forKey: .backgroundColor) ?? defaults.backgroundColor
        let decodedTransparent = try container.decodeIfPresent(Bool.self, forKey: .isTransparentBackground) ?? defaults.isTransparentBackground
        let decodedUseGradient = try container.decodeIfPresent(Bool.self, forKey: .useGradient) ?? defaults.useGradient
        let decodedGradientEnd = try container.decodeIfPresent(QRColorRGBA.self, forKey: .gradientEndColor) ?? defaults.gradientEndColor

        let gradientDirectionRaw = try container.decodeIfPresent(String.self, forKey: .gradientDirection)
        let decodedGradientDirection = gradientDirectionRaw.flatMap(QRGradientDirection.init(rawValue:)) ?? defaults.gradientDirection

        let moduleStyleRaw = try container.decodeIfPresent(String.self, forKey: .moduleStyle)
        let decodedModuleStyle = moduleStyleRaw.flatMap(QRModuleStyle.init(rawValue:)) ?? defaults.moduleStyle

        let finderEyeRaw = try container.decodeIfPresent(String.self, forKey: .finderEyeStyle)
        let decodedFinderEyeStyle = finderEyeRaw.flatMap(QRFinderEyeStyle.init(rawValue:)) ?? defaults.finderEyeStyle

        let correctionRaw = try container.decodeIfPresent(String.self, forKey: .correctionLevel)
        let decodedCorrectionLevel = correctionRaw.flatMap(QRCorrectionLevel.init(rawValue:)) ?? defaults.correctionLevel

        let decodedOutputDimension = try container.decodeIfPresent(Double.self, forKey: .outputDimension) ?? defaults.outputDimension
        let decodedMargin = try container.decodeIfPresent(Double.self, forKey: .margin) ?? defaults.margin
        let decodedCenterMark = try container.decodeIfPresent(QRCenterMarkStyleSnapshot.self, forKey: .centerMark) ?? defaults.centerMark
        let decodedCaptionStyle = try container.decodeIfPresent(QRCaptionStyleSnapshot.self, forKey: .captionStyle) ?? defaults.captionStyle

        self.init(
            schemaVersion: decodedSchemaVersion,
            foregroundColor: decodedForeground,
            backgroundColor: decodedBackground,
            isTransparentBackground: decodedTransparent,
            useGradient: decodedUseGradient,
            gradientEndColor: decodedGradientEnd,
            gradientDirection: decodedGradientDirection,
            moduleStyle: decodedModuleStyle,
            finderEyeStyle: decodedFinderEyeStyle,
            correctionLevel: decodedCorrectionLevel,
            outputDimension: decodedOutputDimension,
            margin: decodedMargin,
            centerMark: decodedCenterMark,
            captionStyle: decodedCaptionStyle
        )
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(foregroundColor, forKey: .foregroundColor)
        try container.encode(backgroundColor, forKey: .backgroundColor)
        try container.encode(isTransparentBackground, forKey: .isTransparentBackground)
        try container.encode(useGradient, forKey: .useGradient)
        try container.encode(gradientEndColor, forKey: .gradientEndColor)
        try container.encode(gradientDirection.rawValue, forKey: .gradientDirection)
        try container.encode(moduleStyle.rawValue, forKey: .moduleStyle)
        try container.encode(finderEyeStyle.rawValue, forKey: .finderEyeStyle)
        try container.encode(correctionLevel.rawValue, forKey: .correctionLevel)
        try container.encode(outputDimension, forKey: .outputDimension)
        try container.encode(margin, forKey: .margin)
        try container.encode(centerMark, forKey: .centerMark)
        try container.encode(captionStyle, forKey: .captionStyle)
    }
}
