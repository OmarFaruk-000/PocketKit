//
//  QRCodeService+SVG.swift
//  PocketKit
//
//  Vector SVG generation (shapes, gradients, center marks, XML escaping,
//  caption <text>) and Apple Vision QR scan verification, moved verbatim
//  from QRCodeService.swift (behavior unchanged).
//

import SwiftUI
import AppKit
import Vision

extension QRCodeService {
    private nonisolated static let posixLocale = Locale(identifier: "en_US_POSIX")

    // MARK: - Unified SVG Renderer

    func generateSVG(
        matrix: [[Bool]],
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        margin: CGFloat,
        centerMark: ResolvedCenterMark?,
        captionLayout: CaptionLayout?,
        style: QRStyleOptions
    ) -> String {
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

        return Self.generateSVGCore(
            matrix: matrix,
            foregroundRGBA: foregroundRGBA,
            backgroundRGBA: backgroundRGBA,
            gradientEndRGBA: gradientEndRGBA,
            captionRGBA: captionRGBA,
            dimension: dimension,
            margin: margin,
            centerMark: renderCenterMark,
            caption: captionSpec,
            style: style,
            geometry: geometry
        )
    }

    nonisolated static func generateSVGCore(
        matrix: [[Bool]],
        foregroundRGBA: PDFRGBAColor,
        backgroundRGBA: PDFRGBAColor,
        gradientEndRGBA: PDFRGBAColor,
        captionRGBA: PDFRGBAColor,
        dimension: CGFloat,
        margin: CGFloat,
        centerMark: RenderCenterMark?,
        caption: PDFCaptionSpec?,
        style: QRStyleOptions,
        geometry: PDFGeometryCalibration
    ) -> String {
        let moduleCount = matrix.count
        let totalModules = CGFloat(moduleCount) + margin * 2
        guard totalModules > 0 else { return "" }

        let moduleSize = dimension / totalModules
        let totalHeight = dimension + (caption?.bandHeight ?? 0)

        let fgHex = hexString(for: foregroundRGBA)
        let bgHex = hexString(for: backgroundRGBA)
        let gradientEndHex = hexString(for: gradientEndRGBA)
        let bgOpacityAttr = backgroundRGBA.a < 0.999 ? " fill-opacity=\"\(svgNum(backgroundRGBA.a))\"" : ""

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
        // Pre-render custom center images into a high-res transparent PNG matching PNG/PDF 1:1
        // so Preview, Quick Look, Safari, Chrome, and Figma render Fit/Fill identically without
        // `preserveAspectRatio="slice"` or clip-path viewer quirks.
        let centerMarkBase64: String? = if let centerMark, let centerLayout,
                                           let preparedImage = renderCenterMarkImageForSVG(centerMark: centerMark, layout: centerLayout) {
            {
                let encoded = cgImageToBase64(preparedImage)
                return encoded.isEmpty ? nil : encoded
            }()
        } else {
            nil
        }
        let hasValidCenterMark = centerMarkBase64 != nil && centerLayout != nil
        let activeCenterLayout: CenterMarkLayout? = hasValidCenterMark ? centerLayout : nil
        let needsCutoutMask: Bool = if let activeCenterLayout, style.isTransparentBackground {
            activeCenterLayout.backingShape != .none
        } else {
            false
        }

        let dimensionStr = svgNum(dimension)
        let totalHeightStr = svgNum(totalHeight)

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg width="\(dimensionStr)" height="\(totalHeightStr)" viewBox="0 0 \(dimensionStr) \(totalHeightStr)" xmlns="http://www.w3.org/2000/svg">

        """

        // Emit <defs> for gradient and transparent-BG cutout mask
        let needsDefs = style.useGradient || needsCutoutMask
        if needsDefs {
            svg += "  <defs>\n"

            if style.useGradient {
                let (startPoint, endPoint) = gradientEndpoints(for: style.gradientDirection, in: qrRect)
                let startOpacityAttr = foregroundRGBA.a < 0.999 ? " stop-opacity=\"\(svgNum(foregroundRGBA.a))\"" : ""
                let endOpacityAttr = gradientEndRGBA.a < 0.999 ? " stop-opacity=\"\(svgNum(gradientEndRGBA.a))\"" : ""
                svg += """
                    <linearGradient id="qr-fg-gradient" gradientUnits="userSpaceOnUse" x1="\(svgNum(startPoint.x))" y1="\(svgNum(startPoint.y))" x2="\(svgNum(endPoint.x))" y2="\(svgNum(endPoint.y))">
                      <stop offset="0%" stop-color="\(fgHex)"\(startOpacityAttr)/>
                      <stop offset="100%" stop-color="\(gradientEndHex)"\(endOpacityAttr)/>
                    </linearGradient>

                """
            }

            if needsCutoutMask, let layout = activeCenterLayout {
                // Scoped strictly to `contentRect` (which intersects zero remaining grid-excluded modules)
                // so the transparent center stays cleanly knocked out without slicing any surrounding module.
                svg += "    <mask id=\"qr-logo-cutout\" maskUnits=\"userSpaceOnUse\" x=\"0\" y=\"0\" width=\"\(dimensionStr)\" height=\"\(dimensionStr)\">\n"
                svg += "      <rect width=\"\(dimensionStr)\" height=\"\(dimensionStr)\" fill=\"#FFFFFF\"/>\n"
                switch layout.backingShape {
                case .circle:
                    svg += "      <circle cx=\"\(svgNum(layout.contentRect.midX))\" cy=\"\(svgNum(layout.contentRect.midY))\" r=\"\(svgNum(layout.contentRect.width / 2))\" fill=\"#000000\"/>\n"
                case .roundedSquare:
                    let contentInset = (layout.badgeRect.width - layout.contentRect.width) / 2
                    let innerRadius = max(0, layout.cornerRadius - contentInset)
                    svg += "      <rect x=\"\(svgNum(layout.contentRect.origin.x))\" y=\"\(svgNum(layout.contentRect.origin.y))\" width=\"\(svgNum(layout.contentRect.width))\" height=\"\(svgNum(layout.contentRect.height))\" rx=\"\(svgNum(innerRadius))\" fill=\"#000000\"/>\n"
                case .none:
                    break
                }
                svg += "    </mask>\n"
            }

            svg += "  </defs>\n"
        }

        // Background rect omitted when transparent background is enabled
        if !style.isTransparentBackground {
            svg += "  <rect width=\"\(dimensionStr)\" height=\"\(totalHeightStr)\" fill=\"\(bgHex)\"\(bgOpacityAttr)/>\n"
        }

        // Build unified SVG path matching CoreGraphics PNG & Vector PDF geometry 1:1
        var pathData = ""

        // 1. Finder Patterns (3 standard 7x7 corners)
        for origin in finderOrigins(in: bounds) {
            appendSVGFinderPattern(
                to: &pathData,
                originCol: origin.col,
                originRow: origin.row,
                margin: margin,
                moduleSize: moduleSize,
                eyeStyle: style.finderEyeStyle,
                geometry: geometry
            )
        }

        // 2. Data Modules (excluding finder pattern regions and grid-aligned center clearance)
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
                    centerLayout: activeCenterLayout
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
                            centerLayout: activeCenterLayout
                        )
                    let hasBottomNeighbor = (row + 1 < moduleCount)
                        && shouldDrawDataModule(
                            col: col,
                            row: row + 1,
                            matrix: matrix,
                            bounds: bounds,
                            margin: margin,
                            moduleSize: moduleSize,
                            centerLayout: activeCenterLayout
                        )
                    let w = moduleSize + (hasRightNeighbor ? sharpSeamBleed : 0)
                    let h = moduleSize + (hasBottomNeighbor ? sharpSeamBleed : 0)
                    appendSVGRect(to: &pathData, x: px, y: py, width: w, height: h, clockwise: true)

                case .rounded:
                    appendSVGRoundedRect(
                        to: &pathData,
                        x: px,
                        y: py,
                        width: moduleSize,
                        height: moduleSize,
                        radius: moduleSize * 0.34,
                        clockwise: true
                    )

                case .dots:
                    appendSVGCircle(
                        to: &pathData,
                        cx: px + 0.5 * moduleSize,
                        cy: py + 0.5 * moduleSize,
                        radius: moduleSize * (geometry.dotModuleDiameterFraction / 2),
                        clockwise: true
                    )
                }
            }
        }

        let fillValue = style.useGradient ? "url(#qr-fg-gradient)" : fgHex
        let fillOpacityAttr = (!style.useGradient && foregroundRGBA.a < 0.999)
            ? " fill-opacity=\"\(svgNum(foregroundRGBA.a))\""
            : ""
        let maskAttr = needsCutoutMask
            ? " mask=\"url(#qr-logo-cutout)\""
            : ""

        if let qrOffsetY = caption?.qrOffsetY, qrOffsetY > 0 {
            svg += "  <g transform=\"translate(0, \(svgNum(qrOffsetY)))\">\n"
        } else {
            svg += "  <g>\n"
        }

        // Native SVG backing shape placed behind the grid-aligned QR path so remaining modules are never sliced
        if !style.isTransparentBackground, backgroundRGBA.a >= 0.999, let layout = activeCenterLayout {
            switch layout.backingShape {
            case .circle:
                svg += "    <circle cx=\"\(svgNum(layout.badgeRect.midX))\" cy=\"\(svgNum(layout.badgeRect.midY))\" r=\"\(svgNum(layout.badgeRect.width / 2))\" fill=\"\(bgHex)\"\(bgOpacityAttr)/>\n"
            case .roundedSquare:
                svg += "    <rect x=\"\(svgNum(layout.badgeRect.origin.x))\" y=\"\(svgNum(layout.badgeRect.origin.y))\" width=\"\(svgNum(layout.badgeRect.width))\" height=\"\(svgNum(layout.badgeRect.height))\" rx=\"\(svgNum(layout.cornerRadius))\" fill=\"\(bgHex)\"\(bgOpacityAttr)/>\n"
            case .none:
                break
            }
        }

        svg += "    <path d=\"\(pathData)\" fill=\"\(fillValue)\"\(fillOpacityAttr)\(maskAttr)/>\n"

        // Center mark (SF Symbol or pre-rendered Fit/Fill transparent PNG) — exact 1:1 parity with PNG & PDF
        if let base64 = centerMarkBase64, let layout = activeCenterLayout {
            svg += "    <image href=\"data:image/png;base64,\(base64)\" x=\"\(svgNum(layout.contentRect.origin.x))\" y=\"\(svgNum(layout.contentRect.origin.y))\" width=\"\(svgNum(layout.contentRect.width))\" height=\"\(svgNum(layout.contentRect.height))\" preserveAspectRatio=\"xMidYMid meet\"/>\n"
        }

        svg += "  </g>\n"

        if let caption {
            let escapedText = escapeXMLString(caption.text)
            let captionHex = hexString(for: captionRGBA)
            let captionOpacityAttr = captionRGBA.a < 0.999
                ? " fill-opacity=\"\(svgNum(captionRGBA.a))\""
                : ""
            svg += "  <text x=\"\(svgNum(dimension / 2))\" y=\"\(svgNum(caption.textCenterY))\" text-anchor=\"middle\" dominant-baseline=\"central\" fill=\"\(captionHex)\"\(captionOpacityAttr) font-family='\(caption.fontStyle.svgFontFamily)' font-size=\"\(svgNum(caption.fittedFontSize))\" font-weight=\"\(caption.weight.svgFontWeight)\">\(escapedText)</text>\n"
        }

        svg += "</svg>"

        return svg
    }

    private nonisolated static func appendSVGFinderPattern(
        to pathData: inout String,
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
            appendSVGRect(to: &pathData, x: baseX, y: baseY, width: 7 * moduleSize, height: 7 * moduleSize, clockwise: true)
            appendSVGRect(to: &pathData, x: baseX + moduleSize, y: baseY + moduleSize, width: 5 * moduleSize, height: 5 * moduleSize, clockwise: false)
            appendSVGRect(to: &pathData, x: baseX + 2 * moduleSize, y: baseY + 2 * moduleSize, width: 3 * moduleSize, height: 3 * moduleSize, clockwise: true)

        case .soft:
            appendSVGRoundedRect(to: &pathData, x: baseX, y: baseY, width: 7 * moduleSize, height: 7 * moduleSize, radius: 1.8 * moduleSize, clockwise: true)
            appendSVGRoundedRect(to: &pathData, x: baseX + moduleSize, y: baseY + moduleSize, width: 5 * moduleSize, height: 5 * moduleSize, radius: 0.8 * moduleSize, clockwise: false)
            appendSVGRoundedRect(to: &pathData, x: baseX + 2 * moduleSize, y: baseY + 2 * moduleSize, width: 3 * moduleSize, height: 3 * moduleSize, radius: 0.85 * moduleSize, clockwise: true)

        case .circle:
            let cx = baseX + 3.5 * moduleSize
            let cy = baseY + 3.5 * moduleSize
            let outerRadius = geometry.circleFinderOuterRadiusModules * moduleSize
            let innerRadius = (geometry.circleFinderOuterRadiusModules - geometry.circleFinderRingWidthModules) * moduleSize
            let pupilRadius = (geometry.circleFinderPupilDiameterModules / 2) * moduleSize
            appendSVGCircle(to: &pathData, cx: cx, cy: cy, radius: outerRadius, clockwise: true)
            appendSVGCircle(to: &pathData, cx: cx, cy: cy, radius: innerRadius, clockwise: false)
            appendSVGCircle(to: &pathData, cx: cx, cy: cy, radius: pupilRadius, clockwise: true)
        }
    }

    private nonisolated static func appendSVGRect(
        to pathData: inout String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        clockwise: Bool
    ) {
        let xs = svgNum(x)
        let ys = svgNum(y)
        let ws = svgNum(width)
        let hs = svgNum(height)
        if clockwise {
            pathData += "M\(xs),\(ys)h\(ws)v\(hs)h-\(ws)z "
        } else {
            pathData += "M\(xs),\(ys)v\(hs)h\(ws)v-\(hs)z "
        }
    }

    private nonisolated static func appendSVGRoundedRect(
        to pathData: inout String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        radius: CGFloat,
        clockwise: Bool
    ) {
        let r = min(radius, min(width, height) / 2)
        guard r > 0.001 else {
            appendSVGRect(to: &pathData, x: x, y: y, width: width, height: height, clockwise: clockwise)
            return
        }

        let rs = svgNum(r)
        let x0 = svgNum(x)
        let x1 = svgNum(x + r)
        let x2 = svgNum(x + width - r)
        let x3 = svgNum(x + width)
        let y0 = svgNum(y)
        let y1 = svgNum(y + r)
        let y2 = svgNum(y + height - r)
        let y3 = svgNum(y + height)

        if clockwise {
            pathData += "M\(x1),\(y0)H\(x2)A\(rs),\(rs) 0 0 1 \(x3),\(y1)V\(y2)A\(rs),\(rs) 0 0 1 \(x2),\(y3)H\(x1)A\(rs),\(rs) 0 0 1 \(x0),\(y2)V\(y1)A\(rs),\(rs) 0 0 1 \(x1),\(y0)z "
        } else {
            pathData += "M\(x0),\(y1)V\(y2)A\(rs),\(rs) 0 0 0 \(x1),\(y3)H\(x2)A\(rs),\(rs) 0 0 0 \(x3),\(y2)V\(y1)A\(rs),\(rs) 0 0 0 \(x2),\(y0)H\(x1)A\(rs),\(rs) 0 0 0 \(x0),\(y1)z "
        }
    }

    private nonisolated static func appendSVGCircle(
        to pathData: inout String,
        cx: CGFloat,
        cy: CGFloat,
        radius: CGFloat,
        clockwise: Bool
    ) {
        let sweep = clockwise ? 1 : 0
        let rs = svgNum(radius)
        let ds = svgNum(radius * 2)
        let startX = svgNum(cx - radius)
        let cyStr = svgNum(cy)
        pathData += "M\(startX),\(cyStr)a\(rs),\(rs) 0 1 \(sweep) \(ds),0a\(rs),\(rs) 0 1 \(sweep) -\(ds),0z "
    }

    private nonisolated static func svgNum(_ value: CGFloat) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == 0 {
            return "0"
        }
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(rounded))
        }
        var str = String(format: "%.2f", locale: posixLocale, rounded)
        while str.last == "0" {
            str.removeLast()
        }
        if str.last == "." {
            str.removeLast()
        }
        return str
    }

    private nonisolated static func hexString(for color: PDFRGBAColor) -> String {
        let r = min(255, max(0, Int((color.r * 255).rounded())))
        let g = min(255, max(0, Int((color.g * 255).rounded())))
        let b = min(255, max(0, Int((color.b * 255).rounded())))
        return String(format: "#%02X%02X%02X", locale: posixLocale, r, g, b)
    }

    private nonisolated static func cgImageToBase64(_ cgImage: CGImage) -> String {
        guard let pngData = encodePNGData(from: cgImage) else {
            return ""
        }
        return pngData.base64EncodedString()
    }

    /// XML 1.0 character entity escaping for SVG `<text>` content.
    /// Order matters — ampersand first.
    nonisolated static func escapeXMLString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    // MARK: - Apple Vision QR Scan Verification

    /// Thread-safe, `Sendable`-compliant barcode verification using Apple Vision.
    /// Decodes the rendered `CGImage` with `.qr` symbology and checks that the decoded
    /// string matches `expectedPayload`.
    ///
    /// When `isTransparentBackground` is `true`, composites the image onto a temporary
    /// high-contrast test backdrop (white for dark foreground, black for light foreground)
    /// strictly inside verification so geometry and center mark integrity are still validated.
    nonisolated static func verifyQRCode(
        cgImage: CGImage,
        expectedPayload: String,
        isTransparentBackground: Bool = false,
        isDarkForeground: Bool = true
    ) -> QRScanVerificationResult {
        guard !expectedPayload.isEmpty else {
            return QRScanVerificationResult(
                isDecodable: false,
                decodedPayload: nil,
                matchesExpectedPayload: false
            )
        }

        let imageToScan: CGImage
        if isTransparentBackground {
            guard let composited = compositedImage(cgImage, onWhiteBackdrop: isDarkForeground) else {
                return QRScanVerificationResult(
                    isDecodable: false,
                    decodedPayload: nil,
                    matchesExpectedPayload: false
                )
            }
            imageToScan = composited
        } else {
            imageToScan = cgImage
        }

        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]

        let handler = VNImageRequestHandler(cgImage: imageToScan, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return QRScanVerificationResult(
                isDecodable: false,
                decodedPayload: nil,
                matchesExpectedPayload: false
            )
        }

        guard let observations = request.results, !observations.isEmpty else {
            return QRScanVerificationResult(
                isDecodable: false,
                decodedPayload: nil,
                matchesExpectedPayload: false
            )
        }

        var firstDecodedPayload: String?
        for observation in observations {
            guard observation.symbology == .qr,
                  let decoded = observation.payloadStringValue else {
                continue
            }
            if decoded == expectedPayload {
                return QRScanVerificationResult(
                    isDecodable: true,
                    decodedPayload: decoded,
                    matchesExpectedPayload: true
                )
            }
            if firstDecodedPayload == nil {
                firstDecodedPayload = decoded
            }
        }

        return QRScanVerificationResult(
            isDecodable: firstDecodedPayload != nil,
            decodedPayload: firstDecodedPayload,
            matchesExpectedPayload: false
        )
    }

    nonisolated func verifyQRCode(
        cgImage: CGImage,
        expectedPayload: String,
        isTransparentBackground: Bool = false,
        isDarkForeground: Bool = true
    ) -> QRScanVerificationResult {
        Self.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: expectedPayload,
            isTransparentBackground: isTransparentBackground,
            isDarkForeground: isDarkForeground
        )
    }

    private nonisolated static func compositedImage(
        _ cgImage: CGImage,
        onWhiteBackdrop: Bool
    ) -> CGImage? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if onWhiteBackdrop {
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        } else {
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        }
        ctx.fill(rect)
        ctx.draw(cgImage, in: rect)
        return ctx.makeImage()
    }
}
