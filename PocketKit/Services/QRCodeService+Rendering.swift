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
import ImageIO
import UniformTypeIdentifiers

extension QRCodeService {
    // MARK: - Sendable Background Render Pipeline (PNG + SVG)

    struct RenderCenterMark: Sendable {
        let cgImage: CGImage
        let isSymbol: Bool
    }

    struct QRRenderJob: Sendable {
        let payload: String
        let correctionLevel: QRCorrectionLevel
        let foregroundRGBA: PDFRGBAColor
        let backgroundRGBA: PDFRGBAColor
        let gradientEndRGBA: PDFRGBAColor
        let captionRGBA: PDFRGBAColor
        let dimension: CGFloat
        let pixelDimension: Int
        let margin: CGFloat
        let centerMark: RenderCenterMark?
        let caption: PDFCaptionSpec?
        let style: QRStyleOptions
        let autoBoostErrorCorrection: Bool
        let geometry: PDFGeometryCalibration
    }

    struct QRRenderOutput: Sendable {
        let cgImage: CGImage?
        let imageSize: CGSize
        let pngData: Data?
        let svgString: String?
    }

    /// Captures all UI-derived inputs into an immutable `Sendable` job so PNG + SVG
    /// rendering can run off the main actor without capturing non-`Sendable` state.
    func prepareRenderJob(
        payload: String,
        correctionLevel: QRCorrectionLevel,
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        margin: CGFloat = 2,
        logo: NSImage? = nil,
        style: QRStyleOptions = .default,
        autoBoostErrorCorrection: Bool = true
    ) -> QRRenderJob? {
        guard !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let pixelDimension = Int(dimension.rounded())
        guard pixelDimension > 0 else { return nil }

        let fgNSColor = NSColor(foregroundColor).usingColorSpace(.sRGB) ?? .black
        let foregroundRGBA = PDFRGBAColor(color: foregroundColor, fallback: .black)
        let backgroundRGBA = PDFRGBAColor(color: backgroundColor, fallback: .white)
        let gradientEndRGBA = PDFRGBAColor(color: style.gradientEndColor, fallback: .black)
        let captionRGBA = style.useCustomCaptionColor
            ? PDFRGBAColor(color: style.captionColor, fallback: .black)
            : foregroundRGBA

        let resolvedMark = resolveCenterMark(
            logo: logo,
            symbolName: style.centerSymbolName,
            tintColor: fgNSColor,
            dimension: dimension,
            scale: style.centerScale
        )
        let centerMark = resolvedMark.map {
            RenderCenterMark(cgImage: $0.cgImage, isSymbol: $0.isSymbol)
        }

        let captionLayout = computeCaptionLayout(
            for: style,
            qrDimension: CGFloat(pixelDimension)
        )
        let captionSpec = captionLayout.map { layout in
            PDFCaptionSpec(
                text: layout.text,
                fontStyle: layout.fontStyle,
                weight: layout.weight,
                fittedFontSize: layout.fittedFontSize,
                bandHeight: layout.bandHeight,
                textCenterY: layout.textCenterY,
                qrOffsetY: layout.qrOffsetY
            )
        }

        let geometry = PDFGeometryCalibration(
            dotModuleDiameterFraction: Self.dotModuleDiameterFraction,
            circleFinderOuterRadiusModules: Self.circleFinderOuterRadiusModules,
            circleFinderRingWidthModules: Self.circleFinderRingWidthModules,
            circleFinderPupilDiameterModules: Self.circleFinderPupilDiameterModules,
            clampedCenterScale: CGFloat(QRStyleOptions.clampedCenterScale(style.centerScale))
        )

        return QRRenderJob(
            payload: payload,
            correctionLevel: correctionLevel,
            foregroundRGBA: foregroundRGBA,
            backgroundRGBA: backgroundRGBA,
            gradientEndRGBA: gradientEndRGBA,
            captionRGBA: captionRGBA,
            dimension: dimension,
            pixelDimension: pixelDimension,
            margin: margin,
            centerMark: centerMark,
            caption: captionSpec,
            style: style,
            autoBoostErrorCorrection: autoBoostErrorCorrection,
            geometry: geometry
        )
    }

