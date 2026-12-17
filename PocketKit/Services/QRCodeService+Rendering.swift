//
//  QRCodeService+Rendering.swift
//  PocketKit
//
//  CoreGraphics (NSImage / PNG) rendering pipeline, center mark resolution,
//  caption layout/CoreText drawing, and shared vector geometry helpers,
//  moved verbatim from QRCodeService.swift (behavior unchanged).
//

import SwiftUI
import CoreText
import AppKit

extension QRCodeService {
    // MARK: - Center Mark Resolution (SF Symbol & Custom Image)

    func resolveCenterMark(
        logo: NSImage?,
        symbolName: String?,
        tintColor: NSColor,
        dimension: CGFloat,
        scale: Double
    ) -> ResolvedCenterMark? {
        if let logo, let cgImage = extractCGImage(from: logo) {
            return .customImage(cgImage)
        }

        if let symbolName, !symbolName.isEmpty {
            let clampedScale = CGFloat(QRStyleOptions.clampedCenterScale(scale))
            let targetPixels = max(256, min(512, Int((dimension * clampedScale * 2).rounded())))
            if let symbolCGImage = renderSymbolCGImage(
                symbolName: symbolName,
                tintColor: tintColor,
                targetPixelSize: targetPixels
            ) {
                return .symbol(symbolCGImage)
            }
        }

        return nil
    }

