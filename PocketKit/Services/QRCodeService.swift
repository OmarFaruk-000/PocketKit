//
//  QRCodeService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit
import Vision

struct QRScanVerificationResult: Equatable, Sendable {
    let isDecodable: Bool
    let decodedPayload: String?
    let matchesExpectedPayload: Bool

    var isVerified: Bool {
        isDecodable && matchesExpectedPayload
    }
}

final class QRCodeService {
    static let shared = QRCodeService()
    private let context = CIContext()

    // Optically calibrated Dots & Circle finder geometry shared 1:1 by CoreGraphics PNG and SVG
    private static let dotModuleDiameterFraction: CGFloat = 0.95
    private static let circleFinderOuterRadiusModules: CGFloat = 3.5
    private static let circleFinderRingWidthModules: CGFloat = 1.08
    private static let circleFinderPupilDiameterModules: CGFloat = 3.15

    private init() {}

    func generate(
        payload: String,
        correctionLevel: QRCorrectionLevel,
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        margin: CGFloat = 2,
        logo: NSImage? = nil,
        style: QRStyleOptions = .default
    ) -> (image: NSImage?, data: Data?, svgString: String?) {
        guard !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (nil, nil, nil)
        }

        let pixelDimension = Int(dimension.rounded())
        guard pixelDimension > 0 else { return (nil, nil, nil) }

        let data = Data(payload.utf8)
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")

        // Force high correction if logo is present
        let effectiveLevel = logo != nil ? "H" : correctionLevel.rawValue
        filter.setValue(effectiveLevel, forKey: "inputCorrectionLevel")

        guard let outputCIImage = filter.outputImage else { return (nil, nil, nil) }

        let matrix = getQRMatrix(outputCIImage: outputCIImage)
        guard !matrix.isEmpty else { return (nil, nil, nil) }

        guard let finalCGImage = renderCGImage(
            matrix: matrix,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            dimension: dimension,
            pixelDimension: pixelDimension,
            margin: margin,
            logo: logo,
            style: style
        ) else {
            return (nil, nil, nil)
        }

        let finalImage = NSImage(cgImage: finalCGImage, size: NSSize(width: dimension, height: dimension))
        let rep = NSBitmapImageRep(cgImage: finalCGImage)
        let pngData = rep.representation(using: .png, properties: [:])

        let svgString = generateSVG(
            matrix: matrix,
            foregroundColor: foregroundColor,
            backgroundColor: backgroundColor,
            dimension: dimension,
            margin: margin,
            logo: logo,
            style: style
        )