    /// Executes a `QRRenderJob` off the main actor, producing identical PNG and SVG outputs
    /// to `QRCodeService.generate(...)`.
    nonisolated static func render(job: QRRenderJob) -> QRRenderOutput {
        let matrix = extractPDFQRMatrix(
            payload: job.payload,
            correctionLevel: job.correctionLevel,
            hasCenterMark: job.centerMark != nil,
            autoBoostErrorCorrection: job.autoBoostErrorCorrection
        )
        guard !matrix.isEmpty else {
            return QRRenderOutput(cgImage: nil, imageSize: .zero, pngData: nil, svgString: nil)
        }

        guard let finalCGImage = renderCGImageCore(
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
            return QRRenderOutput(cgImage: nil, imageSize: .zero, pngData: nil, svgString: nil)
        }

        let outputHeight = job.dimension + (job.caption?.bandHeight ?? 0)
        let imageSize = CGSize(width: job.dimension, height: outputHeight)
        let pngData = encodePNGData(from: finalCGImage)
        let svgString = generateSVGCore(
            matrix: matrix,
            foregroundRGBA: job.foregroundRGBA,
            backgroundRGBA: job.backgroundRGBA,
            gradientEndRGBA: job.gradientEndRGBA,
            captionRGBA: job.captionRGBA,
            dimension: job.dimension,
            margin: job.margin,
            centerMark: job.centerMark,
            caption: job.caption,
            style: job.style,
            geometry: job.geometry
        )

        return QRRenderOutput(
            cgImage: finalCGImage,
            imageSize: imageSize,
            pngData: pngData,
            svgString: svgString
        )
    }

