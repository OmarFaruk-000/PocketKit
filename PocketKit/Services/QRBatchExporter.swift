//
//  QRBatchExporter.swift
//  PocketKit
//

import Foundation
import SwiftUI
import AppKit
import CoreGraphics
import CoreText

/// Memory-safe, `Sendable` sequential batch QR code exporter.
///
/// Reuses `QRCodeService`'s exact CoreGraphics PNG, vector SVG, and calibrated
/// sRGB / CMYK / Grayscale vector PDF rendering engines with 1:1 visual parity,
/// wrapping every item inside an `autoreleasepool` and honoring cooperative `Task` cancellation.
struct QRBatchExporter: Sendable {
    private nonisolated static let maxCaptionCharacters: Int = 48

    nonisolated init() {}

    /// Sequentially exports `items` to `outputFolderURL` in `format` using `designSnapshot`.
    ///
    /// - Note: Intentionally omits Apple Vision per-item barcode verification for maximum
    ///   batch throughput and never records batch items into `QRHistoryStore`.
    nonisolated static func export(
        items: [QRBatchItem],
        format: QRBatchExportFormat,
        outputFolderURL: URL,
        designSnapshot: QRDesignSnapshot,
        logoImageData: Data? = nil,
        fallbackCaptionText: String = "",
        usePerRowCaption: Bool = true,
        onProgress: @Sendable (QRBatchProgress) -> Void = { _ in }
    ) async -> QRBatchReport {
        let totalCount = items.count
        guard totalCount > 0 else {
            return QRBatchReport(
                outputFolderURL: outputFolderURL,
                totalAttempted: 0,
                succeededCount: 0,
                skippedRows: [],
                wasCancelled: Task.isCancelled
            )
        }

        if Task.isCancelled {
            return QRBatchReport(
                outputFolderURL: outputFolderURL,
                totalAttempted: totalCount,
                succeededCount: 0,
                skippedRows: [],
                wasCancelled: true
            )
        }

        // Ensure target directory exists before iterating
        do {
            var isDirectory: ObjCBool = false
            if !FileManager.default.fileExists(atPath: outputFolderURL.path, isDirectory: &isDirectory) {
                try FileManager.default.createDirectory(at: outputFolderURL, withIntermediateDirectories: true)
            } else if !isDirectory.boolValue {
                let failureRows = items.map { item in
                    QRBatchSkippedRow(
                        rowNumber: item.rowNumber,
                        rawPreview: previewSnippet(for: item.payload),
                        reason: "Destination path is not a folder"
                    )
                }
                return QRBatchReport(
                    outputFolderURL: outputFolderURL,
                    totalAttempted: totalCount,
                    succeededCount: 0,
                    skippedRows: failureRows,
                    wasCancelled: false
                )
            }
        } catch {
            let failureRows = items.map { item in
                QRBatchSkippedRow(
                    rowNumber: item.rowNumber,
                    rawPreview: previewSnippet(for: item.payload),
                    reason: "Unable to access output folder: \(error.localizedDescription)"
                )
            }
            return QRBatchReport(
                outputFolderURL: outputFolderURL,
                totalAttempted: totalCount,
                succeededCount: 0,
                skippedRows: failureRows,
                wasCancelled: false
            )
        }

        // Prepare shared Sendable styling & center mark once for the entire batch using QRCodeService
        let preparedContext = await MainActor.run {
            autoreleasepool {
                prepareSharedRenderContext(
                    format: format,
                    designSnapshot: designSnapshot,
                    logoImageData: logoImageData
                )
            }
        }

        let normalizedFallbackCaption = normalizeSingleLineCaption(fallbackCaptionText)
        var succeededCount = 0
        var skippedRows: [QRBatchSkippedRow] = []
        var usedLowercasedFilenames: Set<String> = []
        if let existingEntries = try? FileManager.default.contentsOfDirectory(
            at: outputFolderURL,
            includingPropertiesForKeys: nil,
            options: []
        ) {
            for entryURL in existingEntries {
                usedLowercasedFilenames.insert(entryURL.lastPathComponent.lowercased())
            }
        }

        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                return QRBatchReport(
                    outputFolderURL: outputFolderURL,
                    totalAttempted: totalCount,
                    succeededCount: succeededCount,
                    skippedRows: skippedRows,
                    wasCancelled: true
                )
            }