        return (finalImage, pngData, svgString)
    }

    // MARK: - CoreGraphics Vector Renderer

    private func renderCGImage(
        matrix: [[Bool]],
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        pixelDimension: Int,
        margin: CGFloat,
        logo: NSImage?,
        style: QRStyleOptions
    ) -> CGImage? {
        let moduleCount = matrix.count
        let totalModules = CGFloat(moduleCount) + margin * 2
        guard totalModules > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelDimension,
            height: pixelDimension,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // Flip to top-down coordinate space so CoreGraphics and SVG share identical geometry
        ctx.translateBy(x: 0, y: CGFloat(pixelDimension))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let canvasSize = CGFloat(pixelDimension)
        let moduleSize = canvasSize / totalModules

        let fgNSColor = NSColor(foregroundColor).usingColorSpace(.sRGB) ?? .black
        let bgNSColor = NSColor(backgroundColor).usingColorSpace(.sRGB) ?? .white
        let gradientEndNSColor = NSColor(style.gradientEndColor).usingColorSpace(.sRGB) ?? fgNSColor

        // Fill opaque background or leave true alpha transparency
        if !style.isTransparentBackground {
            ctx.setFillColor(bgNSColor.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))
        }

        let bounds = qrBounds(in: matrix)

        // Build unified vector path (3 finder eyes + all non-finder data modules)
        let qrPath = buildQRPath(
            matrix: matrix,
            moduleCount: moduleCount,
            bounds: bounds,
            margin: margin,
            moduleSize: moduleSize,
            style: style
        )

        let qrRect = qrSymbolRect(
            moduleCount: moduleCount,
            bounds: bounds,
            margin: margin,
            moduleSize: moduleSize
        )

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

        // Composite centered logo using CGContext (thread-safe, no lockFocus)
        if let logo = logo {
            let layout = logoLayout(dimension: canvasSize)
            let padPath = CGPath(
                roundedRect: layout.padRect,
                cornerWidth: layout.cornerRadius,
                cornerHeight: layout.cornerRadius,
                transform: nil
            )

            if style.isTransparentBackground {
                // Knock out QR modules behind the logo with true alpha transparency
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.addPath(padPath)
                ctx.fillPath()
                ctx.restoreGState()
            } else {
                // Rounded backing pad matching the QR background color (total overlay <= 22%)
                ctx.setFillColor(bgNSColor.cgColor)
                ctx.addPath(padPath)
                ctx.fillPath()
            }

            if let logoCGImage = logo.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let drawRect = aspectFitRect(
                    for: CGSize(width: logoCGImage.width, height: logoCGImage.height),
                    in: layout.logoRect
                )
                ctx.saveGState()
                let clipPath = CGPath(
                    roundedRect: layout.logoRect,
                    cornerWidth: layout.cornerRadius * 0.5,
                    cornerHeight: layout.cornerRadius * 0.5,
                    transform: nil
                )
                ctx.addPath(clipPath)
                ctx.clip()

                // Flip locally around drawRect so CGImage renders right-side up in top-down space
                ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.interpolationQuality = .high
                ctx.draw(logoCGImage, in: drawRect)
                ctx.restoreGState()
            }
        }

        return ctx.makeImage()
    }

    // MARK: - Shared Geometry Helpers

    private struct QRBounds {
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
    private func qrBounds(in matrix: [[Bool]]) -> QRBounds? {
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

    private func qrSymbolRect(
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

    private func finderOrigins(in bounds: QRBounds?) -> [(col: Int, row: Int)] {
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

    private func gradientEndpoints(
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
        style: QRStyleOptions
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

        // 2. Data Modules (excluding finder pattern regions)
        for row in 0..<moduleCount {
            for col in 0..<moduleCount {
                guard matrix[row][col],
                      !isInFinderPattern(col: col, row: row, bounds: bounds) else {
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

    /// Fraction of the QR canvas width occupied by the *entire* logo overlay
    /// (backing pad + logo). Kept <= 22% so finder/alignment patterns stay clear.
    static let maxLogoOverlayFraction: CGFloat = 0.22

    private struct LogoLayout {
        let logoRect: CGRect
        let padRect: CGRect
        let cornerRadius: CGFloat
    }

    /// Single source of truth for logo size in both PNG and SVG pipelines.
    private func logoLayout(dimension: CGFloat) -> LogoLayout {
        let padSize = dimension * Self.maxLogoOverlayFraction
        let padInset = padSize * 0.06
        let padRect = CGRect(
            x: (dimension - padSize) / 2,
            y: (dimension - padSize) / 2,
            width: padSize,
            height: padSize
        )
        let logoRect = padRect.insetBy(dx: padInset, dy: padInset)
        return LogoLayout(
            logoRect: logoRect,
            padRect: padRect,
            cornerRadius: padSize * 0.18
        )
    }

    // MARK: - QR Matrix Extraction (1px per module)

    private func getQRMatrix(outputCIImage: CIImage) -> [[Bool]] {
        let extent = outputCIImage.extent
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard width > 0, height > 0 else { return [] }

        var matrix: [[Bool]] = Array(repeating: Array(repeating: false, count: width), count: height)

        guard let cgImage = context.createCGImage(outputCIImage, from: extent) else {
            return matrix
        }

        // Render into a guaranteed 8-bit RGBA bitmap so pixel extraction is format-independent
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

        guard rendered else { return matrix }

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

    // MARK: - Unified SVG Renderer

    private func generateSVG(
        matrix: [[Bool]],
        foregroundColor: Color,
        backgroundColor: Color,
        dimension: CGFloat,
        margin: CGFloat,
        logo: NSImage?,
        style: QRStyleOptions
    ) -> String {
        let moduleCount = matrix.count
        let totalModules = CGFloat(moduleCount) + margin * 2
        guard totalModules > 0 else { return "" }

        let moduleSize = dimension / totalModules

        let fgColor = NSColor(foregroundColor).usingColorSpace(.sRGB) ?? .black
        let bgColor = NSColor(backgroundColor).usingColorSpace(.sRGB) ?? .white
        let gradientEndColor = NSColor(style.gradientEndColor).usingColorSpace(.sRGB) ?? fgColor

        let fgHex = hexString(for: fgColor)
        let bgHex = hexString(for: bgColor)
        let gradientEndHex = hexString(for: gradientEndColor)

        let bounds = qrBounds(in: matrix)
        let qrRect = qrSymbolRect(
            moduleCount: moduleCount,
            bounds: bounds,
            margin: margin,
            moduleSize: moduleSize
        )

        let logoBase64: String? = logo.flatMap {
            let encoded = logoToBase64($0)
            return encoded.isEmpty ? nil : encoded
        }
        let hasValidLogo = logoBase64 != nil
        let layout = logoLayout(dimension: dimension)

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg width="\(dimension)" height="\(dimension)" viewBox="0 0 \(dimension) \(dimension)" xmlns="http://www.w3.org/2000/svg">

        """

        // Emit <defs> for gradient, transparent-BG logo cutout mask, and logo clip path
        let needsDefs = style.useGradient || hasValidLogo
        if needsDefs {
            svg += "  <defs>\n"

            if style.useGradient {
                let (startPoint, endPoint) = gradientEndpoints(for: style.gradientDirection, in: qrRect)
                let startOpacityAttr = fgColor.alphaComponent < 0.999 ? " stop-opacity=\"\(svgNum(fgColor.alphaComponent))\"" : ""
                let endOpacityAttr = gradientEndColor.alphaComponent < 0.999 ? " stop-opacity=\"\(svgNum(gradientEndColor.alphaComponent))\"" : ""
                svg += """
                    <linearGradient id="qr-fg-gradient" gradientUnits="userSpaceOnUse" x1="\(svgNum(startPoint.x))" y1="\(svgNum(startPoint.y))" x2="\(svgNum(endPoint.x))" y2="\(svgNum(endPoint.y))">
                      <stop offset="0%" stop-color="\(fgHex)"\(startOpacityAttr)/>
                      <stop offset="100%" stop-color="\(gradientEndHex)"\(endOpacityAttr)/>
                    </linearGradient>

                """
            }

            if hasValidLogo {
                if style.isTransparentBackground {
                    svg += """
                        <mask id="qr-logo-cutout">
                          <rect width="\(dimension)" height="\(dimension)" fill="#FFFFFF"/>
                          <rect x="\(svgNum(layout.padRect.origin.x))" y="\(svgNum(layout.padRect.origin.y))" width="\(svgNum(layout.padRect.width))" height="\(svgNum(layout.padRect.height))" rx="\(svgNum(layout.cornerRadius))" fill="#000000"/>
                        </mask>

                    """
                }

                svg += """
                    <clipPath id="qr-logo-clip">
                      <rect x="\(svgNum(layout.logoRect.origin.x))" y="\(svgNum(layout.logoRect.origin.y))" width="\(svgNum(layout.logoRect.width))" height="\(svgNum(layout.logoRect.height))" rx="\(svgNum(layout.cornerRadius * 0.5))"/>
                    </clipPath>

                """
            }

            svg += "  </defs>\n"
        }

        // Background rect omitted when transparent background is enabled
        if !style.isTransparentBackground {
            let bgOpacityAttr = bgColor.alphaComponent < 0.999 ? " fill-opacity=\"\(svgNum(bgColor.alphaComponent))\"" : ""
            svg += "  <rect width=\"\(dimension)\" height=\"\(dimension)\" fill=\"\(bgHex)\"\(bgOpacityAttr)/>\n"
        }

        // Build unified SVG path matching CoreGraphics geometry 1:1
        var pathData = ""

        // 1. Finder Patterns (3 standard 7x7 corners)
        for origin in finderOrigins(in: bounds) {
            appendSVGFinderPattern(
                to: &pathData,
                originCol: origin.col,
                originRow: origin.row,
                margin: margin,
                moduleSize: moduleSize,
                eyeStyle: style.finderEyeStyle
            )
        }

        // 2. Data Modules (excluding finder pattern regions)
        let sharpSeamBleed = moduleSize * 0.02
        for row in 0..<moduleCount {
            for col in 0..<moduleCount {
                guard matrix[row][col],
                      !isInFinderPattern(col: col, row: row, bounds: bounds) else {
                    continue
                }

                let px = (margin + CGFloat(col)) * moduleSize
                let py = (margin + CGFloat(row)) * moduleSize

                switch style.moduleStyle {
                case .sharp:
                    let hasRightNeighbor = (col + 1 < moduleCount)
                        && matrix[row][col + 1]
                        && !isInFinderPattern(col: col + 1, row: row, bounds: bounds)
                    let hasBottomNeighbor = (row + 1 < moduleCount)
                        && matrix[row + 1][col]
                        && !isInFinderPattern(col: col, row: row + 1, bounds: bounds)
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
                        radius: moduleSize * (Self.dotModuleDiameterFraction / 2),
                        clockwise: true
                    )
                }
            }
        }

        let fillValue = style.useGradient ? "url(#qr-fg-gradient)" : fgHex
        let fillOpacityAttr = (!style.useGradient && fgColor.alphaComponent < 0.999)
            ? " fill-opacity=\"\(svgNum(fgColor.alphaComponent))\""
            : ""
        let maskAttr = (hasValidLogo && style.isTransparentBackground)
            ? " mask=\"url(#qr-logo-cutout)\""
            : ""

        svg += "  <g>\n"
        svg += "    <path d=\"\(pathData)\" fill=\"\(fillValue)\"\(fillOpacityAttr)\(maskAttr)/>\n"

        // Add logo if present — same layout as PNG (<= 22% overlay)
        if let base64 = logoBase64 {
            if !style.isTransparentBackground {
                svg += "    <rect x=\"\(svgNum(layout.padRect.origin.x))\" y=\"\(svgNum(layout.padRect.origin.y))\" width=\"\(svgNum(layout.padRect.width))\" height=\"\(svgNum(layout.padRect.height))\" rx=\"\(svgNum(layout.cornerRadius))\" fill=\"\(bgHex)\"/>\n"
            }
            svg += "    <image href=\"data:image/png;base64,\(base64)\" x=\"\(svgNum(layout.logoRect.origin.x))\" y=\"\(svgNum(layout.logoRect.origin.y))\" width=\"\(svgNum(layout.logoRect.width))\" height=\"\(svgNum(layout.logoRect.height))\" preserveAspectRatio=\"xMidYMid meet\" clip-path=\"url(#qr-logo-clip)\"/>\n"
        }

        svg += "  </g>\n"
        svg += "</svg>"

        return svg
    }

    private func appendSVGFinderPattern(
        to pathData: inout String,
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
            let outerRadius = Self.circleFinderOuterRadiusModules * moduleSize
            let innerRadius = (Self.circleFinderOuterRadiusModules - Self.circleFinderRingWidthModules) * moduleSize
            let pupilRadius = (Self.circleFinderPupilDiameterModules / 2) * moduleSize
            appendSVGCircle(to: &pathData, cx: cx, cy: cy, radius: outerRadius, clockwise: true)
            appendSVGCircle(to: &pathData, cx: cx, cy: cy, radius: innerRadius, clockwise: false)
            appendSVGCircle(to: &pathData, cx: cx, cy: cy, radius: pupilRadius, clockwise: true)
        }
    }

    private func appendSVGRect(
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

    private func appendSVGRoundedRect(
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

    private func appendSVGCircle(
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

    private func svgNum(_ value: CGFloat) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == 0 {
            return "0"
        }
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(rounded))
        }
        var str = String(format: "%.2f", rounded)
        while str.last == "0" {
            str.removeLast()
        }
        if str.last == "." {
            str.removeLast()
        }
        return str
    }

    private func hexString(for color: NSColor) -> String {
        let r = min(255, max(0, Int((color.redComponent * 255).rounded())))
        let g = min(255, max(0, Int((color.greenComponent * 255).rounded())))
        let b = min(255, max(0, Int((color.blueComponent * 255).rounded())))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    private func logoToBase64(_ logo: NSImage) -> String {
        guard let tiffData = logo.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return ""
        }
        return pngData.base64EncodedString()
    }

    func calculateContrastRatio(foreground: Color, background: Color) -> Double {
        let fg = NSColor(foreground).usingColorSpace(.sRGB) ?? .black
        let bg = NSColor(background).usingColorSpace(.sRGB) ?? .white

        let fgLuminance = calculateLuminance(r: fg.redComponent, g: fg.greenComponent, b: fg.blueComponent)
        let bgLuminance = calculateLuminance(r: bg.redComponent, g: bg.greenComponent, b: bg.blueComponent)

        let lighter = max(fgLuminance, bgLuminance)
        let darker = min(fgLuminance, bgLuminance)

        return (lighter + 0.05) / (darker + 0.05)
    }

    private func calculateLuminance(r: CGFloat, g: CGFloat, b: CGFloat) -> CGFloat {
        func toLinear(_ c: CGFloat) -> CGFloat {
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b)
    }

    func calculateRelativeLuminance(of color: Color) -> CGFloat {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        return calculateLuminance(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }

    // MARK: - Apple Vision QR Scan Verification

    /// Thread-safe, `Sendable`-compliant barcode verification using Apple Vision.
    /// Decodes the rendered `CGImage` with `.qr` symbology and checks that the decoded
    /// string matches `expectedPayload`.
    ///
    /// When `isTransparentBackground` is `true`, composites the image onto a temporary
    /// high-contrast test backdrop (white for dark foreground, black for light foreground)
    /// strictly inside verification so geometry and logo integrity are still validated.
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

extension QRCodeService {
    /// Wi-Fi QR spec (ZXing): escape `\ ; , : "` in SSID/password.
    /// Order matters — backslash first.
    static func escapeWifiString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ":", with: "\\:")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// vCard 3.0 (RFC 2426 §4): escape backslash, semicolon, comma, line breaks.
    static func escapeVCardString(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
    }

    /// Safe UTF-8 byte budget per error-correction level. Keeps generated
    /// modules dense-but-scannable and gives a deterministic guardrail.
    static func byteCapacity(for level: QRCorrectionLevel, hasLogo: Bool) -> Int {
        if hasLogo || level == .high { return 1250 }
        return 2200
    }

    /// RFC 2426 §3.1.1 `N` structured name: `N:Family;Given;Additional;Prefix;Suffix`.
    /// A single word is treated as given name (`N:;Word;;;`); two or more words
    /// split first name(s) as given and last word as family.
    static func structuredNameLine(forFullName fullName: String) -> String {
        let words = fullName.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let family: String
        let given: String
        if words.count <= 1 {
            family = ""
            given = words.first ?? ""
        } else {
            family = words.last ?? ""
            given = words.dropLast().joined(separator: " ")
        }
        let familyEscaped = escapeVCardString(family)
        let givenEscaped = escapeVCardString(given)
        return "N:\(familyEscaped);\(givenEscaped);;;"
    }
}