    private func extractCGImage(from image: NSImage) -> CGImage? {
        if let direct = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return direct
        }
        if let tiffData = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData) {
            return bitmap.cgImage
        }
        return nil
    }

    /// Renders a native macOS SF Symbol into a crisp, high-resolution RGBA `CGImage`
    /// tinted with `tintColor`. Shared 1:1 between CoreGraphics PNG and SVG `<image>` export.
    private func renderSymbolCGImage(
        symbolName: String,
        tintColor: NSColor,
        targetPixelSize: Int
    ) -> CGImage? {
        let clampedPixels = max(128, min(512, targetPixelSize))
        let pointSize = CGFloat(clampedPixels) * 0.78

        guard let baseSymbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) else {
            return nil
        }

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        let configured = baseSymbol.withSymbolConfiguration(symbolConfig) ?? baseSymbol

        var proposedRect = NSRect(origin: .zero, size: configured.size)
        guard let glyphCGImage = configured.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil),
              glyphCGImage.width > 0,
              glyphCGImage.height > 0 else {
            return nil
        }

        let canvasSize = CGFloat(clampedPixels)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: clampedPixels,
            height: clampedPixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let drawRect = aspectFitRect(
            for: CGSize(width: glyphCGImage.width, height: glyphCGImage.height),
            in: CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize)
        )

        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.interpolationQuality = .high

        // Draw monochrome SF Symbol alpha shape, then tint strictly inside its alpha with `.sourceIn`
        ctx.draw(glyphCGImage, in: drawRect)
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(tintColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))

        return ctx.makeImage()
    }

    // MARK: - Caption Layout & CoreText Rendering (Shared 1:1 by PNG & SVG)

    struct CaptionLayout {
        let text: String
        let position: QRCaptionPosition
        let fontStyle: QRCaptionFontStyle
        let weight: QRCaptionWeight
        let requestedFontSize: CGFloat
        let fittedFontSize: CGFloat
        let pixelBandHeight: Int
        let textCenterY: CGFloat
        let qrOffsetY: CGFloat
        let font: NSFont

        var bandHeight: CGFloat { CGFloat(pixelBandHeight) }
    }

    func computeCaptionLayout(
        for style: QRStyleOptions,
        qrDimension: CGFloat
    ) -> CaptionLayout? {
        let trimmedText = style.trimmedCaptionText
        guard !trimmedText.isEmpty, qrDimension > 0 else { return nil }

        let clampedSize = CGFloat(QRStyleOptions.clampedCaptionSize(style.captionSize))
        let requestedFontSize = max(8, qrDimension * clampedSize)
        let horizontalInset = qrDimension * 0.06
        let maxTextWidth = max(1, qrDimension - horizontalInset * 2)

        var fittedFontSize = requestedFontSize
        var font = resolveCaptionFont(
            fontStyle: style.captionFontStyle,
            weight: style.captionWeight,
            pointSize: fittedFontSize
        )

        let initialWidth = measureSingleLineWidth(trimmedText, font: font)
        if initialWidth > maxTextWidth, initialWidth > 0 {
            fittedFontSize = max(8, requestedFontSize * (maxTextWidth / initialWidth))
            font = resolveCaptionFont(
                fontStyle: style.captionFontStyle,
                weight: style.captionWeight,
                pointSize: fittedFontSize
            )
            // Refinement pass handles non-linear optical sizing (e.g., SF Pro Display vs Text)
            let refinedWidth = measureSingleLineWidth(trimmedText, font: font)
            if refinedWidth > maxTextWidth, refinedWidth > 0 {
                fittedFontSize = max(8, fittedFontSize * (maxTextWidth / refinedWidth) * 0.99)
                font = resolveCaptionFont(
                    fontStyle: style.captionFontStyle,
                    weight: style.captionWeight,
                    pointSize: fittedFontSize
                )
            }
        }

        // ~1.95x font size provides balanced vertical padding plus subtle extra clearance from the QR edge
        let pixelBandHeight = max(1, Int((fittedFontSize * 1.95).rounded()))
        let bandHeight = CGFloat(pixelBandHeight)
        let qrEdgeExtraInset = fittedFontSize * 0.10

        let qrOffsetY: CGFloat
        let textCenterY: CGFloat
        switch style.captionPosition {
        case .top:
            qrOffsetY = bandHeight
            textCenterY = (bandHeight - qrEdgeExtraInset) / 2
        case .bottom:
            qrOffsetY = 0
            textCenterY = qrDimension + qrEdgeExtraInset + (bandHeight - qrEdgeExtraInset) / 2
        }

        return CaptionLayout(
            text: trimmedText,
            position: style.captionPosition,
            fontStyle: style.captionFontStyle,
            weight: style.captionWeight,
            requestedFontSize: requestedFontSize,
            fittedFontSize: fittedFontSize,
            pixelBandHeight: pixelBandHeight,
            textCenterY: textCenterY,
            qrOffsetY: qrOffsetY,
            font: font
        )
    }

    private func resolveCaptionFont(
        fontStyle: QRCaptionFontStyle,
        weight: QRCaptionWeight,
        pointSize: CGFloat
    ) -> NSFont {
        let nsWeight: NSFont.Weight
        switch weight {
        case .regular: nsWeight = .regular
        case .medium: nsWeight = .medium
        case .semibold: nsWeight = .semibold
        case .bold: nsWeight = .bold
        }

        let design: NSFontDescriptor.SystemDesign
        switch fontStyle {
        case .sfPro: design = .default
        case .sfRounded: design = .rounded
        case .sfMono: design = .monospaced
        case .newYork: design = .serif
        }

        let baseFont = NSFont.systemFont(ofSize: pointSize, weight: nsWeight)
        if design != .default,
           let descriptor = baseFont.fontDescriptor.withDesign(design),
           let designedFont = NSFont(descriptor: descriptor, size: pointSize) {
            return designedFont
        }
        return baseFont
    }

    private func measureSingleLineWidth(_ text: String, font: NSFont) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private func drawCaption(
        _ layout: CaptionLayout,
        in ctx: CGContext,
        canvasWidth: CGFloat,
        color: NSColor
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): layout.font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
        ]
        let attributed = NSAttributedString(string: layout.text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)

        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let textX = (canvasWidth - lineWidth) / 2
        // Center glyph ascent/descent around y = 0 to match SVG dominant-baseline="central"
        let baselineY = (descent - ascent) / 2

        ctx.saveGState()
        // Use clean grayscale antialiasing so transparent PNGs never get LCD subpixel fringes
        ctx.setShouldSmoothFonts(false)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.setAllowsFontSubpixelPositioning(true)
        // Flip locally around layout.textCenterY so CoreText renders right-side up in top-down space
        ctx.translateBy(x: 0, y: layout.textCenterY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: textX, y: baselineY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - CoreGraphics Vector Renderer

    func renderCGImage(
        matrix: [[Bool]],
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        pixelDimension: Int,
        margin: CGFloat,
        centerMark: ResolvedCenterMark?,
        captionLayout: CaptionLayout?,
        style: QRStyleOptions
    ) -> CGImage? {
        let moduleCount = matrix.count
        let totalModules = CGFloat(moduleCount) + margin * 2
        guard totalModules > 0 else { return nil }

        let pixelHeight = pixelDimension + (captionLayout?.pixelBandHeight ?? 0)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelDimension,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // Flip to top-down coordinate space so CoreGraphics and SVG share identical geometry
        ctx.translateBy(x: 0, y: CGFloat(pixelHeight))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let canvasWidth = CGFloat(pixelDimension)
        let canvasHeight = CGFloat(pixelHeight)
        let moduleSize = canvasWidth / totalModules

        let fgNSColor = NSColor(foregroundColor).usingColorSpace(.sRGB) ?? .black
        let bgNSColor = NSColor(backgroundColor).usingColorSpace(.sRGB) ?? .white
        let gradientEndNSColor = NSColor(style.gradientEndColor).usingColorSpace(.sRGB) ?? fgNSColor

        // Fill opaque background across the entire expanded canvas or leave true alpha transparency
        if !style.isTransparentBackground {
            ctx.setFillColor(bgNSColor.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        }

        let bounds = qrBounds(in: matrix)
        let qrRect = qrSymbolRect(
            moduleCount: moduleCount,
            bounds: bounds,
            margin: margin,
            moduleSize: moduleSize
        )

        let centerLayout: CenterMarkLayout? = centerMark.map {
            centerMarkLayout(
                in: qrRect,
                moduleSize: moduleSize,
                backingShape: style.centerBackingShape,
                scale: style.centerScale,
                isSymbol: $0.isSymbol
            )
        }
        let moduleClearanceRect: CGRect? = if let centerLayout, centerLayout.backingShape == .none {
            centerLayout.clearanceRect
        } else {
            nil
        }

        // Build unified vector path (3 finder eyes + all non-finder data modules)
        let qrPath = buildQRPath(
            matrix: matrix,
            moduleCount: moduleCount,
            bounds: bounds,
            margin: margin,
            moduleSize: moduleSize,
            style: style,
            clearanceRect: moduleClearanceRect
        )

        // Translate the QR square downward when the caption band sits at the top
        ctx.saveGState()
        if let qrOffsetY = captionLayout?.qrOffsetY, qrOffsetY > 0 {
            ctx.translateBy(x: 0, y: qrOffsetY)
        }

        if style.useGradient {
            ctx.saveGState()
            ctx.addPath(qrPath)
            ctx.clip()

            let (startPoint, endPoint) = gradientEndpoints(for: style.gradientDirection, in: qrRect)
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [fgNSColor.cgColor, gradientEndNSColor.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    gradient,
                    start: startPoint,
                    end: endPoint,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            ctx.restoreGState()
        } else {
            ctx.setFillColor(fgNSColor.cgColor)
            ctx.addPath(qrPath)
            ctx.fillPath()
        }

        // Composite center mark (SF Symbol or custom image) with backing shape
        if let centerMark, let layout = centerLayout {
            switch layout.backingShape {
            case .none:
                // Modules intersecting `layout.clearanceRect` were already omitted from `qrPath`.
                break

            case .circle, .roundedSquare:
                let badgePath = centerBadgePath(for: layout)
                if style.isTransparentBackground {
                    // Knock out QR modules strictly inside the backing shape with true alpha transparency
                    ctx.saveGState()
                    ctx.setBlendMode(.clear)
                    ctx.addPath(badgePath)
                    ctx.fillPath()
                    ctx.restoreGState()
                } else {
                    if bgNSColor.alphaComponent < 0.999 {
                        ctx.saveGState()
                        ctx.setBlendMode(.clear)
                        ctx.addPath(badgePath)
                        ctx.fillPath()
                        ctx.restoreGState()
                    }
                    ctx.setFillColor(bgNSColor.cgColor)
                    ctx.addPath(badgePath)
                    ctx.fillPath()
                }
            }

            let markCGImage = centerMark.cgImage
            let drawRect = aspectFitRect(
                for: CGSize(width: markCGImage.width, height: markCGImage.height),
                in: layout.contentRect
            )

            ctx.saveGState()
            if let clipPath = centerContentClipPath(for: layout) {
                ctx.addPath(clipPath)
                ctx.clip()
            }

            // Flip locally around drawRect so CGImage renders right-side up in top-down space
            ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high
            ctx.draw(markCGImage, in: drawRect)
            ctx.restoreGState()
        }
        ctx.restoreGState()

        if let captionLayout {
            drawCaption(captionLayout, in: ctx, canvasWidth: canvasWidth, color: fgNSColor)
        }

        return ctx.makeImage()
    }

    // MARK: - Shared Geometry Helpers

    struct QRBounds {
        let minRow: Int
        let maxRow: Int
        let minCol: Int
        let maxCol: Int

        var width: Int { maxCol - minCol + 1 }
        var height: Int { maxRow - minRow + 1 }
        var isValidQR: Bool { width >= 21 && height >= 21 }
    }

    /// Detects the active QR symbol bounds inside the extracted matrix, accounting
    /// for any built-in quiet zone embedded by `CIFilter.qrCodeGenerator()`.
    func qrBounds(in matrix: [[Bool]]) -> QRBounds? {
        var minRow = Int.max
        var maxRow = Int.min
        var minCol = Int.max
        var maxCol = Int.min

        for row in 0..<matrix.count {
            for col in 0..<matrix[row].count where matrix[row][col] {
                if row < minRow { minRow = row }
                if row > maxRow { maxRow = row }
                if col < minCol { minCol = col }
                if col > maxCol { maxCol = col }
            }
        }

        guard minRow <= maxRow, minCol <= maxCol else { return nil }
        return QRBounds(minRow: minRow, maxRow: maxRow, minCol: minCol, maxCol: maxCol)
    }

    func qrSymbolRect(
        moduleCount: Int,
        bounds: QRBounds?,
        margin: CGFloat,
        moduleSize: CGFloat
    ) -> CGRect {
        if let bounds {
            return CGRect(
                x: (margin + CGFloat(bounds.minCol)) * moduleSize,
                y: (margin + CGFloat(bounds.minRow)) * moduleSize,
                width: CGFloat(bounds.width) * moduleSize,
                height: CGFloat(bounds.height) * moduleSize
            )
        }
        return CGRect(
            x: margin * moduleSize,
            y: margin * moduleSize,
            width: CGFloat(moduleCount) * moduleSize,
            height: CGFloat(moduleCount) * moduleSize
        )
    }

    func finderOrigins(in bounds: QRBounds?) -> [(col: Int, row: Int)] {
        guard let bounds, bounds.isValidQR else { return [] }
        return [
            (bounds.minCol, bounds.minRow),
            (bounds.maxCol - 6, bounds.minRow),
            (bounds.minCol, bounds.maxRow - 6)
        ]
    }

    private func isInFinderPattern(col: Int, row: Int, bounds: QRBounds?) -> Bool {
        guard let bounds, bounds.isValidQR else { return false }
        let inTop = row >= bounds.minRow && row < bounds.minRow + 7
        let inBottom = row > bounds.maxRow - 7 && row <= bounds.maxRow
        let inLeft = col >= bounds.minCol && col < bounds.minCol + 7
        let inRight = col > bounds.maxCol - 7 && col <= bounds.maxCol
        return (inTop && inLeft) || (inTop && inRight) || (inBottom && inLeft)
    }

    func shouldDrawDataModule(
        col: Int,
        row: Int,
        matrix: [[Bool]],
        bounds: QRBounds?,
        margin: CGFloat,
        moduleSize: CGFloat,
        clearanceRect: CGRect?
    ) -> Bool {
        guard matrix[row][col],
              !isInFinderPattern(col: col, row: row, bounds: bounds) else {
            return false
        }
        if let clearanceRect {
            let moduleRect = CGRect(
                x: (margin + CGFloat(col)) * moduleSize,
                y: (margin + CGFloat(row)) * moduleSize,
                width: moduleSize,
                height: moduleSize
            )
            if moduleRect.intersects(clearanceRect) {
                return false
            }
        }
        return true
    }

    func gradientEndpoints(
        for direction: QRGradientDirection,
        in rect: CGRect
    ) -> (start: CGPoint, end: CGPoint) {
        switch direction {
        case .diagonal:
            return (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
        case .horizontal:
            return (CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY))
        case .vertical:
            return (CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY))
        }
    }

    private func aspectFitRect(for imageSize: CGSize, in boundingRect: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return boundingRect }
        let scale = min(boundingRect.width / imageSize.width, boundingRect.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: boundingRect.midX - width / 2,
            y: boundingRect.midY - height / 2,
            width: width,
            height: height
        )
    }

    // MARK: - CGPath Construction (Explicit CW/CCW Winding for Non-Zero Fill)

    private func buildQRPath(
        matrix: [[Bool]],
        moduleCount: Int,
        bounds: QRBounds?,
        margin: CGFloat,
        moduleSize: CGFloat,
        style: QRStyleOptions,
        clearanceRect: CGRect?
    ) -> CGPath {
        let path = CGMutablePath()

        // 1. Finder Patterns (3 standard 7x7 corners)
        for origin in finderOrigins(in: bounds) {
            addFinderPattern(
                to: path,
                originCol: origin.col,
                originRow: origin.row,
                margin: margin,
                moduleSize: moduleSize,
                eyeStyle: style.finderEyeStyle
            )
        }

        // 2. Data Modules (excluding finder pattern regions and `.none` center clearance)
        for row in 0..<moduleCount {
            for col in 0..<moduleCount {
                guard shouldDrawDataModule(
                    col: col,
                    row: row,
                    matrix: matrix,
                    bounds: bounds,
                    margin: margin,
                    moduleSize: moduleSize,
                    clearanceRect: clearanceRect
                ) else {
                    continue
                }

                switch style.moduleStyle {
                case .sharp:
                    // Snap to integer pixel boundaries so touching squares never show hairline gaps
                    let x0 = ((margin + CGFloat(col)) * moduleSize).rounded()
                    let y0 = ((margin + CGFloat(row)) * moduleSize).rounded()
                    let x1 = ((margin + CGFloat(col + 1)) * moduleSize).rounded()
                    let y1 = ((margin + CGFloat(row + 1)) * moduleSize).rounded()
                    addRectSubpath(
                        to: path,
                        rect: CGRect(x: x0, y: y0, width: max(1, x1 - x0), height: max(1, y1 - y0)),
                        forwardWinding: true
                    )

                case .rounded:
                    let rect = CGRect(
                        x: (margin + CGFloat(col)) * moduleSize,
                        y: (margin + CGFloat(row)) * moduleSize,
                        width: moduleSize,
                        height: moduleSize
                    )
                    addRoundedRectSubpath(
                        to: path,
                        rect: rect,
                        cornerRadius: moduleSize * 0.34,
                        forwardWinding: true
                    )

                case .dots:
                    let center = CGPoint(
                        x: (margin + CGFloat(col) + 0.5) * moduleSize,
                        y: (margin + CGFloat(row) + 0.5) * moduleSize
                    )
                    addCircleSubpath(
                        to: path,
                        center: center,
                        radius: moduleSize * (Self.dotModuleDiameterFraction / 2),
                        forwardWinding: true
                    )
                }
            }
        }

        return path
    }

    private func addFinderPattern(
        to path: CGMutablePath,
        originCol: Int,
        originRow: Int,
        margin: CGFloat,
        moduleSize: CGFloat,
        eyeStyle: QRFinderEyeStyle
    ) {
        let baseX = (margin + CGFloat(originCol)) * moduleSize
        let baseY = (margin + CGFloat(originRow)) * moduleSize

        switch eyeStyle {
        case .square:
            let outerX0 = ((margin + CGFloat(originCol)) * moduleSize).rounded()
            let outerY0 = ((margin + CGFloat(originRow)) * moduleSize).rounded()
            let outerX1 = ((margin + CGFloat(originCol + 7)) * moduleSize).rounded()
            let outerY1 = ((margin + CGFloat(originRow + 7)) * moduleSize).rounded()

            let holeX0 = ((margin + CGFloat(originCol + 1)) * moduleSize).rounded()
            let holeY0 = ((margin + CGFloat(originRow + 1)) * moduleSize).rounded()
            let holeX1 = ((margin + CGFloat(originCol + 6)) * moduleSize).rounded()
            let holeY1 = ((margin + CGFloat(originRow + 6)) * moduleSize).rounded()

            let pupilX0 = ((margin + CGFloat(originCol + 2)) * moduleSize).rounded()
            let pupilY0 = ((margin + CGFloat(originRow + 2)) * moduleSize).rounded()
            let pupilX1 = ((margin + CGFloat(originCol + 5)) * moduleSize).rounded()
            let pupilY1 = ((margin + CGFloat(originRow + 5)) * moduleSize).rounded()

            addRectSubpath(to: path, rect: CGRect(x: outerX0, y: outerY0, width: outerX1 - outerX0, height: outerY1 - outerY0), forwardWinding: true)
            addRectSubpath(to: path, rect: CGRect(x: holeX0, y: holeY0, width: holeX1 - holeX0, height: holeY1 - holeY0), forwardWinding: false)
            addRectSubpath(to: path, rect: CGRect(x: pupilX0, y: pupilY0, width: pupilX1 - pupilX0, height: pupilY1 - pupilY0), forwardWinding: true)

        case .soft:
            let outerRect = CGRect(x: baseX, y: baseY, width: 7 * moduleSize, height: 7 * moduleSize)
            let holeRect = CGRect(x: baseX + moduleSize, y: baseY + moduleSize, width: 5 * moduleSize, height: 5 * moduleSize)
            let pupilRect = CGRect(x: baseX + 2 * moduleSize, y: baseY + 2 * moduleSize, width: 3 * moduleSize, height: 3 * moduleSize)

            addRoundedRectSubpath(to: path, rect: outerRect, cornerRadius: 1.8 * moduleSize, forwardWinding: true)
            addRoundedRectSubpath(to: path, rect: holeRect, cornerRadius: 0.8 * moduleSize, forwardWinding: false)
            addRoundedRectSubpath(to: path, rect: pupilRect, cornerRadius: 0.85 * moduleSize, forwardWinding: true)

        case .circle:
            let center = CGPoint(x: baseX + 3.5 * moduleSize, y: baseY + 3.5 * moduleSize)
            let outerRadius = Self.circleFinderOuterRadiusModules * moduleSize
            let innerRadius = (Self.circleFinderOuterRadiusModules - Self.circleFinderRingWidthModules) * moduleSize
            let pupilRadius = (Self.circleFinderPupilDiameterModules / 2) * moduleSize
            addCircleSubpath(to: path, center: center, radius: outerRadius, forwardWinding: true)
            addCircleSubpath(to: path, center: center, radius: innerRadius, forwardWinding: false)
            addCircleSubpath(to: path, center: center, radius: pupilRadius, forwardWinding: true)
        }
    }

    private func addRectSubpath(to path: CGMutablePath, rect: CGRect, forwardWinding: Bool) {
        let minX = rect.minX
        let maxX = rect.maxX
        let minY = rect.minY
        let maxY = rect.maxY

        path.move(to: CGPoint(x: minX, y: minY))
        if forwardWinding {
            path.addLine(to: CGPoint(x: maxX, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: maxY))
            path.addLine(to: CGPoint(x: minX, y: maxY))
        } else {
            path.addLine(to: CGPoint(x: minX, y: maxY))
            path.addLine(to: CGPoint(x: maxX, y: maxY))
            path.addLine(to: CGPoint(x: maxX, y: minY))
        }
        path.closeSubpath()
    }

    private func addRoundedRectSubpath(
        to path: CGMutablePath,
        rect: CGRect,
        cornerRadius: CGFloat,
        forwardWinding: Bool
    ) {
        let r = min(cornerRadius, min(rect.width, rect.height) / 2)
        guard r > 0.001 else {
            addRectSubpath(to: path, rect: rect, forwardWinding: forwardWinding)
            return
        }

        let minX = rect.minX
        let maxX = rect.maxX
        let minY = rect.minY
        let maxY = rect.maxY

        if forwardWinding {
            path.move(to: CGPoint(x: minX + r, y: minY))
            path.addArc(tangent1End: CGPoint(x: maxX, y: minY), tangent2End: CGPoint(x: maxX, y: maxY), radius: r)
            path.addArc(tangent1End: CGPoint(x: maxX, y: maxY), tangent2End: CGPoint(x: minX, y: maxY), radius: r)
            path.addArc(tangent1End: CGPoint(x: minX, y: maxY), tangent2End: CGPoint(x: minX, y: minY), radius: r)
            path.addArc(tangent1End: CGPoint(x: minX, y: minY), tangent2End: CGPoint(x: maxX, y: minY), radius: r)
        } else {
            path.move(to: CGPoint(x: minX, y: minY + r))
            path.addArc(tangent1End: CGPoint(x: minX, y: maxY), tangent2End: CGPoint(x: maxX, y: maxY), radius: r)
            path.addArc(tangent1End: CGPoint(x: maxX, y: maxY), tangent2End: CGPoint(x: maxX, y: minY), radius: r)
            path.addArc(tangent1End: CGPoint(x: maxX, y: minY), tangent2End: CGPoint(x: minX, y: minY), radius: r)
            path.addArc(tangent1End: CGPoint(x: minX, y: minY), tangent2End: CGPoint(x: minX, y: maxY), radius: r)
        }
        path.closeSubpath()
    }

    private func addCircleSubpath(
        to path: CGMutablePath,
        center: CGPoint,
        radius: CGFloat,
        forwardWinding: Bool
    ) {
        path.move(to: CGPoint(x: center.x + radius, y: center.y))
        path.addArc(
            center: center,
            radius: radius,
            startAngle: 0,
            endAngle: .pi * 2,
            clockwise: !forwardWinding
        )
        path.closeSubpath()
    }

    struct CenterMarkLayout {
        let badgeRect: CGRect
        let contentRect: CGRect
        let clearanceRect: CGRect
        let cornerRadius: CGFloat
        let backingShape: QRCenterBackingShape
        let isSymbol: Bool
    }

    /// Single source of truth for center mark sizing, backing shape, and module
    /// clearance shared 1:1 by both CoreGraphics PNG and SVG pipelines.
    func centerMarkLayout(
        in qrRect: CGRect,
        moduleSize: CGFloat,
        backingShape: QRCenterBackingShape,
        scale: Double,
        isSymbol: Bool
    ) -> CenterMarkLayout {
        let clampedScale = CGFloat(QRStyleOptions.clampedCenterScale(scale))
        let qrDimension = min(qrRect.width, qrRect.height)
        let badgeSize = qrDimension * clampedScale
        let badgeRect = CGRect(
            x: qrRect.midX - badgeSize / 2,
            y: qrRect.midY - badgeSize / 2,
            width: badgeSize,
            height: badgeSize
        )

        let contentInsetFraction: CGFloat
        let cornerRadius: CGFloat
        switch backingShape {
        case .none:
            contentInsetFraction = isSymbol ? 0.12 : 0.08
            cornerRadius = 0
        case .circle:
            contentInsetFraction = isSymbol ? 0.19 : 0.16
            cornerRadius = badgeSize / 2
        case .roundedSquare:
            contentInsetFraction = isSymbol ? 0.16 : 0.10
            cornerRadius = badgeSize * 0.22
        }

        let contentInset = badgeSize * contentInsetFraction
        let contentRect = badgeRect.insetBy(dx: contentInset, dy: contentInset)
        let clearancePadding = moduleSize * 0.15
        let clearanceRect = contentRect.insetBy(dx: -clearancePadding, dy: -clearancePadding)

        return CenterMarkLayout(
            badgeRect: badgeRect,
            contentRect: contentRect,
            clearanceRect: clearanceRect,
            cornerRadius: cornerRadius,
            backingShape: backingShape,
            isSymbol: isSymbol
        )
    }

    private func centerBadgePath(for layout: CenterMarkLayout) -> CGPath {
        switch layout.backingShape {
        case .none:
            return CGPath(rect: .zero, transform: nil)
        case .circle:
            return CGPath(ellipseIn: layout.badgeRect, transform: nil)
        case .roundedSquare:
            return CGPath(
                roundedRect: layout.badgeRect,
                cornerWidth: layout.cornerRadius,
                cornerHeight: layout.cornerRadius,
                transform: nil
            )
        }
    }

    func centerContentClipCornerRadius(for layout: CenterMarkLayout) -> CGFloat? {
        guard !layout.isSymbol else { return nil }
        switch layout.backingShape {
        case .none:
            return nil
        case .circle:
            return layout.contentRect.width * 0.16
        case .roundedSquare:
            return layout.cornerRadius * 0.5
        }
    }

    private func centerContentClipPath(for layout: CenterMarkLayout) -> CGPath? {
        guard let cornerRadius = centerContentClipCornerRadius(for: layout) else {
            return nil
        }
        return CGPath(
            roundedRect: layout.contentRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
    }
}