            let targetFilename = uniqueExportFilename(
                baseName: item.sanitizedFilename,
                fileExtension: format.fileExtension,
                existingLowercasedFilenames: &usedLowercasedFilenames
            )
            let destinationURL = outputFolderURL.appendingPathComponent(targetFilename, isDirectory: false)

            let skippedRow: QRBatchSkippedRow? = autoreleasepool {
                exportSingleItem(
                    item: item,
                    format: format,
                    destinationURL: destinationURL,
                    targetFilename: targetFilename,
                    context: preparedContext,
                    fallbackCaption: normalizedFallbackCaption,
                    usePerRowCaption: usePerRowCaption
                )
            }

            if let skippedRow {
                skippedRows.append(skippedRow)
            } else {
                succeededCount += 1
            }

            onProgress(
                QRBatchProgress(
                    completed: index + 1,
                    total: totalCount,
                    currentFilename: targetFilename
                )
            )

            // Yield cooperatively between items so UI progress updates and cancellation propagate immediately
            await Task.yield()
        }

        return QRBatchReport(
            outputFolderURL: outputFolderURL,
            totalAttempted: totalCount,
            succeededCount: succeededCount,
            skippedRows: skippedRows,
            wasCancelled: false
        )
    }

    /// Resolves a non-overwriting export filename against existing lowercased entries
    /// (case-insensitive for macOS APFS/HFS+ safety), appending `-2`, `-3`, ... on collision
    /// and recording the chosen lowercased name into `existingLowercasedFilenames`.
    nonisolated static func uniqueExportFilename(
        baseName: String,
        fileExtension: String,
        existingLowercasedFilenames: inout Set<String>
    ) -> String {
        let sanitizedBase = baseName.isEmpty ? "qr-item" : baseName
        let primary = fileExtension.isEmpty ? sanitizedBase : "\(sanitizedBase).\(fileExtension)"
        let lowerPrimary = primary.lowercased()
        if !existingLowercasedFilenames.contains(lowerPrimary) {
            existingLowercasedFilenames.insert(lowerPrimary)
            return primary
        }

        var suffix = 2
        while true {
            let candidate = fileExtension.isEmpty
                ? "\(sanitizedBase)-\(suffix)"
                : "\(sanitizedBase)-\(suffix).\(fileExtension)"
            let lowerCandidate = candidate.lowercased()
            if !existingLowercasedFilenames.contains(lowerCandidate) {
                existingLowercasedFilenames.insert(lowerCandidate)
                return candidate
            }
            suffix += 1
        }
    }

    // MARK: - Shared Batch Render Context (Prepared Once via QRCodeService)

    private struct SharedBatchRenderContext: Sendable {
        let foregroundRGBA: QRCodeService.PDFRGBAColor
        let backgroundRGBA: QRCodeService.PDFRGBAColor
        let gradientEndRGBA: QRCodeService.PDFRGBAColor
        let customCaptionRGBA: QRCodeService.PDFRGBAColor
        let useCustomCaptionColor: Bool
        let dimension: CGFloat
        let pixelDimension: Int
        let pdfPageDimension: CGFloat
        let margin: CGFloat
        let correctionLevel: QRCorrectionLevel
        let autoBoostErrorCorrection: Bool
        let renderCenterMark: QRCodeService.RenderCenterMark?
        let pdfCenterMark: QRCodeService.PDFCenterMark?
        let baseStyle: QRStyleOptions
        let geometry: QRCodeService.PDFGeometryCalibration
    }

    @MainActor
    private static func prepareSharedRenderContext(
        format: QRBatchExportFormat,
        designSnapshot: QRDesignSnapshot,
        logoImageData: Data?
    ) -> SharedBatchRenderContext {
        let foregroundColor = designSnapshot.foregroundColor.color
        let backgroundColor = designSnapshot.backgroundColor.color
        let gradientEndColor = designSnapshot.gradientEndColor.color
        let customCaptionColor = designSnapshot.captionStyle.customColor.color

        let foregroundRGBA = QRCodeService.PDFRGBAColor(color: foregroundColor, fallback: .black)
        let backgroundRGBA = QRCodeService.PDFRGBAColor(color: backgroundColor, fallback: .white)
        let gradientEndRGBA = QRCodeService.PDFRGBAColor(color: gradientEndColor, fallback: .black)
        let customCaptionRGBA = QRCodeService.PDFRGBAColor(color: customCaptionColor, fallback: .black)

        let sanitizedDimension = CGFloat(
            QRDesignSnapshot.sanitizedOutputDimension(designSnapshot.outputDimension)
        )
        let pixelDimension = max(1, Int(sanitizedDimension.rounded()))
        let pdfPageDimension = QRCodeService.defaultPDFPageDimension
        let margin = CGFloat(QRDesignSnapshot.sanitizedMargin(designSnapshot.margin))
        let clampedCenterScale = CGFloat(
            QRStyleOptions.clampedCenterScale(designSnapshot.centerMark.scale)
        )

        let geometry = QRCodeService.PDFGeometryCalibration(
            dotModuleDiameterFraction: QRCodeService.dotModuleDiameterFraction,
            circleFinderOuterRadiusModules: QRCodeService.circleFinderOuterRadiusModules,
            circleFinderRingWidthModules: QRCodeService.circleFinderRingWidthModules,
            circleFinderPupilDiameterModules: QRCodeService.circleFinderPupilDiameterModules,
            clampedCenterScale: clampedCenterScale
        )

        // Reconstruct NSImage cleanly inside the exporter so zero non-Sendable NSImage references cross actors
        let reconstructedLogo: NSImage?
        let activeSymbolName: String?
        switch designSnapshot.centerMark.type {
        case .none:
            reconstructedLogo = nil
            activeSymbolName = nil
        case .image:
            if let logoImageData, !logoImageData.isEmpty {
                reconstructedLogo = NSImage(data: logoImageData)
            } else {
                reconstructedLogo = nil
            }
            activeSymbolName = nil
        case .symbol:
            reconstructedLogo = nil
            let trimmedSymbol = designSnapshot.centerMark.symbolName
                .trimmingCharacters(in: .whitespacesAndNewlines)
            activeSymbolName = trimmedSymbol.isEmpty ? nil : trimmedSymbol
        }

        let targetMarkDimension: CGFloat = format.pdfColorSpace != nil
            ? pdfPageDimension
            : sanitizedDimension
        let symbolTintColor: NSColor = format.pdfColorSpace != nil
            ? .black
            : designSnapshot.foregroundColor.nsColor

        let resolvedMark = QRCodeService.shared.resolveCenterMark(
            logo: reconstructedLogo,
            symbolName: activeSymbolName,
            tintColor: symbolTintColor,
            dimension: targetMarkDimension,
            scale: designSnapshot.centerMark.scale
        )

        let renderCenterMark: QRCodeService.RenderCenterMark? = resolvedMark.map { mark in
            QRCodeService.RenderCenterMark(cgImage: mark.cgImage, isSymbol: mark.isSymbol)
        }
        let pdfCenterMark: QRCodeService.PDFCenterMark? = resolvedMark.map { mark in
            switch mark {
            case .customImage(let image):
                return .customImage(image)
            case .symbol(let image):
                return .symbolMask(image)
            }
        }

        let hasActiveMark = resolvedMark != nil
        let autoBoost = designSnapshot.centerMark.autoBoostErrorCorrection
        let effectiveCorrection: QRCorrectionLevel = (autoBoost && hasActiveMark)
            ? .high
            : designSnapshot.correctionLevel

        let baseStyle = QRStyleOptions(
            moduleStyle: designSnapshot.moduleStyle,
            finderEyeStyle: designSnapshot.finderEyeStyle,
            isTransparentBackground: designSnapshot.isTransparentBackground,
            useGradient: designSnapshot.useGradient,
            gradientEndColor: gradientEndColor,
            gradientDirection: designSnapshot.gradientDirection,
            centerBackingShape: designSnapshot.centerMark.backingShape,
            centerScale: designSnapshot.centerMark.scale,
            centerSymbolName: activeSymbolName,
            centerImageFitMode: designSnapshot.centerMark.centerImageFitMode,
            captionText: "",
            captionPosition: designSnapshot.captionStyle.position,
            captionFontStyle: designSnapshot.captionStyle.fontStyle,
            captionWeight: designSnapshot.captionStyle.weight,
            captionSize: designSnapshot.captionStyle.size,
            useCustomCaptionColor: designSnapshot.captionStyle.useCustomColor,
            captionColor: customCaptionColor
        )

        return SharedBatchRenderContext(
            foregroundRGBA: foregroundRGBA,
            backgroundRGBA: backgroundRGBA,
            gradientEndRGBA: gradientEndRGBA,
            customCaptionRGBA: customCaptionRGBA,
            useCustomCaptionColor: designSnapshot.captionStyle.useCustomColor,
            dimension: sanitizedDimension,
            pixelDimension: pixelDimension,
            pdfPageDimension: pdfPageDimension,
            margin: margin,
            correctionLevel: effectiveCorrection,
            autoBoostErrorCorrection: autoBoost,
            renderCenterMark: renderCenterMark,
            pdfCenterMark: pdfCenterMark,
            baseStyle: baseStyle,
            geometry: geometry
        )
    }

    // MARK: - Single Item Off-MainActor Rendering & Atomic Disk Write

    private nonisolated static func exportSingleItem(
        item: QRBatchItem,
        format: QRBatchExportFormat,
        destinationURL: URL,
        targetFilename: String,
        context: SharedBatchRenderContext,
        fallbackCaption: String,
        usePerRowCaption: Bool
    ) -> QRBatchSkippedRow? {
        let trimmedPayload = item.payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPayload.isEmpty else {
            return QRBatchSkippedRow(
                rowNumber: item.rowNumber,
                rawPreview: "(blank row)",
                reason: "Empty QR payload"
            )
        }

        let activeCapacity = QRCodeService.byteCapacity(
            for: context.correctionLevel,
            hasLogo: context.renderCenterMark != nil && context.autoBoostErrorCorrection
        )
        guard item.payload.utf8.count <= activeCapacity else {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.numberStyle = .decimal
            formatter.usesGroupingSeparator = true
            let formattedLimit = formatter.string(from: NSNumber(value: activeCapacity)) ?? "\(activeCapacity)"
            return QRBatchSkippedRow(
                rowNumber: item.rowNumber,
                rawPreview: previewSnippet(for: item.payload),
                reason: "Payload exceeds QR maximum capacity (\(formattedLimit) UTF-8 bytes)"
            )
        }

        let resolvedCaption: String = {
            if usePerRowCaption, let rowCaption = item.caption {
                let normalizedRowCaption = normalizeSingleLineCaption(rowCaption)
                if !normalizedRowCaption.isEmpty {
                    return normalizedRowCaption
                }
            }
            return fallbackCaption
        }()

        var itemStyle = context.baseStyle
        itemStyle.captionText = resolvedCaption

        let captionRGBA = context.useCustomCaptionColor
            ? context.customCaptionRGBA
            : context.foregroundRGBA

        let outputData: Data?
        switch format {
        case .png:
            let hasMark = context.renderCenterMark != nil
            let matrix = QRCodeService.extractPDFQRMatrix(
                payload: item.payload,
                correctionLevel: context.correctionLevel,
                hasCenterMark: hasMark,
                autoBoostErrorCorrection: context.autoBoostErrorCorrection
            )
            guard !matrix.isEmpty else {
                return QRBatchSkippedRow(
                    rowNumber: item.rowNumber,
                    rawPreview: previewSnippet(for: item.payload),
                    reason: "Failed to generate QR matrix (payload too dense for active error correction)"
                )
            }

            let captionSpec = computeCaptionSpec(
                captionText: resolvedCaption,
                position: itemStyle.captionPosition,
                fontStyle: itemStyle.captionFontStyle,
                weight: itemStyle.captionWeight,
                size: itemStyle.captionSize,
                qrDimension: CGFloat(context.pixelDimension)
            )
            guard let cgImage = QRCodeService.renderCGImageCore(
                matrix: matrix,
                foregroundRGBA: context.foregroundRGBA,
                backgroundRGBA: context.backgroundRGBA,
                gradientEndRGBA: context.gradientEndRGBA,
                captionRGBA: captionRGBA,
                pixelDimension: context.pixelDimension,
                margin: context.margin,
                centerMark: context.renderCenterMark,
                caption: captionSpec,
                style: itemStyle,
                geometry: context.geometry
            ) else {
                return QRBatchSkippedRow(
                    rowNumber: item.rowNumber,
                    rawPreview: previewSnippet(for: item.payload),
                    reason: "Failed to render PNG image"
                )
            }
            outputData = QRCodeService.encodePNGData(from: cgImage)

        case .svg:
            let hasMark = context.renderCenterMark != nil
            let matrix = QRCodeService.extractPDFQRMatrix(
                payload: item.payload,
                correctionLevel: context.correctionLevel,
                hasCenterMark: hasMark,
                autoBoostErrorCorrection: context.autoBoostErrorCorrection
            )
            guard !matrix.isEmpty else {
                return QRBatchSkippedRow(
                    rowNumber: item.rowNumber,
                    rawPreview: previewSnippet(for: item.payload),
                    reason: "Failed to generate QR matrix (payload too dense for active error correction)"
                )
            }

            let captionSpec = computeCaptionSpec(
                captionText: resolvedCaption,
                position: itemStyle.captionPosition,
                fontStyle: itemStyle.captionFontStyle,
                weight: itemStyle.captionWeight,
                size: itemStyle.captionSize,
                qrDimension: CGFloat(context.pixelDimension)
            )
            let svgString = QRCodeService.generateSVGCore(
                matrix: matrix,
                foregroundRGBA: context.foregroundRGBA,
                backgroundRGBA: context.backgroundRGBA,
                gradientEndRGBA: context.gradientEndRGBA,
                captionRGBA: captionRGBA,
                dimension: context.dimension,
                margin: context.margin,
                centerMark: context.renderCenterMark,
                caption: captionSpec,
                style: itemStyle,
                geometry: context.geometry
            )
            outputData = svgString.isEmpty ? nil : Data(svgString.utf8)

        case .pdfSRGB, .pdfCMYK, .pdfGrayscale:
            let colorSpace = format.pdfColorSpace ?? .sRGB
            let captionSpec = computeCaptionSpec(
                captionText: resolvedCaption,
                position: itemStyle.captionPosition,
                fontStyle: itemStyle.captionFontStyle,
                weight: itemStyle.captionWeight,
                size: itemStyle.captionSize,
                qrDimension: context.pdfPageDimension
            )
            let pdfJob = QRCodeService.PDFRenderJob(
                payload: item.payload,
                correctionLevel: context.correctionLevel,
                foregroundRGBA: context.foregroundRGBA,
                backgroundRGBA: context.backgroundRGBA,
                gradientEndRGBA: context.gradientEndRGBA,
                captionRGBA: captionRGBA,
                pageDimension: context.pdfPageDimension,
                margin: context.margin,
                centerMark: context.pdfCenterMark,
                caption: captionSpec,
                style: itemStyle,
                autoBoostErrorCorrection: context.autoBoostErrorCorrection,
                colorSpace: colorSpace,
                geometry: context.geometry
            )
            outputData = QRCodeService.renderPDF(job: pdfJob)
        }

        guard let validData = outputData, !validData.isEmpty else {
            return QRBatchSkippedRow(
                rowNumber: item.rowNumber,
                rawPreview: previewSnippet(for: item.payload),
                reason: "Failed to encode \(format.fileExtension.uppercased()) output"
            )
        }

        do {
            try validData.write(to: destinationURL, options: .atomic)
            return nil
        } catch {
            return QRBatchSkippedRow(
                rowNumber: item.rowNumber,
                rawPreview: previewSnippet(for: item.payload),
                reason: "Failed to write \(targetFilename): \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Nonisolated CoreText Caption Spec Computation

    private nonisolated static func computeCaptionSpec(
        captionText: String,
        position: QRCaptionPosition,
        fontStyle: QRCaptionFontStyle,
        weight: QRCaptionWeight,
        size: Double,
        qrDimension: CGFloat
    ) -> QRCodeService.PDFCaptionSpec? {
        let trimmedText = captionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty, qrDimension > 0 else { return nil }

        let clampedSize = CGFloat(QRCaptionStyleSnapshot.clampedSize(size))
        let requestedFontSize = max(8, qrDimension * clampedSize)
        let horizontalInset = qrDimension * 0.06
        let maxTextWidth = max(1, qrDimension - horizontalInset * 2)

        var fittedFontSize = requestedFontSize
        var font = resolveCaptionFont(
            fontStyle: fontStyle,
            weight: weight,
            pointSize: fittedFontSize
        )

        let initialWidth = measureSingleLineWidth(trimmedText, font: font)
        if initialWidth > maxTextWidth, initialWidth > 0 {
            fittedFontSize = max(8, requestedFontSize * (maxTextWidth / initialWidth))
            font = resolveCaptionFont(
                fontStyle: fontStyle,
                weight: weight,
                pointSize: fittedFontSize
            )
            let refinedWidth = measureSingleLineWidth(trimmedText, font: font)
            if refinedWidth > maxTextWidth, refinedWidth > 0 {
                fittedFontSize = max(8, fittedFontSize * (maxTextWidth / refinedWidth) * 0.99)
            }
        }

        let pixelBandHeight = max(1, Int((fittedFontSize * 1.95).rounded()))
        let bandHeight = CGFloat(pixelBandHeight)
        let qrEdgeExtraInset = fittedFontSize * 0.10

        let qrOffsetY: CGFloat
        let textCenterY: CGFloat
        switch position {
        case .top:
            qrOffsetY = bandHeight
            textCenterY = (bandHeight - qrEdgeExtraInset) / 2
        case .bottom:
            qrOffsetY = 0
            textCenterY = qrDimension + qrEdgeExtraInset + (bandHeight - qrEdgeExtraInset) / 2
        }

        return QRCodeService.PDFCaptionSpec(
            text: trimmedText,
            fontStyle: fontStyle,
            weight: weight,
            fittedFontSize: fittedFontSize,
            bandHeight: bandHeight,
            textCenterY: textCenterY,
            qrOffsetY: qrOffsetY
        )
    }

    private nonisolated static func resolveCaptionFont(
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

    private nonisolated static func measureSingleLineWidth(_ text: String, font: CTFont) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private nonisolated static func normalizeSingleLineCaption(_ caption: String) -> String {
        let singleLine = caption
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count <= maxCaptionCharacters {
            return singleLine
        }
        return String(singleLine.prefix(maxCaptionCharacters))
    }

    private nonisolated static func previewSnippet(for raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else { return "(blank row)" }
        if singleLine.count <= 48 {
            return singleLine
        }
        return "\(singleLine.prefix(45))…"
    }
}