    /// Pure ImageIO PNG encoder safe to invoke from any concurrency context.
    nonisolated static func encodePNGData(from cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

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
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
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

        let drawRect = Self.aspectFitRect(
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
        let foregroundRGBA = PDFRGBAColor(color: foregroundColor, fallback: .black)
        let backgroundRGBA = PDFRGBAColor(color: backgroundColor, fallback: .white)
        let gradientEndRGBA = PDFRGBAColor(color: style.gradientEndColor, fallback: .black)
        let captionRGBA = style.useCustomCaptionColor
            ? PDFRGBAColor(color: style.captionColor, fallback: .black)
            : foregroundRGBA

        let renderCenterMark = centerMark.map {
            RenderCenterMark(cgImage: $0.cgImage, isSymbol: $0.isSymbol)
        }
        let captionSpec = captionLayout.map { layout in
            PDFCaptionSpec(
                text: layout.text,
                fontStyle: layout.fontStyle,
                weight: layout.weight,
                fittedFontSize: layout.fittedFontSize,
                bandHeight: layout.bandHeight,
                textCenterY: layout.textCenterY,
                qrOffsetY: layout.qrOffsetY
            )
        }
        let geometry = PDFGeometryCalibration(
            dotModuleDiameterFraction: Self.dotModuleDiameterFraction,
            circleFinderOuterRadiusModules: Self.circleFinderOuterRadiusModules,
            circleFinderRingWidthModules: Self.circleFinderRingWidthModules,
            circleFinderPupilDiameterModules: Self.circleFinderPupilDiameterModules,
            clampedCenterScale: CGFloat(QRStyleOptions.clampedCenterScale(style.centerScale))
        )

        return Self.renderCGImageCore(
            matrix: matrix,
            foregroundRGBA: foregroundRGBA,
            backgroundRGBA: backgroundRGBA,
            gradientEndRGBA: gradientEndRGBA,
            captionRGBA: captionRGBA,
            pixelDimension: pixelDimension,
            margin: margin,
            centerMark: renderCenterMark,
            caption: captionSpec,
            style: style,
            geometry: geometry
        )
    }

    nonisolated static func renderCGImageCore(
        matrix: [[Bool]],
        foregroundRGBA: PDFRGBAColor,
        backgroundRGBA: PDFRGBAColor,
        gradientEndRGBA: PDFRGBAColor,
        captionRGBA: PDFRGBAColor,
        pixelDimension: Int,
        margin: CGFloat,
        centerMark: RenderCenterMark?,
        caption: PDFCaptionSpec?,
        style: QRStyleOptions,
        geometry: PDFGeometryCalibration
    ) -> CGImage? {
        let moduleCount = matrix.count
        let totalModules = CGFloat(moduleCount) + margin * 2
        guard totalModules > 0 else { return nil }

        let captionPixelBandHeight = caption.map { Int($0.bandHeight.rounded()) } ?? 0
        let pixelHeight = pixelDimension + captionPixelBandHeight
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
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

        let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? colorSpace
        let fgCGColor = CGColor(
            colorSpace: srgbSpace,
            components: [foregroundRGBA.r, foregroundRGBA.g, foregroundRGBA.b, foregroundRGBA.a]
        ) ?? CGColor(red: foregroundRGBA.r, green: foregroundRGBA.g, blue: foregroundRGBA.b, alpha: foregroundRGBA.a)
        let bgCGColor = CGColor(
            colorSpace: srgbSpace,
            components: [backgroundRGBA.r, backgroundRGBA.g, backgroundRGBA.b, backgroundRGBA.a]
        ) ?? CGColor(red: backgroundRGBA.r, green: backgroundRGBA.g, blue: backgroundRGBA.b, alpha: backgroundRGBA.a)
        let gradientEndCGColor = CGColor(
            colorSpace: srgbSpace,
            components: [gradientEndRGBA.r, gradientEndRGBA.g, gradientEndRGBA.b, gradientEndRGBA.a]
        ) ?? fgCGColor
        let captionCGColor = CGColor(
            colorSpace: srgbSpace,
            components: [captionRGBA.r, captionRGBA.g, captionRGBA.b, captionRGBA.a]
        ) ?? fgCGColor

        // Fill opaque background across the entire expanded canvas or leave true alpha transparency
        if !style.isTransparentBackground {
            ctx.setFillColor(bgCGColor)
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
                clampedScale: geometry.clampedCenterScale,
                isSymbol: $0.isSymbol,
                fitMode: style.centerImageFitMode
            )
        }

        // Build unified vector path (3 finder eyes + grid-aligned non-excluded data modules)
        let qrPath = buildQRPath(
            matrix: matrix,
            moduleCount: moduleCount,
            bounds: bounds,
            margin: margin,
            moduleSize: moduleSize,
            style: style,
            geometry: geometry,
            centerLayout: centerLayout
        )

        // Translate the QR square downward when the caption band sits at the top
        ctx.saveGState()
        if let qrOffsetY = caption?.qrOffsetY, qrOffsetY > 0 {
            ctx.translateBy(x: 0, y: qrOffsetY)
        }

        // Draw opaque backing shape behind the grid-aligned QR path so remaining modules are never sliced
        if !style.isTransparentBackground, let layout = centerLayout, layout.backingShape != .none {
            let badgePath = centerBadgePath(for: layout)
            if backgroundRGBA.a < 0.999 {
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.addPath(badgePath)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.setFillColor(bgCGColor)
            ctx.addPath(badgePath)
            ctx.fillPath()
        }

        if style.useGradient {
            ctx.saveGState()
            ctx.addPath(qrPath)
            ctx.clip()

            let (startPoint, endPoint) = gradientEndpoints(for: style.gradientDirection, in: qrRect)
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [fgCGColor, gradientEndCGColor] as CFArray,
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
            ctx.setFillColor(fgCGColor)
            ctx.addPath(qrPath)
            ctx.fillPath()
        }

        // Composite center mark (SF Symbol or custom image) with zero-distortion Fit / Fill + shape clipping
        if let centerMark, let layout = centerLayout {
            let markCGImage = centerMark.cgImage
            let drawRect = centerImageDrawRect(
                for: CGSize(width: markCGImage.width, height: markCGImage.height),
                in: layout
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

        if let caption {
            drawPDFCaption(caption, in: ctx, pageWidth: canvasWidth, color: captionCGColor)
        }

        return ctx.makeImage()
    }

    // MARK: - Shared Geometry Helpers

    struct QRBounds: Sendable {
        let minRow: Int
        let maxRow: Int
        let minCol: Int
        let maxCol: Int

        nonisolated var width: Int { maxCol - minCol + 1 }
        nonisolated var height: Int { maxRow - minRow + 1 }
        nonisolated var isValidQR: Bool { width >= 21 && height >= 21 }
    }

    /// Detects the active QR symbol bounds inside the extracted matrix, accounting
    /// for any built-in quiet zone embedded by `CIFilter.qrCodeGenerator()`.
    nonisolated static func qrBounds(in matrix: [[Bool]]) -> QRBounds? {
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

    nonisolated static func qrSymbolRect(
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

    nonisolated static func finderOrigins(in bounds: QRBounds?) -> [(col: Int, row: Int)] {
        guard let bounds, bounds.isValidQR else { return [] }
        return [
            (bounds.minCol, bounds.minRow),
            (bounds.maxCol - 6, bounds.minRow),
            (bounds.minCol, bounds.maxRow - 6)
        ]
    }

    private nonisolated static func isInFinderPattern(col: Int, row: Int, bounds: QRBounds?) -> Bool {
        guard let bounds, bounds.isValidQR else { return false }
        let inTop = row >= bounds.minRow && row < bounds.minRow + 7
        let inBottom = row > bounds.maxRow - 7 && row <= bounds.maxRow
        let inLeft = col >= bounds.minCol && col < bounds.minCol + 7
        let inRight = col > bounds.maxCol - 7 && col <= bounds.maxCol
        return (inTop && inLeft) || (inTop && inRight) || (inBottom && inLeft)
    }

    nonisolated static func isPoint(
        _ point: CGPoint,
        insideRoundedRect rect: CGRect,
        cornerRadius: CGFloat
    ) -> Bool {
        guard rect.contains(point) else { return false }
        let r = min(cornerRadius, min(rect.width, rect.height) / 2)
        guard r > 0 else { return true }
        let clampedX = min(max(point.x, rect.minX + r), rect.maxX - r)
        let clampedY = min(max(point.y, rect.minY + r), rect.maxY - r)
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return (dx * dx + dy * dy) <= (r * r)
    }

    /// Grid-aligned module exclusion shared 1:1 across PNG, SVG, and Vector PDF.
    /// Excludes whole QR modules whose centers fall inside the backing shape (and any
    /// module intersecting the inner content region) so ragged half-cut modules never
    /// poke out around the backing edge while preserving Vision scan reliability.
    nonisolated static func shouldExcludeModuleForCenterMark(
        col: Int,
        row: Int,
        margin: CGFloat,
        moduleSize: CGFloat,
        layout: CenterMarkLayout
    ) -> Bool {
        let moduleRect = CGRect(
            x: (margin + CGFloat(col)) * moduleSize,
            y: (margin + CGFloat(row)) * moduleSize,
            width: moduleSize,
            height: moduleSize
        )
        let moduleCenter = CGPoint(x: moduleRect.midX, y: moduleRect.midY)

        switch layout.backingShape {
        case .none:
            return moduleRect.intersects(layout.clearanceRect)

        case .circle:
            let center = CGPoint(x: layout.badgeRect.midX, y: layout.badgeRect.midY)
            let badgeRadius = layout.badgeRect.width / 2
            let dx = moduleCenter.x - center.x
            let dy = moduleCenter.y - center.y
            if (dx * dx + dy * dy) <= (badgeRadius * badgeRadius) {
                return true
            }
            let effectiveFitMode: QRCenterImageFitMode = layout.isSymbol ? .fit : layout.fitMode
            if effectiveFitMode == .fill {
                let contentRadius = layout.contentRect.width / 2
                let nearestX = min(max(center.x, moduleRect.minX), moduleRect.maxX)
                let nearestY = min(max(center.y, moduleRect.minY), moduleRect.maxY)
                let ndx = nearestX - center.x
                let ndy = nearestY - center.y
                return (ndx * ndx + ndy * ndy) < (contentRadius * contentRadius)
            } else {
                return moduleRect.intersects(layout.contentRect)
            }

        case .roundedSquare:
            if isPoint(moduleCenter, insideRoundedRect: layout.badgeRect, cornerRadius: layout.cornerRadius) {
                return true
            }
            return moduleRect.intersects(layout.contentRect)
        }
    }

    nonisolated static func shouldDrawDataModule(
        col: Int,
        row: Int,
        matrix: [[Bool]],
        bounds: QRBounds?,
        margin: CGFloat,
        moduleSize: CGFloat,
        clearanceRect: CGRect? = nil,
        centerLayout: CenterMarkLayout? = nil
    ) -> Bool {
        guard matrix[row][col],
              !isInFinderPattern(col: col, row: row, bounds: bounds) else {
            return false
        }
        if let centerLayout {
            if shouldExcludeModuleForCenterMark(
                col: col,
                row: row,
                margin: margin,
                moduleSize: moduleSize,
                layout: centerLayout
            ) {
                return false
            }
        } else if let clearanceRect {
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

    nonisolated static func gradientEndpoints(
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

    nonisolated static func aspectFitRect(for imageSize: CGSize, in boundingRect: CGRect) -> CGRect {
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

    nonisolated static func aspectFillRect(for imageSize: CGSize, in boundingRect: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return boundingRect }
        let scale = max(boundingRect.width / imageSize.width, boundingRect.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: boundingRect.midX - width / 2,
            y: boundingRect.midY - height / 2,
            width: width,
            height: height
        )
    }

    nonisolated static func centerImageDrawRect(
        for imageSize: CGSize,
        in layout: CenterMarkLayout
    ) -> CGRect {
        let effectiveFitMode: QRCenterImageFitMode = layout.isSymbol ? .fit : layout.fitMode
        switch effectiveFitMode {
        case .fit:
            return aspectFitRect(for: imageSize, in: layout.contentRect)
        case .fill:
            return aspectFillRect(for: imageSize, in: layout.contentRect)
        }
    }

    // MARK: - CGPath Construction (Explicit CW/CCW Winding for Non-Zero Fill)

    private nonisolated static func buildQRPath(
        matrix: [[Bool]],
        moduleCount: Int,
        bounds: QRBounds?,
        margin: CGFloat,
        moduleSize: CGFloat,
        style: QRStyleOptions,
        geometry: PDFGeometryCalibration,
        centerLayout: CenterMarkLayout?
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
                eyeStyle: style.finderEyeStyle,
                geometry: geometry
            )
        }

        // 2. Data Modules (excluding finder pattern regions and grid-aligned center clearance)
        for row in 0..<moduleCount {
            for col in 0..<moduleCount {
                guard shouldDrawDataModule(
                    col: col,
                    row: row,
                    matrix: matrix,
                    bounds: bounds,
                    margin: margin,
                    moduleSize: moduleSize,
                    centerLayout: centerLayout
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
                        radius: moduleSize * (geometry.dotModuleDiameterFraction / 2),
                        forwardWinding: true
                    )
                }
            }
        }

        return path
    }

    private nonisolated static func addFinderPattern(
        to path: CGMutablePath,
        originCol: Int,
        originRow: Int,
        margin: CGFloat,
        moduleSize: CGFloat,
        eyeStyle: QRFinderEyeStyle,
        geometry: PDFGeometryCalibration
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
            let outerRadius = geometry.circleFinderOuterRadiusModules * moduleSize
            let innerRadius = (geometry.circleFinderOuterRadiusModules - geometry.circleFinderRingWidthModules) * moduleSize
            let pupilRadius = (geometry.circleFinderPupilDiameterModules / 2) * moduleSize
            addCircleSubpath(to: path, center: center, radius: outerRadius, forwardWinding: true)
            addCircleSubpath(to: path, center: center, radius: innerRadius, forwardWinding: false)
            addCircleSubpath(to: path, center: center, radius: pupilRadius, forwardWinding: true)
        }
    }

    private nonisolated static func addRectSubpath(to path: CGMutablePath, rect: CGRect, forwardWinding: Bool) {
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

    private nonisolated static func addRoundedRectSubpath(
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

    private nonisolated static func addCircleSubpath(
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

    struct CenterMarkLayout: Sendable {
        let badgeRect: CGRect
        let contentRect: CGRect
        let clearanceRect: CGRect
        let cornerRadius: CGFloat
        let backingShape: QRCenterBackingShape
        let isSymbol: Bool
        let fitMode: QRCenterImageFitMode
    }

    /// Single source of truth for center mark sizing, backing shape, fit mode, and module
    /// clearance shared 1:1 across CoreGraphics PNG, SVG, and Vector PDF pipelines.
    nonisolated static func centerMarkLayout(
        in qrRect: CGRect,
        moduleSize: CGFloat,
        backingShape: QRCenterBackingShape,
        clampedScale: CGFloat,
        isSymbol: Bool,
        fitMode: QRCenterImageFitMode = .fit
    ) -> CenterMarkLayout {
        let qrDimension = min(qrRect.width, qrRect.height)
        let badgeSize = qrDimension * clampedScale
        let badgeRect = CGRect(
            x: qrRect.midX - badgeSize / 2,
            y: qrRect.midY - badgeSize / 2,
            width: badgeSize,
            height: badgeSize
        )

        let effectiveFitMode: QRCenterImageFitMode = isSymbol ? .fit : fitMode
        let contentInsetFraction: CGFloat
        let cornerRadius: CGFloat
        switch backingShape {
        case .none:
            contentInsetFraction = isSymbol ? 0.12 : 0.08
            cornerRadius = 0
        case .circle:
            if isSymbol {
                contentInsetFraction = 0.19
            } else {
                contentInsetFraction = effectiveFitMode == .fill ? 0.12 : 0.16
            }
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
            isSymbol: isSymbol,
            fitMode: effectiveFitMode
        )
    }

    nonisolated static func centerBadgePath(for layout: CenterMarkLayout) -> CGPath {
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

    nonisolated static func centerContentClipCornerRadius(for layout: CenterMarkLayout) -> CGFloat? {
        guard !layout.isSymbol, layout.fitMode == .fill else { return nil }
        switch layout.backingShape {
        case .none:
            return 0
        case .circle:
            return layout.contentRect.width / 2
        case .roundedSquare:
            let contentInset = (layout.badgeRect.width - layout.contentRect.width) / 2
            return max(0, layout.cornerRadius - contentInset)
        }
    }

    nonisolated static func centerContentClipPath(for layout: CenterMarkLayout) -> CGPath? {
        guard !layout.isSymbol, layout.fitMode == .fill else {
            return nil
        }
        switch layout.backingShape {
        case .none:
            return CGPath(rect: layout.contentRect, transform: nil)
        case .circle:
            return CGPath(ellipseIn: layout.contentRect, transform: nil)
        case .roundedSquare:
            let contentInset = (layout.badgeRect.width - layout.contentRect.width) / 2
            let innerRadius = min(max(0, layout.cornerRadius - contentInset), min(layout.contentRect.width, layout.contentRect.height) / 2)
            if innerRadius > 0.001 {
                return CGPath(
                    roundedRect: layout.contentRect,
                    cornerWidth: innerRadius,
                    cornerHeight: innerRadius,
                    transform: nil
                )
            }
            return CGPath(rect: layout.contentRect, transform: nil)
        }
    }

    /// Pre-renders a custom center image into a crisp high-resolution transparent PNG-ready
    /// square `CGImage` matching the exact PNG/PDF aspect-fit or shape-clipped aspect-fill geometry.
    /// Guarantees 1:1 visual parity across Preview, Quick Look, Safari, Chrome, and Figma SVGs.
    nonisolated static func renderCenterMarkImageForSVG(
        centerMark: RenderCenterMark,
        layout: CenterMarkLayout
    ) -> CGImage? {
        let sourceImage = centerMark.cgImage
        guard !centerMark.isSymbol else {
            return sourceImage
        }
        guard sourceImage.width > 0, sourceImage.height > 0 else {
            return nil
        }

        let targetPixels = max(384, min(1024, Int((layout.contentRect.width * 2).rounded())))
        let canvasSize = CGFloat(targetPixels)
        let localContentRect = CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize)
        let scaleFactor = layout.contentRect.width > 0 ? (canvasSize / layout.contentRect.width) : 1

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetPixels,
            height: targetPixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return sourceImage
        }

        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.interpolationQuality = .high

        let imageSize = CGSize(width: sourceImage.width, height: sourceImage.height)
        let drawRect: CGRect
        switch layout.fitMode {
        case .fit:
            drawRect = aspectFitRect(for: imageSize, in: localContentRect)
        case .fill:
            drawRect = aspectFillRect(for: imageSize, in: localContentRect)
        }

        ctx.saveGState()
        if layout.fitMode == .fill {
            let localClipPath: CGPath
            switch layout.backingShape {
            case .circle:
                localClipPath = CGPath(ellipseIn: localContentRect, transform: nil)
            case .roundedSquare:
                let contentInset = (layout.badgeRect.width - layout.contentRect.width) / 2
                let innerRadius = min(max(0, layout.cornerRadius - contentInset) * scaleFactor, canvasSize / 2)
                if innerRadius > 0.001 {
                    localClipPath = CGPath(
                        roundedRect: localContentRect,
                        cornerWidth: innerRadius,
                        cornerHeight: innerRadius,
                        transform: nil
                    )
                } else {
                    localClipPath = CGPath(rect: localContentRect, transform: nil)
                }
            case .none:
                localClipPath = CGPath(rect: localContentRect, transform: nil)
            }
            ctx.addPath(localClipPath)
            ctx.clip()
        }

        ctx.draw(sourceImage, in: drawRect)
        ctx.restoreGState()

        return ctx.makeImage()
    }
}
