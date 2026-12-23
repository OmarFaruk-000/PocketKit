//
//  QRCodeService+PDF.swift
//  PocketKit
//
//  True vector PDF rendering engine with sRGB, CMYK (print-safe 100% K-only
//  black), and Grayscale color-space calibration, matching PNG and SVG
//  geometry, gradients, center marks, transparency, and CoreText captions 1:1.
//

import SwiftUI
import AppKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText

extension QRCodeService {
    /// Default print-friendly vector page width in points (512 × 512 pt square
    /// without a caption; expands height proportionally when captioned).
    nonisolated static let defaultPDFPageDimension: CGFloat = 512

    /// Shared thread-safe CoreImage context reused across off-main-actor QR matrix extractions.
    private nonisolated static let sharedCIContext = CIContext()

    // MARK: - Sendable PDF Render Job

    struct PDFRGBAColor: Sendable, Hashable {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat

        init(color: Color, fallback: NSColor) {
            let srgb = NSColor(color).usingColorSpace(.sRGB)
                ?? fallback.usingColorSpace(.sRGB)
                ?? fallback
            self.r = min(1, max(0, srgb.redComponent))
            self.g = min(1, max(0, srgb.greenComponent))
            self.b = min(1, max(0, srgb.blueComponent))
            self.a = min(1, max(0, srgb.alphaComponent))
        }
    }

    enum PDFCenterMark: Sendable {
        case customImage(CGImage)
        case symbolMask(CGImage)

        nonisolated var cgImage: CGImage {
            switch self {
            case .customImage(let image), .symbolMask(let image):
                return image
            }
        }

        nonisolated var isSymbol: Bool {
            if case .symbolMask = self { return true }
            return false
        }
    }

    struct PDFCaptionSpec: Sendable {
        let text: String
        let fontStyle: QRCaptionFontStyle
        let weight: QRCaptionWeight
        let fittedFontSize: CGFloat
        let bandHeight: CGFloat
        let textCenterY: CGFloat
        let qrOffsetY: CGFloat
    }

    struct PDFGeometryCalibration: Sendable {
        let dotModuleDiameterFraction: CGFloat
        let circleFinderOuterRadiusModules: CGFloat
        let circleFinderRingWidthModules: CGFloat
        let circleFinderPupilDiameterModules: CGFloat
        let clampedCenterScale: CGFloat
    }

    struct PDFRenderJob: Sendable {
        let payload: String
        let correctionLevel: QRCorrectionLevel
        let foregroundRGBA: PDFRGBAColor
        let backgroundRGBA: PDFRGBAColor
        let gradientEndRGBA: PDFRGBAColor
        let captionRGBA: PDFRGBAColor
        let pageDimension: CGFloat
        let margin: CGFloat
        let centerMark: PDFCenterMark?
        let caption: PDFCaptionSpec?
        let style: QRStyleOptions
        let autoBoostErrorCorrection: Bool
        let colorSpace: QRPDFColorSpace
        let geometry: PDFGeometryCalibration
    }

    // MARK: - Public Entry Points

    /// Captures all UI-derived inputs into a `Sendable` job so vector PDF
    /// generation can run safely on any actor or background task.
    func preparePDFRenderJob(
        payload: String,
        correctionLevel: QRCorrectionLevel,
        foregroundColor: Color,
        backgroundColor: Color,
        pageDimension: CGFloat = QRCodeService.defaultPDFPageDimension,
        margin: CGFloat = 2,
        logo: NSImage? = nil,
        style: QRStyleOptions = .default,
        autoBoostErrorCorrection: Bool = true,
        colorSpace: QRPDFColorSpace = .sRGB
    ) -> PDFRenderJob? {
        guard !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              pageDimension > 0 else {
            return nil
        }

        let foregroundRGBA = PDFRGBAColor(color: foregroundColor, fallback: .black)
        let backgroundRGBA = PDFRGBAColor(color: backgroundColor, fallback: .white)
        let gradientEndRGBA = PDFRGBAColor(color: style.gradientEndColor, fallback: .black)
        let captionRGBA = style.useCustomCaptionColor
            ? PDFRGBAColor(color: style.captionColor, fallback: .black)
            : foregroundRGBA

        // Render SF Symbol at full opacity so its alpha channel acts as a crisp mask
        // tinted directly with the target PDF color space (sRGB / CMYK / Grayscale).
        let resolvedMark = resolveCenterMark(
            logo: logo,
            symbolName: style.centerSymbolName,
            tintColor: .black,
            dimension: pageDimension,
            scale: style.centerScale
        )
        let pdfCenterMark: PDFCenterMark? = resolvedMark.map { mark in
            switch mark {
            case .customImage(let image):
                return .customImage(image)
            case .symbol(let image):
                return .symbolMask(image)
            }
        }

        let captionLayout = computeCaptionLayout(for: style, qrDimension: pageDimension)
        let captionSpec: PDFCaptionSpec? = captionLayout.map { layout in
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

        return PDFRenderJob(
            payload: payload,
            correctionLevel: correctionLevel,
            foregroundRGBA: foregroundRGBA,
            backgroundRGBA: backgroundRGBA,
            gradientEndRGBA: gradientEndRGBA,
            captionRGBA: captionRGBA,
            pageDimension: pageDimension,
            margin: margin,
            centerMark: pdfCenterMark,
            caption: captionSpec,
            style: style,
            autoBoostErrorCorrection: autoBoostErrorCorrection,
            colorSpace: colorSpace,
            geometry: geometry
        )
    }

    /// Generates a true-vector single-page PDF document calibrated to `colorSpace`.
    func generatePDF(
        payload: String,
        correctionLevel: QRCorrectionLevel,
        foregroundColor: Color,
        backgroundColor: Color,
        pageDimension: CGFloat = QRCodeService.defaultPDFPageDimension,
        margin: CGFloat = 2,
        logo: NSImage? = nil,
        style: QRStyleOptions = .default,
        autoBoostErrorCorrection: Bool = true,
        colorSpace: QRPDFColorSpace = .sRGB
    ) -> Data? {
        guard let job = preparePDFRenderJob(
            payload: payload,
            correctionLevel: correctionLevel,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            pageDimension: pageDimension,
            margin: margin,
            logo: logo,
            style: style,
            autoBoostErrorCorrection: autoBoostErrorCorrection,
            colorSpace: colorSpace
        ) else {
            return nil
        }
        return Self.renderPDF(job: job)
    }

    /// `Sendable`-safe vector PDF renderer producing crisp CoreGraphics vector paths,
    /// calibrated sRGB / CMYK / Grayscale fills & gradients, center marks, and CoreText captions.
    nonisolated static func renderPDF(job: PDFRenderJob) -> Data? {
        guard !job.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              job.pageDimension > 0 else {
            return nil
        }

        let matrix = extractPDFQRMatrix(
            payload: job.payload,
            correctionLevel: job.correctionLevel,
            hasCenterMark: job.centerMark != nil,
            autoBoostErrorCorrection: job.autoBoostErrorCorrection
        )
        guard !matrix.isEmpty else { return nil }

        let moduleCount = matrix.count
        let totalModules = CGFloat(moduleCount) + job.margin * 2
        guard totalModules > 0 else { return nil }

        let pageWidth = job.pageDimension
        let pageHeight = job.pageDimension + (job.caption?.bandHeight ?? 0)
        let moduleSize = pageWidth / totalModules

        let targetColorSpace = makePDFColorSpace(for: job.colorSpace)
        let fgColor = makePDFCGColor(
            from: job.foregroundRGBA,
            colorSpace: job.colorSpace,
            targetCGColorSpace: targetColorSpace
        )
        let bgColor = makePDFCGColor(
            from: job.backgroundRGBA,
            colorSpace: job.colorSpace,
            targetCGColorSpace: targetColorSpace
        )
        let gradientEndColor = makePDFCGColor(
            from: job.gradientEndRGBA,
            colorSpace: job.colorSpace,
            targetCGColorSpace: targetColorSpace
        )
        let captionColor = makePDFCGColor(
            from: job.captionRGBA,
            colorSpace: job.colorSpace,
            targetCGColorSpace: targetColorSpace
        )

        let pdfData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return nil
        }

        ctx.beginPDFPage(nil)

        // Flip to top-down coordinate space so PDF vector geometry matches PNG and SVG 1:1
        ctx.translateBy(x: 0, y: pageHeight)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        // 1. Background fill across the full mediaBox (omitted when transparent)
        if !job.style.isTransparentBackground {
            ctx.setFillColor(bgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        }

        let bounds = qrBounds(in: matrix)
        let qrRect = qrSymbolRect(
            moduleCount: moduleCount,
            bounds: bounds,
            margin: job.margin,
            moduleSize: moduleSize
        )

        let centerLayout: CenterMarkLayout? = job.centerMark.map { mark in
            centerMarkLayout(
                in: qrRect,
                moduleSize: moduleSize,
                backingShape: job.style.centerBackingShape,
                clampedScale: job.geometry.clampedCenterScale,
                isSymbol: mark.isSymbol,
                fitMode: job.style.centerImageFitMode
            )
        }

        // Build unified vector path (3 finder eyes + grid-aligned non-excluded data modules)
        let qrPath = buildPDFQRPath(
            matrix: matrix,
            moduleCount: moduleCount,
            bounds: bounds,
            margin: job.margin,
            moduleSize: moduleSize,
            style: job.style,
            geometry: job.geometry,
            centerLayout: centerLayout
        )

        // 2. QR Symbol Group (shifted downward when caption sits at top)
        ctx.saveGState()
        if let qrOffsetY = job.caption?.qrOffsetY, qrOffsetY > 0 {
            ctx.translateBy(x: 0, y: qrOffsetY)
        }

        // Draw opaque backing badge behind the grid-aligned QR path so remaining modules are never sliced
        if !job.style.isTransparentBackground,
           job.backgroundRGBA.a >= 0.999,
           let layout = centerLayout,
           layout.backingShape != .none {
            ctx.setFillColor(bgColor)
            ctx.addPath(centerBadgePath(for: layout))
            ctx.fillPath()
        }

        // Draw QR vector paths (solid or linear gradient)
        ctx.saveGState()
        if job.style.useGradient {
            ctx.addPath(qrPath)
            ctx.clip()

            let (startPoint, endPoint) = gradientEndpoints(for: job.style.gradientDirection, in: qrRect)
            if let gradient = CGGradient(
                colorsSpace: targetColorSpace,
                colors: [fgColor, gradientEndColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    gradient,
                    start: startPoint,
                    end: endPoint,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
        } else {
            ctx.setFillColor(fgColor)
            ctx.addPath(qrPath)
            ctx.fillPath()
        }
        ctx.restoreGState()

        // 3. Center Mark (tinted SF Symbol or custom image with native CG path clipping + Fit/Fill)
        if let centerMark = job.centerMark, let layout = centerLayout {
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

            // Flip locally around drawRect so CGImage/mask renders right-side up in top-down space
            ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high

            switch centerMark {
            case .symbolMask(let maskImage):
                // Clip to the SF Symbol alpha shape and fill strictly in the target PDF color space
                ctx.clip(to: drawRect, mask: maskImage)
                ctx.setFillColor(fgColor)
                ctx.fill(drawRect)

            case .customImage(let customImage):
                if job.colorSpace == .grayscale || job.colorSpace == .cmyk {
                    let calibrated = calibrateCustomLogoForPDF(
                        customImage,
                        colorSpace: job.colorSpace,
                        targetColorSpace: targetColorSpace
                    )
                    if let alphaMask = calibrated.alphaMask {
                        ctx.clip(to: drawRect, mask: alphaMask)
                    }
                    ctx.draw(calibrated.image, in: drawRect)
                } else {
                    ctx.draw(customImage, in: drawRect)
                }
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()

        // 4. Crisp Vector Caption Text (CoreText CTLineDraw in target color space)
        if let caption = job.caption {
            drawPDFCaption(
                caption,
                in: ctx,
                pageWidth: pageWidth,
                color: captionColor
            )
        }

        ctx.endPDFPage()
        ctx.closePDF()

        return pdfData.length > 0 ? (pdfData as Data) : nil
    }

    // MARK: - Color Space Calibration (sRGB, Print-Safe CMYK, Grayscale)

    /// Calibrates a custom center logo `CGImage` into `targetColorSpace` (`.grayscale` or `.cmyk`)
    /// while preserving crisp alpha transparency via an unpremultiplied straight-RGB conversion
    /// paired with a separate 8-bit `DeviceGray` soft alpha mask for `CGContext.clip(to:mask:)`.
    private nonisolated static func calibrateCustomLogoForPDF(
        _ customImage: CGImage,
        colorSpace: QRPDFColorSpace,
        targetColorSpace: CGColorSpace
    ) -> (image: CGImage, alphaMask: CGImage?) {
        guard colorSpace == .grayscale || colorSpace == .cmyk else {
            return (customImage, nil)
        }

        let width = customImage.width
        let height = customImage.height
        guard width > 0, height > 0 else {
            return (customImage, nil)
        }

        let sourceHasAlpha: Bool
        switch customImage.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            sourceHasAlpha = false
        default:
            sourceHasAlpha = true
        }

        // Fast path for opaque logos: CoreGraphics ICC-converts directly into targetColorSpace.
        if !sourceHasAlpha {
            if let converted = renderOpaqueImage(customImage, into: targetColorSpace) {
                return (converted, nil)
            }
            return (customImage, nil)
        }

        // Render source into 8-bit premultiplied sRGB so we can separate an 8-bit DeviceGray
        // alpha mask and unpremultiply RGB channels prior to ICC conversion into Gray/CMYK.
        let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let rgbaBytesPerRow = width * 4
        var rgbaPixels = [UInt8](repeating: 0, count: height * rgbaBytesPerRow)

        let extractedRGBA: Bool = rgbaPixels.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let rgbaCtx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: rgbaBytesPerRow,
                      space: srgbSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            rgbaCtx.interpolationQuality = .high
            rgbaCtx.draw(customImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard extractedRGBA else {
            if let converted = renderOpaqueImage(customImage, into: targetColorSpace) {
                return (converted, nil)
            }
            return (customImage, nil)
        }

        let pixelCount = width * height
        var alphaBytes = [UInt8](repeating: 255, count: pixelCount)
        var opaqueRGBX = [UInt8](repeating: 255, count: pixelCount * 4)
        var hasAnyTransparency = false

        for i in 0..<pixelCount {
            let base = i * 4
            let a = rgbaPixels[base + 3]
            alphaBytes[i] = a
            if a < 255 {
                hasAnyTransparency = true
            }
            if a == 255 {
                opaqueRGBX[base] = rgbaPixels[base]
                opaqueRGBX[base + 1] = rgbaPixels[base + 1]
                opaqueRGBX[base + 2] = rgbaPixels[base + 2]
                opaqueRGBX[base + 3] = 255
            } else if a > 0 {
                let alphaInt = Int(a)
                let half = alphaInt / 2
                opaqueRGBX[base] = UInt8(min(255, (Int(rgbaPixels[base]) * 255 + half) / alphaInt))
                opaqueRGBX[base + 1] = UInt8(min(255, (Int(rgbaPixels[base + 1]) * 255 + half) / alphaInt))
                opaqueRGBX[base + 2] = UInt8(min(255, (Int(rgbaPixels[base + 2]) * 255 + half) / alphaInt))
                opaqueRGBX[base + 3] = 255
            } else {
                opaqueRGBX[base] = 255
                opaqueRGBX[base + 1] = 255
                opaqueRGBX[base + 2] = 255
                opaqueRGBX[base + 3] = 255
            }
        }

        if !hasAnyTransparency {
            if let converted = renderOpaqueImage(customImage, into: targetColorSpace) {
                return (converted, nil)
            }
            return (customImage, nil)
        }

        let opaqueRGBData = Data(opaqueRGBX)
        guard let rgbProvider = CGDataProvider(data: opaqueRGBData as CFData),
              let opaqueRGBImage = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: rgbaBytesPerRow,
                  space: srgbSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: rgbProvider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ),
              let calibratedImage = renderOpaqueImage(opaqueRGBImage, into: targetColorSpace) else {
            return (customImage, nil)
        }

        let alphaData = Data(alphaBytes)
        let alphaMask: CGImage?
        if let alphaProvider = CGDataProvider(data: alphaData as CFData) {
            alphaMask = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: alphaProvider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
            )
        } else {
            alphaMask = nil
        }

        return (calibratedImage, alphaMask)
    }

    private nonisolated static func renderOpaqueImage(
        _ image: CGImage,
        into targetColorSpace: CGColorSpace
    ) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: targetColorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private nonisolated static func makePDFColorSpace(for colorSpace: QRPDFColorSpace) -> CGColorSpace {
        switch colorSpace {
        case .sRGB:
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        case .cmyk:
            return CGColorSpace(name: CGColorSpace.genericCMYK) ?? CGColorSpaceCreateDeviceCMYK()
        case .grayscale:
            return CGColorSpace(name: CGColorSpace.genericGrayGamma2_2) ?? CGColorSpaceCreateDeviceGray()
        }
    }

    private nonisolated static func makePDFCGColor(
        from rgba: PDFRGBAColor,
        colorSpace: QRPDFColorSpace,
        targetCGColorSpace: CGColorSpace
    ) -> CGColor {
        let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let srgbColor = CGColor(
            colorSpace: srgbSpace,
            components: [rgba.r, rgba.g, rgba.b, rgba.a]
        ) ?? CGColor(red: rgba.r, green: rgba.g, blue: rgba.b, alpha: rgba.a)

        switch colorSpace {
        case .sRGB:
            return CGColor(
                colorSpace: targetCGColorSpace,
                components: [rgba.r, rgba.g, rgba.b, rgba.a]
            ) ?? srgbColor

        case .cmyk:
            // Emit true 100% K-only black for pure/near-pure black to avoid 4-color registration blur
            if rgba.r <= 0.02 && rgba.g <= 0.02 && rgba.b <= 0.02 {
                return CGColor(
                    colorSpace: targetCGColorSpace,
                    components: [0, 0, 0, 1, rgba.a]
                ) ?? srgbColor
            }
            // Emit 0% ink across all plates for pure/near-pure white
            if rgba.r >= 0.98 && rgba.g >= 0.98 && rgba.b >= 0.98 {
                return CGColor(
                    colorSpace: targetCGColorSpace,
                    components: [0, 0, 0, 0, rgba.a]
                ) ?? srgbColor
            }
            if let converted = srgbColor.converted(
                to: targetCGColorSpace,
                intent: .relativeColorimetric,
                options: nil
            ) {
                return converted
            }
            // Analytic fallback if ICC conversion is unavailable
            let k = 1.0 - max(rgba.r, max(rgba.g, rgba.b))
            if k >= 0.999 {
                return CGColor(colorSpace: targetCGColorSpace, components: [0, 0, 0, 1, rgba.a]) ?? srgbColor
            }
            let denom = 1.0 - k
            let c = (1.0 - rgba.r - k) / denom
            let m = (1.0 - rgba.g - k) / denom
            let y = (1.0 - rgba.b - k) / denom
            return CGColor(colorSpace: targetCGColorSpace, components: [c, m, y, k, rgba.a]) ?? srgbColor

        case .grayscale:
            if rgba.r <= 0.02 && rgba.g <= 0.02 && rgba.b <= 0.02 {
                return CGColor(colorSpace: targetCGColorSpace, components: [0, rgba.a]) ?? srgbColor
            }
            if rgba.r >= 0.98 && rgba.g >= 0.98 && rgba.b >= 0.98 {
                return CGColor(colorSpace: targetCGColorSpace, components: [1, rgba.a]) ?? srgbColor
            }
            if let converted = srgbColor.converted(
                to: targetCGColorSpace,
                intent: .relativeColorimetric,
                options: nil
            ) {
                return converted
            }
            let luminance = 0.2126 * rgba.r + 0.7152 * rgba.g + 0.0722 * rgba.b
            return CGColor(colorSpace: targetCGColorSpace, components: [luminance, rgba.a]) ?? srgbColor
        }
    }

    // MARK: - Matrix Extraction

    nonisolated static func extractPDFQRMatrix(
        payload: String,
        correctionLevel: QRCorrectionLevel,
        hasCenterMark: Bool,
        autoBoostErrorCorrection: Bool
    ) -> [[Bool]] {
        let data = Data(payload.utf8)
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")
        let effectiveLevel = (autoBoostErrorCorrection && hasCenterMark) ? "H" : correctionLevel.rawValue
        filter.setValue(effectiveLevel, forKey: "inputCorrectionLevel")

        guard let outputCIImage = filter.outputImage else { return [] }

        let extent = outputCIImage.extent
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard width > 0, height > 0 else { return [] }

        guard let cgImage = sharedCIContext.createCGImage(outputCIImage, from: extent) else {
            return []
        }

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 255, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let rendered: Bool = pixels.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let bitmapCtx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            bitmapCtx.interpolationQuality = .none
            bitmapCtx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard rendered else { return [] }

        var matrix: [[Bool]] = Array(repeating: Array(repeating: false, count: width), count: height)
        for y in 0..<height {
            for x in 0..<width {
                let byteIndex = y * bytesPerRow + x * 4
                let r = pixels[byteIndex]
                let g = pixels[byteIndex + 1]
                let b = pixels[byteIndex + 2]
                let luminance = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
                matrix[y][x] = luminance < 128
            }
        }
        return matrix
    }

    // MARK: - CoreText Vector Caption Drawing

    private nonisolated static func resolvePDFCaptionFont(
        fontStyle: QRCaptionFontStyle,
        weight: QRCaptionWeight,
        pointSize: CGFloat
    ) -> CTFont {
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
            return designedFont as CTFont
        }
        return baseFont as CTFont
    }

    nonisolated static func drawPDFCaption(
        _ caption: PDFCaptionSpec,
        in ctx: CGContext,
        pageWidth: CGFloat,
        color: CGColor
    ) {
        let font = resolvePDFCaptionFont(
            fontStyle: caption.fontStyle,
            weight: caption.weight,
            pointSize: caption.fittedFontSize
        )
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let attributed = NSAttributedString(string: caption.text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)

        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let textX = (pageWidth - lineWidth) / 2
        // Center glyph ascent/descent around y = 0 to match PNG and SVG dominant-baseline="central"
        let baselineY = (descent - ascent) / 2

        ctx.saveGState()
        ctx.setShouldSmoothFonts(false)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.setAllowsFontSubpixelPositioning(true)
        // Flip locally around caption.textCenterY so CoreText renders right-side up in top-down space
        ctx.translateBy(x: 0, y: caption.textCenterY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: textX, y: baselineY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - True Vector CGPath Construction

    private nonisolated static func buildPDFQRPath(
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
            addPDFFinderPattern(
                to: path,
                originCol: origin.col,
                originRow: origin.row,
                margin: margin,
                moduleSize: moduleSize,
                eyeStyle: style.finderEyeStyle,
                geometry: geometry
            )
        }

        // 2. Data Modules (exact floating-point vector coordinates with subtle seam bleed for sharp squares)
        let sharpSeamBleed = moduleSize * 0.02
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

                let px = (margin + CGFloat(col)) * moduleSize
                let py = (margin + CGFloat(row)) * moduleSize

                switch style.moduleStyle {
                case .sharp:
                    let hasRightNeighbor = (col + 1 < moduleCount)
                        && shouldDrawDataModule(
                            col: col + 1,
                            row: row,
                            matrix: matrix,
                            bounds: bounds,
                            margin: margin,
                            moduleSize: moduleSize,
                            centerLayout: centerLayout
                        )
                    let hasBottomNeighbor = (row + 1 < moduleCount)
                        && shouldDrawDataModule(
                            col: col,
                            row: row + 1,
                            matrix: matrix,
                            bounds: bounds,
                            margin: margin,
                            moduleSize: moduleSize,
                            centerLayout: centerLayout
                        )
                    let rect = CGRect(
                        x: px,
                        y: py,
                        width: moduleSize + (hasRightNeighbor ? sharpSeamBleed : 0),
                        height: moduleSize + (hasBottomNeighbor ? sharpSeamBleed : 0)
                    )
                    addPDFRectSubpath(to: path, rect: rect, forwardWinding: true)

                case .rounded:
                    let rect = CGRect(x: px, y: py, width: moduleSize, height: moduleSize)
                    addPDFRoundedRectSubpath(
                        to: path,
                        rect: rect,
                        cornerRadius: moduleSize * 0.34,
                        forwardWinding: true
                    )

                case .dots:
                    let center = CGPoint(x: px + 0.5 * moduleSize, y: py + 0.5 * moduleSize)
                    addPDFCircleSubpath(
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

    private nonisolated static func addPDFFinderPattern(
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
            let outerRect = CGRect(x: baseX, y: baseY, width: 7 * moduleSize, height: 7 * moduleSize)
            let holeRect = CGRect(x: baseX + moduleSize, y: baseY + moduleSize, width: 5 * moduleSize, height: 5 * moduleSize)
            let pupilRect = CGRect(x: baseX + 2 * moduleSize, y: baseY + 2 * moduleSize, width: 3 * moduleSize, height: 3 * moduleSize)

            addPDFRectSubpath(to: path, rect: outerRect, forwardWinding: true)
            addPDFRectSubpath(to: path, rect: holeRect, forwardWinding: false)
            addPDFRectSubpath(to: path, rect: pupilRect, forwardWinding: true)

        case .soft:
            let outerRect = CGRect(x: baseX, y: baseY, width: 7 * moduleSize, height: 7 * moduleSize)
            let holeRect = CGRect(x: baseX + moduleSize, y: baseY + moduleSize, width: 5 * moduleSize, height: 5 * moduleSize)
            let pupilRect = CGRect(x: baseX + 2 * moduleSize, y: baseY + 2 * moduleSize, width: 3 * moduleSize, height: 3 * moduleSize)

            addPDFRoundedRectSubpath(to: path, rect: outerRect, cornerRadius: 1.8 * moduleSize, forwardWinding: true)
            addPDFRoundedRectSubpath(to: path, rect: holeRect, cornerRadius: 0.8 * moduleSize, forwardWinding: false)
            addPDFRoundedRectSubpath(to: path, rect: pupilRect, cornerRadius: 0.85 * moduleSize, forwardWinding: true)

        case .circle:
            let center = CGPoint(x: baseX + 3.5 * moduleSize, y: baseY + 3.5 * moduleSize)
            let outerRadius = geometry.circleFinderOuterRadiusModules * moduleSize
            let innerRadius = (geometry.circleFinderOuterRadiusModules - geometry.circleFinderRingWidthModules) * moduleSize
            let pupilRadius = (geometry.circleFinderPupilDiameterModules / 2) * moduleSize

            addPDFCircleSubpath(to: path, center: center, radius: outerRadius, forwardWinding: true)
            addPDFCircleSubpath(to: path, center: center, radius: innerRadius, forwardWinding: false)
            addPDFCircleSubpath(to: path, center: center, radius: pupilRadius, forwardWinding: true)
        }
    }

    private nonisolated static func addPDFRectSubpath(
        to path: CGMutablePath,
        rect: CGRect,
        forwardWinding: Bool
    ) {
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

    private nonisolated static func addPDFRoundedRectSubpath(
        to path: CGMutablePath,
        rect: CGRect,
        cornerRadius: CGFloat,
        forwardWinding: Bool
    ) {
        let r = min(cornerRadius, min(rect.width, rect.height) / 2)
        guard r > 0.001 else {
            addPDFRectSubpath(to: path, rect: rect, forwardWinding: forwardWinding)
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

    private nonisolated static func addPDFCircleSubpath(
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
}
