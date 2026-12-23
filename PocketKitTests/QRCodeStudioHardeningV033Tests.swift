//
//  QRCodeStudioHardeningV033Tests.swift
//  PocketKitTests
//
//  Comprehensive deterministic regression suite covering all 16 fixes across
//  Parts 1-3 of PocketKit v0.3.3 QR Code Studio Hardening.
//

import Testing
import Foundation
import SwiftUI
import AppKit
import CoreGraphics
@testable import PocketKitCore

// MARK: - Shared Isolated Test Helpers

private enum QRHardeningTestHelpers {
    /// Creates an isolated temporary directory under `FileManager.default.temporaryDirectory`.
    /// Callers MUST remove the directory in a `defer` block.
    static func makeTemporaryDirectory(label: String) throws -> URL {
        let base = FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent(
            "PocketKit-v033-\(label)-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Creates a deterministic 40×40 RGBA `CGImage` with transparent outer pixels (`alpha == 0`)
    /// and an opaque colored center square so alpha-masking and calibration paths are exercised.
    static func makeTransparentLogoCGImage(
        r: CGFloat = 0.15,
        g: CGFloat = 0.45,
        b: CGFloat = 0.85,
        size: Int = 40
    ) throws -> CGImage {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(
            CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
        let inset = CGFloat(size) * 0.2
        ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
        ctx.fill(
            CGRect(
                x: inset,
                y: inset,
                width: CGFloat(size) - inset * 2,
                height: CGFloat(size) - inset * 2
            )
        )
        return try #require(ctx.makeImage())
    }

    /// Creates a deterministic opaque RGB `NSImage` (zero transparency) for opaque fast-path tests.
    @MainActor
    static func makeOpaqueLogoNSImage(
        r: CGFloat = 0.85,
        g: CGFloat = 0.25,
        b: CGFloat = 0.20,
        size: Int = 36
    ) throws -> NSImage {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(
            CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        )
        ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let cgImage = try #require(ctx.makeImage())
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }

    /// Wraps a transparent RGBA `CGImage` in an `NSImage`.
    @MainActor
    static func makeTransparentLogoNSImage(
        r: CGFloat = 0.15,
        g: CGFloat = 0.45,
        b: CGFloat = 0.85,
        size: Int = 40
    ) throws -> NSImage {
        let cgImage = try makeTransparentLogoCGImage(r: r, g: g, b: b, size: size)
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }

    /// Builds a `QRStyleOptions` instance with explicit deterministic defaults and targeted overrides.
    static func makeStyle(
        moduleStyle: QRModuleStyle = .sharp,
        finderEyeStyle: QRFinderEyeStyle = .square,
        isTransparentBackground: Bool = false,
        useGradient: Bool = false,
        gradientEndColor: Color = QRStyleOptions.defaultGradientEndColor,
        gradientDirection: QRGradientDirection = .diagonal,
        centerBackingShape: QRCenterBackingShape = .roundedSquare,
        centerScale: Double = QRStyleOptions.defaultCenterScale,
        centerSymbolName: String? = nil,
        centerImageFitMode: QRCenterImageFitMode = .fit,
        captionText: String = "",
        captionPosition: QRCaptionPosition = .bottom,
        captionFontStyle: QRCaptionFontStyle = .sfPro,
        captionWeight: QRCaptionWeight = .semibold,
        captionSize: Double = QRStyleOptions.defaultCaptionSize,
        useCustomCaptionColor: Bool = false,
        captionColor: Color = QRStyleOptions.defaultCaptionColor
    ) -> QRStyleOptions {
        QRStyleOptions(
            moduleStyle: moduleStyle,
            finderEyeStyle: finderEyeStyle,
            isTransparentBackground: isTransparentBackground,
            useGradient: useGradient,
            gradientEndColor: gradientEndColor,
            gradientDirection: gradientDirection,
            centerBackingShape: centerBackingShape,
            centerScale: centerScale,
            centerSymbolName: centerSymbolName,
            centerImageFitMode: centerImageFitMode,
            captionText: captionText,
            captionPosition: captionPosition,
            captionFontStyle: captionFontStyle,
            captionWeight: captionWeight,
            captionSize: captionSize,
            useCustomCaptionColor: useCustomCaptionColor,
            captionColor: captionColor
        )
    }

    /// Creates an isolated `QRCodeViewModel` backed strictly by temporary stores and a throwaway `UserDefaults` suite.
    @MainActor
    static func makeIsolatedViewModel(
        in tempDir: URL,
        suiteName: String
    ) -> (viewModel: QRCodeViewModel, defaults: UserDefaults) {
        let presetStore = QRStylePresetStore(
            baseDirectoryURL: tempDir.appendingPathComponent("Presets", isDirectory: true)
        )
        let historyStore = QRHistoryStore(
            baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)
        )
        let folderStore = QRFolderStore(
            fileURL: tempDir.appendingPathComponent("qr-folders.json", isDirectory: false)
        )
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let viewModel = QRCodeViewModel(
            presetStore: presetStore,
            historyStore: historyStore,
            folderStore: folderStore,
            userDefaults: defaults
        )
        return (viewModel, defaults)
    }

    /// Extracts the substring inside the primary `<g>...</g>` group of a generated SVG.
    static func extractPrimaryGroup(from svg: String) -> String? {
        guard let openRange = svg.range(of: "<g"),
              let tagCloseRange = svg.range(of: ">", range: openRange.upperBound..<svg.endIndex),
              let closeRange = svg.range(of: "</g>", range: tagCloseRange.upperBound..<svg.endIndex) else {
            return nil
        }
        return String(svg[tagCloseRange.upperBound..<closeRange.lowerBound])
    }

    /// Validates that `data` starts with `%PDF-` and parses as a 1-page `CGPDFDocument`.
    static func verifyValidSinglePagePDF(_ data: Data) -> Bool {
        let header = Data("%PDF-".utf8)
        guard data.count > header.count,
              Data(data.prefix(header.count)) == header,
              let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider) else {
            return false
        }
        return document.numberOfPages == 1
    }
}

// MARK: - Suite 1: Capacity, WCAG 2.1 Alpha Contrast, POSIX Birthday & vCard URI

@Suite("v0.3.3 Suite 1 — Capacity, WCAG Contrast, POSIX Birthday & vCard URI")
struct QRHardeningSuite1CapacityContrastVCardTests {
    @Test("byteCapacity returns 2200 for Low EC without logo")
    func byteCapacityLowNoLogo() {
        let capacity = QRCodeService.byteCapacity(for: .low, hasLogo: false)
        #expect(capacity == 2200)
    }

    @Test("byteCapacity returns 2200 for Medium EC without logo")
    func byteCapacityMediumNoLogo() {
        let capacity = QRCodeService.byteCapacity(for: .medium, hasLogo: false)
        #expect(capacity == 2200)
    }

    @Test("byteCapacity returns 1650 for Quartile EC without logo")
    func byteCapacityQuartileNoLogo() {
        let capacity = QRCodeService.byteCapacity(for: .quartile, hasLogo: false)
        #expect(capacity == 1650)
    }

    @Test("byteCapacity returns 1250 for High EC without logo")
    func byteCapacityHighNoLogo() {
        let capacity = QRCodeService.byteCapacity(for: .high, hasLogo: false)
        #expect(capacity == 1250)
    }

    @Test("byteCapacity caps at 1250 across all EC levels when hasLogo is true")
    func byteCapacityWithLogoAlwaysCapsAt1250() {
        let lowWithLogo = QRCodeService.byteCapacity(for: .low, hasLogo: true)
        let medWithLogo = QRCodeService.byteCapacity(for: .medium, hasLogo: true)
        let quartWithLogo = QRCodeService.byteCapacity(for: .quartile, hasLogo: true)
        let highWithLogo = QRCodeService.byteCapacity(for: .high, hasLogo: true)

        #expect(lowWithLogo == 1250)
        #expect(medWithLogo == 1250)
        #expect(quartWithLogo == 1250)
        #expect(highWithLogo == 1250)
    }

    @Test("calculateContrastRatio for opaque black on white is approximately 21:1")
    @MainActor
    func contrastRatioOpaqueBlackOnWhite() {
        let ratio = QRCodeService.shared.calculateContrastRatio(
            foreground: Color(red: 0, green: 0, blue: 0),
            background: Color(red: 1, green: 1, blue: 1)
        )
        #expect(ratio > 20.9)
        #expect(ratio < 21.1)
    }

    @Test("calculateContrastRatio for identical colors is 1.0")
    @MainActor
    func contrastRatioIdenticalColors() {
        let sample = Color(red: 0.25, green: 0.50, blue: 0.75)
        let ratio = QRCodeService.shared.calculateContrastRatio(
            foreground: sample,
            background: sample
        )
        #expect(ratio > 0.999)
        #expect(ratio < 1.001)
    }

    @Test("calculateContrastRatio alpha-composites semi-transparent foreground over background")
    @MainActor
    func contrastRatioAlphaCompositing() {
        let opaqueBlack = Color(red: 0, green: 0, blue: 0, opacity: 1.0)
        let halfBlack = Color(red: 0, green: 0, blue: 0, opacity: 0.5)
        let white = Color(red: 1, green: 1, blue: 1, opacity: 1.0)

        let opaqueRatio = QRCodeService.shared.calculateContrastRatio(
            foreground: opaqueBlack,
            background: white
        )
        let semiTransparentRatio = QRCodeService.shared.calculateContrastRatio(
            foreground: halfBlack,
            background: white
        )

        // 50% black over white composites to mid-gray (~#808080, contrast ~3.95:1 vs 21:1)
        #expect(semiTransparentRatio < opaqueRatio - 10.0)
        #expect(semiTransparentRatio > 2.5)
        #expect(semiTransparentRatio < 5.5)
    }

    @Test("WCAG equal-contrast luminance midpoint is 0.1791 and separates dark from mid-light foregrounds")
    @MainActor
    func wcagEqualContrastMidpointSeparatesDarkAndMidLight() {
        let midpoint = QRCodeService.wcagEqualContrastLuminanceMidpoint
        #expect(midpoint == 0.1791)

        let darkCharcoal = Color(red: 0.2, green: 0.2, blue: 0.2)
        let midGray76 = Color(red: 118.0 / 255.0, green: 118.0 / 255.0, blue: 118.0 / 255.0) // #767676
        let midLight88 = Color(red: 136.0 / 255.0, green: 136.0 / 255.0, blue: 136.0 / 255.0) // #888888

        let darkLum = QRCodeService.shared.calculateRelativeLuminance(of: darkCharcoal)
        let gray76Lum = QRCodeService.shared.calculateRelativeLuminance(of: midGray76)
        let light88Lum = QRCodeService.shared.calculateRelativeLuminance(of: midLight88)

        #expect(darkLum < midpoint)
        #expect(gray76Lum >= midpoint)
        #expect(light88Lum >= midpoint)
        #expect(light88Lum < 0.45)

        // Confirm mid-light #888888 achieves strictly higher WCAG contrast on black than on white
        let contrastOnWhite = QRCodeService.shared.calculateContrastRatio(foreground: midLight88, background: .white)
        let contrastOnBlack = QRCodeService.shared.calculateContrastRatio(foreground: midLight88, background: .black)
        #expect(contrastOnBlack > contrastOnWhite)
    }

    @Test("sanitizeVCardURI trims whitespace and strips CRLF without backslash-escaping delimiters")
    func sanitizeVCardURIPreservesDelimiters() {
        let cleaned = QRCodeService.sanitizeVCardURI(" https://example.com/a,b;c\r\n ")
        #expect(cleaned == "https://example.com/a,b;c")
        #expect(!cleaned.contains("\\"))
    }

    @Test("vCard birthday formatter and normalizer always emit pure ASCII YYYY-MM-DD")
    func vCardBirthdayPOSIXASCIIOutput() throws {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        var comps = DateComponents()
        comps.year = 1995
        comps.month = 6
        comps.day = 7
        comps.hour = 12
        let date = try #require(gregorian.date(from: comps))

        let formatted = QRCodeService.formatVCardBirthday(date)
        #expect(formatted == "1995-06-07")
        #expect(formatted.allSatisfy(\.isASCII) == true)

        let normalizedCompact = QRCodeService.normalizeVCardBirthday("19950607")
        let normalizedISO = QRCodeService.normalizeVCardBirthday("1995-06-07T00:00:00Z")
        let normalizedInvalid = QRCodeService.normalizeVCardBirthday("2026-02-30")

        #expect(normalizedCompact == "1995-06-07")
        #expect(normalizedCompact.allSatisfy(\.isASCII) == true)
        #expect(normalizedISO == "1995-06-07")
        #expect(normalizedInvalid.isEmpty)
    }
}

// MARK: - Suite 2: SVG Mask, POSIX Coordinates & Semi-Transparent Halo Fix

@Suite("v0.3.3 Suite 2 — SVG Mask, POSIX Coordinates & Semi-Transparent Halo Fix")
struct QRHardeningSuite2SVGTests {
    @Test("SVG with transparent background and rounded-square logo uses userSpaceOnUse mask")
    @MainActor
    func svgTransparentBackgroundRoundedSquareMask() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let style = QRHardeningTestHelpers.makeStyle(
            isTransparentBackground: true,
            centerBackingShape: .roundedSquare
        )

        let result = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/svg-mask-test",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            logo: logo,
            style: style
        )

        let svg = try #require(result.svgString)
        #expect(svg.contains("maskUnits=\"userSpaceOnUse\""))
        #expect(svg.contains("x=\"0\" y=\"0\""))
        #expect(svg.contains("width=\"512\" height=\"512\" viewBox=\"0 0 512 512\""))
    }

    @Test("SVG with transparent background and circle logo uses userSpaceOnUse mask with circle cutout")
    @MainActor
    func svgTransparentBackgroundCircleMask() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let style = QRHardeningTestHelpers.makeStyle(
            isTransparentBackground: true,
            centerBackingShape: .circle
        )

        let result = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/svg-circle-mask",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            logo: logo,
            style: style
        )

        let svg = try #require(result.svgString)
        #expect(svg.contains("maskUnits=\"userSpaceOnUse\""))
        #expect(svg.contains("x=\"0\" y=\"0\""))
        #expect(svg.contains("mask=\"url(#qr-logo-cutout)\""))
    }

    @Test("SVG with semi-transparent background omits duplicate circle center backing shape")
    @MainActor
    func svgSemiTransparentBackgroundOmitsCircleBacking() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let semiWhite = Color(red: 1, green: 1, blue: 1, opacity: 0.5)
        let style = QRHardeningTestHelpers.makeStyle(
            isTransparentBackground: false,
            centerBackingShape: .circle
        )

        let result = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/semi-alpha-circle",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: semiWhite,
            dimension: 512,
            margin: 2,
            logo: logo,
            style: style
        )

        let svg = try #require(result.svgString)
        let groupContent = try #require(QRHardeningTestHelpers.extractPrimaryGroup(from: svg))
        #expect(svg.contains("fill-opacity=\"0.5\""))
        #expect(!groupContent.contains("<circle"))
    }

    @Test("SVG with semi-transparent background omits duplicate rounded-square center backing shape")
    @MainActor
    func svgSemiTransparentBackgroundOmitsRoundedSquareBacking() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let semiWhite = Color(red: 1, green: 1, blue: 1, opacity: 0.5)
        let style = QRHardeningTestHelpers.makeStyle(
            isTransparentBackground: false,
            centerBackingShape: .roundedSquare
        )

        let result = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/semi-alpha-rect",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: semiWhite,
            dimension: 512,
            margin: 2,
            logo: logo,
            style: style
        )

        let svg = try #require(result.svgString)
        let groupContent = try #require(QRHardeningTestHelpers.extractPrimaryGroup(from: svg))
        #expect(!groupContent.contains("<rect"))
    }

    @Test("SVG with opaque background emits circle center backing shape")
    @MainActor
    func svgOpaqueBackgroundEmitsCircleBacking() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let opaqueWhite = Color(red: 1, green: 1, blue: 1, opacity: 1.0)
        let style = QRHardeningTestHelpers.makeStyle(
            isTransparentBackground: false,
            centerBackingShape: .circle
        )

        let result = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/opaque-circle",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: opaqueWhite,
            dimension: 512,
            margin: 2,
            logo: logo,
            style: style
        )

        let svg = try #require(result.svgString)
        let groupContent = try #require(QRHardeningTestHelpers.extractPrimaryGroup(from: svg))
        #expect(groupContent.contains("<circle"))
        #expect(groupContent.contains("fill=\"#FFFFFF\""))
    }

    @Test("SVG with opaque background emits rounded-square center backing shape")
    @MainActor
    func svgOpaqueBackgroundEmitsRoundedSquareBacking() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let opaqueWhite = Color(red: 1, green: 1, blue: 1, opacity: 1.0)
        let style = QRHardeningTestHelpers.makeStyle(
            isTransparentBackground: false,
            centerBackingShape: .roundedSquare
        )

        let result = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/opaque-rect",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: opaqueWhite,
            dimension: 512,
            margin: 2,
            logo: logo,
            style: style
        )

        let svg = try #require(result.svgString)
        let groupContent = try #require(QRHardeningTestHelpers.extractPrimaryGroup(from: svg))
        #expect(groupContent.contains("<rect"))
        #expect(groupContent.contains("fill=\"#FFFFFF\""))
    }

    @Test("SVG numeric attributes and coordinates use POSIX ASCII digits and dot separator")
    @MainActor
    func svgCoordinatesUsePOSIXDotNeverCommas() throws {
        let style = QRHardeningTestHelpers.makeStyle(
            moduleStyle: .rounded,
            finderEyeStyle: .soft,
            useGradient: true,
            gradientEndColor: .blue,
            captionText: "Scan Me"
        )

        let result = QRCodeService.shared.generate(
            payload: "https://pocketkit.app/posix-coords",
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 513.5,
            margin: 2,
            style: style
        )

        let svg = try #require(result.svgString)
        #expect(svg.contains("width=\"513.5\""))
        #expect(!svg.contains("width=\"513,5\""))

        // Verify numeric attribute values (e.g. width="...", font-size="...", x1="...", y1="...") contain only POSIX characters
        let pattern = "(?:width|height|x1|y1|x2|y2|font-size)=\"([^\"]+)\""
        let regex = try NSRegularExpression(pattern: pattern)
        let nsSVG = svg as NSString
        let matches = regex.matches(in: svg, range: NSRange(location: 0, length: nsSVG.length))
        #expect(!matches.isEmpty)
        for match in matches {
            let value = nsSVG.substring(with: match.range(at: 1))
            let validChars = value.allSatisfy { ch in
                (ch.isASCII && ch.isNumber) || ch == "." || ch == "-"
            }
            #expect(validChars)
            #expect(!value.contains(","))
        }
    }
}

// MARK: - Suite 3: PDF Grayscale/CMYK Custom Logo Calibration & sRGB PNG Parity

@Suite("v0.3.3 Suite 3 — PDF Logo Calibration & sRGB PNG Parity")
struct QRHardeningSuite3PDFAndSRGBTests {
    @Test("PDF render succeeds in sRGB with transparent RGBA custom logo")
    @MainActor
    func pdfSRGBWithTransparentLogo() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let style = QRHardeningTestHelpers.makeStyle(centerBackingShape: .roundedSquare)

        let pdfData = try #require(
            QRCodeService.shared.generatePDF(
                payload: "https://pocketkit.app/pdf-srgb",
                correctionLevel: .high,
                foregroundColor: .black,
                backgroundColor: .white,
                pageDimension: 512,
                margin: 2,
                logo: logo,
                style: style,
                colorSpace: .sRGB
            )
        )
        let isValid = QRHardeningTestHelpers.verifyValidSinglePagePDF(pdfData)
        #expect(isValid)
    }

    @Test("PDF render succeeds in Grayscale with transparent RGBA custom logo")
    @MainActor
    func pdfGrayscaleWithTransparentLogo() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let style = QRHardeningTestHelpers.makeStyle(centerBackingShape: .circle)

        let pdfData = try #require(
            QRCodeService.shared.generatePDF(
                payload: "https://pocketkit.app/pdf-grayscale",
                correctionLevel: .high,
                foregroundColor: .black,
                backgroundColor: .white,
                pageDimension: 512,
                margin: 2,
                logo: logo,
                style: style,
                colorSpace: .grayscale
            )
        )
        let isValid = QRHardeningTestHelpers.verifyValidSinglePagePDF(pdfData)
        #expect(isValid)
    }

    @Test("PDF render succeeds in CMYK with transparent RGBA custom logo")
    @MainActor
    func pdfCMYKWithTransparentLogo() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let style = QRHardeningTestHelpers.makeStyle(centerBackingShape: .roundedSquare)

        let pdfData = try #require(
            QRCodeService.shared.generatePDF(
                payload: "https://pocketkit.app/pdf-cmyk",
                correctionLevel: .high,
                foregroundColor: .black,
                backgroundColor: .white,
                pageDimension: 512,
                margin: 2,
                logo: logo,
                style: style,
                colorSpace: .cmyk
            )
        )
        let isValid = QRHardeningTestHelpers.verifyValidSinglePagePDF(pdfData)
        #expect(isValid)
    }

    @Test("PDF render succeeds across all QRPDFColorSpace modes with opaque logo and caption")
    @MainActor
    func pdfAllColorSpacesWithOpaqueLogoAndCaption() throws {
        let opaqueLogo = try QRHardeningTestHelpers.makeOpaqueLogoNSImage()
        let style = QRHardeningTestHelpers.makeStyle(
            centerBackingShape: .roundedSquare,
            captionText: "Print Vector"
        )

        for space in QRPDFColorSpace.allCases {
            let job = try #require(
                QRCodeService.shared.preparePDFRenderJob(
                    payload: "https://pocketkit.app/pdf-opaque-\(space.shortName)",
                    correctionLevel: .high,
                    foregroundColor: .black,
                    backgroundColor: .white,
                    pageDimension: 512,
                    margin: 2,
                    logo: opaqueLogo,
                    style: style,
                    colorSpace: space
                )
            )
            let pdfData = try #require(QRCodeService.renderPDF(job: job))
            let isValid = QRHardeningTestHelpers.verifyValidSinglePagePDF(pdfData)
            #expect(isValid)
        }
    }

    @Test("render(job:) produces a CGImage tagged with calibrated sRGB color space")
    @MainActor
    func pngRenderUsesCalibratedSRGB() throws {
        let job = try #require(
            QRCodeService.shared.prepareRenderJob(
                payload: "https://pocketkit.app/srgb-parity",
                correctionLevel: .medium,
                foregroundColor: .black,
                backgroundColor: .white,
                dimension: 256,
                margin: 2
            )
        )

        let output = QRCodeService.render(job: job)
        let cgImage = try #require(output.cgImage)
        let colorSpaceName = cgImage.colorSpace?.name
        #expect(colorSpaceName == CGColorSpace.sRGB)
        #expect(output.pngData != nil)
    }

    @Test("render(job:) with gradient and custom logo maintains sRGB color space")
    @MainActor
    func pngRenderWithGradientAndLogoUsesSRGB() throws {
        let logo = try QRHardeningTestHelpers.makeTransparentLogoNSImage()
        let style = QRHardeningTestHelpers.makeStyle(
            moduleStyle: .rounded,
            useGradient: true,
            gradientEndColor: .indigo,
            centerBackingShape: .circle
        )
        let job = try #require(
            QRCodeService.shared.prepareRenderJob(
                payload: "https://pocketkit.app/srgb-gradient-logo",
                correctionLevel: .high,
                foregroundColor: .black,
                backgroundColor: .white,
                dimension: 256,
                margin: 2,
                logo: logo,
                style: style
            )
        )

        let output = QRCodeService.render(job: job)
        let cgImage = try #require(output.cgImage)
        let colorSpaceName = cgImage.colorSpace?.name
        #expect(colorSpaceName == CGColorSpace.sRGB)
    }

    @Test("Repeated sequential PDF renders succeed cleanly using shared CIContext")
    @MainActor
    func repeatedSequentialPDFRendersSucceed() throws {
        let spaces: [QRPDFColorSpace] = [.sRGB, .grayscale, .cmyk, .sRGB, .cmyk]
        for (index, space) in spaces.enumerated() {
            let job = try #require(
                QRCodeService.shared.preparePDFRenderJob(
                    payload: "https://pocketkit.app/sequential-pdf-\(index)",
                    correctionLevel: .medium,
                    foregroundColor: .black,
                    backgroundColor: .white,
                    pageDimension: 512,
                    margin: 2,
                    colorSpace: space
                )
            )
            let pdfData = try #require(QRCodeService.renderPDF(job: job))
            let isValid = QRHardeningTestHelpers.verifyValidSinglePagePDF(pdfData)
            #expect(isValid)
        }
    }
}

// MARK: - Suite 4: Smart Parser — Multi-CC/BCC, WhatsApp +, Deterministic PRODID & RFC 5545 DURATION

@Suite("v0.3.3 Suite 4 — Smart Parser, Multi-CC/BCC, WhatsApp + & RFC 5545 DURATION")
struct QRHardeningSuite4SmartParserTests {
    @Test("mailto with multiple cc and bcc parameters preserves all recipients")
    func mailtoPreservesAllCCAndBCC() throws {
        let parsed = QRCodeService.parseRawPayload(
            "mailto:a@b.com?cc=c1@b.com&cc=c2@b.com&bcc=d1@b.com&bcc=d2@b.com"
        )
        guard case .email(let email) = parsed else {
            Issue.record("Expected .email payload")
            return
        }
        #expect(email.to == "a@b.com")
        #expect(email.cc == "c1@b.com, c2@b.com")
        #expect(email.bcc == "d1@b.com, d2@b.com")
    }

    @Test("mailto with repeated to, percent-encoded cc, and subject parses cleanly")
    func mailtoRepeatedToAndEncodedCC() throws {
        let parsed = QRCodeService.parseRawPayload(
            "mailto:a@b.com?to=b@b.com&cc=c1%40b.com&cc=c2%40b.com&subject=Hello%20Team"
        )
        guard case .email(let email) = parsed else {
            Issue.record("Expected .email payload")
            return
        }
        #expect(email.to == "a@b.com, b@b.com")
        #expect(email.cc == "c1@b.com, c2@b.com")
        #expect(email.subject == "Hello Team")
    }

    @Test("WhatsApp wa.me link decodes plus signs in text query as spaces")
    func whatsappWaMeDecodesPlusAsSpace() {
        let parsed = QRCodeService.parseRawPayload("https://wa.me/8801711000000?text=Hello+World")
        guard case .whatsapp(let wa) = parsed else {
            Issue.record("Expected .whatsapp payload")
            return
        }
        #expect(wa.phoneNumber == "+8801711000000")
        #expect(wa.message == "Hello World")
    }

    @Test("WhatsApp wa.me link preserves percent-encoded %2B as literal plus sign")
    func whatsappWaMePreservesPercentEncodedPlus() {
        let parsed = QRCodeService.parseRawPayload("https://wa.me/8801711000000?text=1%2B1%3D2")
        guard case .whatsapp(let wa) = parsed else {
            Issue.record("Expected .whatsapp payload")
            return
        }
        #expect(wa.phoneNumber == "+8801711000000")
        #expect(wa.message == "1+1=2")
    }

    @Test("WhatsApp api.whatsapp.com/send decodes spaces from + while preserving %2B")
    func whatsappApiSendDecodesMixedPlusAndEncodedPlus() {
        let parsed = QRCodeService.parseRawPayload(
            "https://api.whatsapp.com/send?phone=8801711000000&text=Order+Confirmed+2%2B2"
        )
        guard case .whatsapp(let wa) = parsed else {
            Issue.record("Expected .whatsapp payload")
            return
        }
        #expect(wa.phoneNumber == "+8801711000000")
        #expect(wa.message == "Order Confirmed 2+2")
    }

    @Test("encodeEventPayload emits deterministic PRODID immediately after VERSION:2.0")
    func encodeEventPayloadDeterministicPRODID() {
        let start = Date(timeIntervalSince1970: 1_798_192_800) // 2026-12-25T10:00:00Z
        let end = start.addingTimeInterval(3600)
        let event = QREventPayload(
            title: "Release Review",
            location: "Studio A",
            isAllDay: false,
            startDate: start,
            endDate: end,
            eventDescription: "Final sign-off"
        )

        let first = QRCodeService.encodeEventPayload(event)
        let second = QRCodeService.encodeEventPayload(event)
        #expect(first == second)

        let lines = first.components(separatedBy: "\r\n")
        #expect(lines.count >= 4)
        #expect(lines[0] == "BEGIN:VCALENDAR")
        #expect(lines[1] == "VERSION:2.0")
        #expect(lines[2] == "PRODID:-//PocketKit//QR Code Studio//EN")
    }

    @Test("iCal event parser computes endDate from DURATION:PT1H when DTEND is omitted")
    func parseICalEventDurationPT1H() {
        let ical = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        SUMMARY:Standup
        DTSTART:20261225T100000Z
        DURATION:PT1H
        END:VEVENT
        END:VCALENDAR
        """
        let parsed = QRCodeService.parseRawPayload(ical)
        guard case .event(let event) = parsed else {
            Issue.record("Expected .event payload")
            return
        }
        let delta = event.endDate.timeIntervalSince(event.startDate)
        #expect(delta == 3600)
        #expect(!event.isAllDay)
    }

    @Test("iCal event parser computes endDate from DURATION:PT1H30M")
    func parseICalEventDurationPT1H30M() {
        let ical = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        SUMMARY:Workshop
        DTSTART:20261225T100000Z
        DURATION:PT1H30M
        END:VEVENT
        END:VCALENDAR
        """
        let parsed = QRCodeService.parseRawPayload(ical)
        guard case .event(let event) = parsed else {
            Issue.record("Expected .event payload")
            return
        }
        let delta = event.endDate.timeIntervalSince(event.startDate)
        #expect(delta == 5400)
    }

    @Test("iCal event parser computes endDate from DURATION:P1D for timed event")
    func parseICalEventDurationP1D() {
        let ical = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        SUMMARY:Hackathon
        DTSTART:20261225T100000Z
        DURATION:P1D
        END:VEVENT
        END:VCALENDAR
        """
        let parsed = QRCodeService.parseRawPayload(ical)
        guard case .event(let event) = parsed else {
            Issue.record("Expected .event payload")
            return
        }
        let delta = event.endDate.timeIntervalSince(event.startDate)
        #expect(delta == 86400)
    }

    @Test("iCal event parser computes endDate from DURATION:P2W")
    func parseICalEventDurationP2W() {
        let ical = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        SUMMARY:Sprint
        DTSTART:20261225T100000Z
        DURATION:P2W
        END:VEVENT
        END:VCALENDAR
        """
        let parsed = QRCodeService.parseRawPayload(ical)
        guard case .event(let event) = parsed else {
            Issue.record("Expected .event payload")
            return
        }
        let delta = event.endDate.timeIntervalSince(event.startDate)
        #expect(delta == 14 * 86400)
    }

    @Test("iCal all-day event with DURATION:P2D computes inclusive 2-day endDate")
    func parseICalAllDayEventDurationP2D() {
        let ical = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        SUMMARY:Conference
        DTSTART;VALUE=DATE:20261225
        DURATION:P2D
        END:VEVENT
        END:VCALENDAR
        """
        let parsed = QRCodeService.parseRawPayload(ical)
        guard case .event(let event) = parsed else {
            Issue.record("Expected .event payload")
            return
        }
        #expect(event.isAllDay)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let startComps = cal.dateComponents([.year, .month, .day], from: event.startDate)
        let endComps = cal.dateComponents([.year, .month, .day], from: event.endDate)

        #expect(startComps.year == 2026)
        #expect(startComps.month == 12)
        #expect(startComps.day == 25)
        #expect(endComps.year == 2026)
        #expect(endComps.month == 12)
        #expect(endComps.day == 26)
    }
}

// MARK: - Suite 5: Batch CSV Leading Blank Lines & Escaped Wi-Fi Slug

@Suite("v0.3.3 Suite 5 — Batch CSV Leading Blank Lines & Escaped Wi-Fi Slug")
struct QRHardeningSuite5BatchParserTests {
    @Test("CSV with 1 leading blank line detects header and excludes header from QR items")
    func csvSingleLeadingBlankLineDetectsHeader() {
        let input = "\npayload,filename,caption\nhttps://a.com,alpha,Scan"
        let result = QRBatchParser.parse(input)

        #expect(result.items.count == 1)
        let item = result.items.first
        #expect(item?.payload == "https://a.com")
        #expect(item?.sanitizedFilename == "alpha")
        #expect(item?.caption == "Scan")
        #expect(!result.items.contains { $0.payload == "payload" })
    }

    @Test("CSV with 2 leading blank lines detects header and excludes header from QR items")
    func csvTwoLeadingBlankLinesDetectsHeader() {
        let input = "\n\npayload,filename,caption\nhttps://a.com,alpha,Scan"
        let result = QRBatchParser.parse(input)

        #expect(result.items.count == 1)
        let item = result.items.first
        #expect(item?.payload == "https://a.com")
        #expect(item?.sanitizedFilename == "alpha")
        #expect(item?.caption == "Scan")
    }

    @Test("CSV with whitespace-only leading blank lines detects header cleanly")
    func csvWhitespaceLeadingBlankLinesDetectsHeader() {
        let input = "   \n\t \npayload,filename,caption\nhttps://b.com,beta,Hello"
        let result = QRBatchParser.parse(input)

        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == "https://b.com")
        #expect(result.items.first?.sanitizedFilename == "beta")
        #expect(result.items.first?.caption == "Hello")
    }

    @Test("CSV with UTF-8 BOM and leading blank lines detects header cleanly")
    func csvUTF8BOMPlusLeadingBlankLines() {
        let input = "\u{FEFF}\n\npayload,filename,caption\nhttps://a.com,alpha,Scan"
        let result = QRBatchParser.parse(input)

        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == "https://a.com")
        #expect(result.items.first?.sanitizedFilename == "alpha")
        #expect(result.items.first?.caption == "Scan")
    }

    @Test("deriveSlug preserves full unescaped Wi-Fi SSID containing escaped semicolon")
    func wifiSlugUnescapesSemicolon() {
        let slug = QRBatchParser.deriveSlug(
            from: #"WIFI:T:WPA;S:Cafe\;Guest;P:secret;;"#,
            fallbackIndex: 1
        )
        #expect(slug.contains("Cafe"))
        #expect(slug.contains("Guest"))
        #expect(!slug.contains("\\"))
    }

    @Test("deriveSlug unescapes colon, comma, and backslash in Wi-Fi SSID cleanly")
    func wifiSlugUnescapesColonCommaBackslash() {
        let slug = QRBatchParser.deriveSlug(
            from: #"WIFI:T:WPA;S:A\:B\,C\\D;P:1234;;"#,
            fallbackIndex: 1
        )
        #expect(slug.contains("A"))
        #expect(slug.contains("B"))
        #expect(slug.contains("C"))
        #expect(slug.contains("D"))
        #expect(!slug.contains("\\"))
    }

    @Test("Line-by-line batch parse of escaped Wi-Fi QR derives unescaped SSID filename")
    func wifiBatchParseDerivesUnescapedSlug() {
        let result = QRBatchParser.parse(#"WIFI:T:WPA;S:Cafe\;Guest;P:secret;;"#)
        #expect(result.items.count == 1)
        let filename = result.items.first?.sanitizedFilename ?? ""
        #expect(filename.contains("Cafe"))
        #expect(filename.contains("Guest"))
    }
}

// MARK: - Suite 6: Corrupt JSON Quarantine on Disk

@Suite("v0.3.3 Suite 6 — Corrupt JSON Quarantine on Disk")
struct QRHardeningSuite6StoreQuarantineTests {
    @Test("QRHistoryStore quarantines corrupt non-empty history.json and preserves backup across saves")
    func historyStoreQuarantinesCorruptJSON() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "history-corrupt")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRHistoryStore(baseDirectoryURL: tempDir)
        let corruptBytes = Data("{not valid history json".utf8)
        try corruptBytes.write(to: store.historyFileURL, options: .atomic)

        let loaded = store.loadEntries()
        #expect(loaded.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.historyFileURL.path))

        let filesAfterLoad = try FileManager.default.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: nil
        )
        let quarantined = filesAfterLoad.filter { $0.lastPathComponent.contains(".corrupt-") }
        #expect(quarantined.count == 1)
        let backupURL = try #require(quarantined.first)
        let backupBytes = try Data(contentsOf: backupURL)
        #expect(backupBytes == corruptBytes)

        // Subsequent save must not destroy the quarantined original bytes
        try store.saveEntries([])
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
        let persistedBackup = try Data(contentsOf: backupURL)
        #expect(persistedBackup == corruptBytes)
    }

    @Test("QRFolderStore quarantines corrupt non-empty qr-folders.json and preserves backup across saves")
    func folderStoreQuarantinesCorruptJSON() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "folder-corrupt")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let foldersURL = tempDir.appendingPathComponent("qr-folders.json", isDirectory: false)
        let corruptBytes = Data("[corrupt folders payload".utf8)
        try corruptBytes.write(to: foldersURL, options: .atomic)

        let store = QRFolderStore(fileURL: foldersURL)
        let loaded = store.loadFolders()
        #expect(loaded.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: foldersURL.path))

        let filesAfterLoad = try FileManager.default.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: nil
        )
        let quarantined = filesAfterLoad.filter { $0.lastPathComponent.contains(".corrupt-") }
        #expect(quarantined.count == 1)
        let backupURL = try #require(quarantined.first)
        let backupBytes = try Data(contentsOf: backupURL)
        #expect(backupBytes == corruptBytes)

        try store.saveFolders([])
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test("QRStylePresetStore quarantines corrupt non-empty presets.json and preserves backup across saves")
    func presetStoreQuarantinesCorruptJSON() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "preset-corrupt")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)
        let corruptBytes = Data("corrupt presets bytes!!!".utf8)
        try corruptBytes.write(to: store.presetsFileURL, options: .atomic)

        let loaded = store.loadPresets()
        #expect(loaded.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.presetsFileURL.path))

        let filesAfterLoad = try FileManager.default.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: nil
        )
        let quarantined = filesAfterLoad.filter { $0.lastPathComponent.contains(".corrupt-") }
        #expect(quarantined.count == 1)
        let backupURL = try #require(quarantined.first)
        let backupBytes = try Data(contentsOf: backupURL)
        #expect(backupBytes == corruptBytes)

        try store.savePresets([])
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test("QRHistoryStore ignores 0-byte history.json without creating corrupt backups")
    func historyStoreZeroByteDoesNotQuarantine() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "history-empty")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRHistoryStore(baseDirectoryURL: tempDir)
        try Data().write(to: store.historyFileURL, options: .atomic)

        let loaded = store.loadEntries()
        #expect(loaded.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
        let quarantined = files.filter { $0.lastPathComponent.contains(".corrupt-") }
        #expect(quarantined.isEmpty)
    }

    @Test("QRFolderStore ignores 0-byte qr-folders.json without creating corrupt backups")
    func folderStoreZeroByteDoesNotQuarantine() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "folder-empty")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let foldersURL = tempDir.appendingPathComponent("qr-folders.json", isDirectory: false)
        try Data().write(to: foldersURL, options: .atomic)

        let store = QRFolderStore(fileURL: foldersURL)
        let loaded = store.loadFolders()
        #expect(loaded.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
        let quarantined = files.filter { $0.lastPathComponent.contains(".corrupt-") }
        #expect(quarantined.isEmpty)
    }

    @Test("QRStylePresetStore ignores 0-byte presets.json without creating corrupt backups")
    func presetStoreZeroByteDoesNotQuarantine() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "preset-empty")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = QRStylePresetStore(baseDirectoryURL: tempDir)
        try Data().write(to: store.presetsFileURL, options: .atomic)

        let loaded = store.loadPresets()
        #expect(loaded.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
        let quarantined = files.filter { $0.lastPathComponent.contains(".corrupt-") }
        #expect(quarantined.isEmpty)
    }
}

// MARK: - Suite 7: ViewModel Generation, vCard Standards & Saved Folder Parity

@Suite("v0.3.3 Suite 7 — ViewModel Generation, vCard Standards & Saved Folder Parity")
struct QRHardeningSuite7ViewModelVCardAndFoldersTests {
    @Test("vCard emits FN from organization when first and last name are empty")
    @MainActor
    func vCardEmitsOrganizationAsFN() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-vcard-org")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .vcard
        viewModel.contactFirstName = ""
        viewModel.contactLastName = ""
        viewModel.contactOrganization = "Acme Corp"

        let lines = viewModel.payload.components(separatedBy: "\r\n")
        #expect(lines.contains("FN:Acme Corp"))
        #expect(lines.contains("ORG:Acme Corp"))
    }

    @Test("vCard emits FN from nickname when name and organization are empty")
    @MainActor
    func vCardEmitsNicknameAsFN() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-vcard-nick")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .vcard
        viewModel.contactFirstName = ""
        viewModel.contactLastName = ""
        viewModel.contactOrganization = ""
        viewModel.contactNickname = "Omar"

        let lines = viewModel.payload.components(separatedBy: "\r\n")
        #expect(lines.contains("FN:Omar"))
        #expect(lines.contains("NICKNAME:Omar"))
    }

    @Test("vCard prefers organization over nickname for FN fallback")
    @MainActor
    func vCardPrefersOrganizationOverNicknameForFN() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-vcard-org-nick")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .vcard
        viewModel.contactOrganization = "Acme Corp"
        viewModel.contactNickname = "Omar"

        let lines = viewModel.payload.components(separatedBy: "\r\n")
        #expect(lines.contains("FN:Acme Corp"))
        #expect(!lines.contains("FN:Omar"))
    }

    @Test("vCard omits FN when only email is populated")
    @MainActor
    func vCardOmitsFNWhenOnlyEmailSet() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-vcard-email")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .vcard
        viewModel.contactEmail = "hello@example.com"

        let lines = viewModel.payload.components(separatedBy: "\r\n")
        let hasFN = lines.contains { $0.hasPrefix("FN:") }
        #expect(!hasFN)
        #expect(lines.contains("EMAIL;TYPE=INTERNET:hello@example.com"))
    }

    @Test("vCard emits website, LinkedIn, and GitHub URIs without backslash-escaping commas or semicolons")
    @MainActor
    func vCardEmitsURIsWithoutBackslashEscapes() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-vcard-uri")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .vcard
        viewModel.contactWebsite = "https://example.com/a,b;c"
        viewModel.contactLinkedIn = "https://linkedin.com/in/a,b;c"
        viewModel.contactGitHub = "https://github.com/a,b;c"

        let lines = viewModel.payload.components(separatedBy: "\r\n")
        #expect(lines.contains("URL:https://example.com/a,b;c"))
        #expect(lines.contains("X-SOCIALPROFILE;type=linkedin:https://linkedin.com/in/a,b;c"))
        #expect(lines.contains("X-SOCIALPROFILE;type=github:https://github.com/a,b;c"))
    }

    @Test("Saved social folder entry with full URL does not double-prefix host")
    @MainActor
    func savedSocialFullURLDoesNotDoublePrefix() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-saved-social")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let folder = try #require(viewModel.createFolder(name: "Socials"))
        viewModel.selectedType = .social
        viewModel.socialPlatform = .github
        viewModel.socialHandle = "https://github.com/pocketkit"

        let savedItem = try #require(viewModel.saveCurrentQR(toFolder: folder.id, customTitle: "GitHub"))
        let thumbnail = try #require(viewModel.savedQRThumbnailImage(for: savedItem))
        let decoded = try #require(QRCodeService.decodeQRPayload(from: thumbnail))

        #expect(decoded == "https://github.com/pocketkit")
        #expect(!decoded.contains("https://github.com/https://"))
    }

    @Test("Saved WhatsApp folder entry strips non-ASCII digits matching QRCodeService.encodeWhatsAppPayload")
    @MainActor
    func savedWhatsAppStripsNonASCIIDigits() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-saved-wa")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let waPayload = QRWhatsAppPayload(
            phoneNumber: "+880 1711-000000 ০১২৩",
            message: "Hello"
        )
        let expectedWire = QRCodeService.encodeWhatsAppPayload(waPayload)
        #expect(expectedWire == "https://wa.me/8801711000000?text=Hello")

        let folder = try #require(viewModel.createFolder(name: "Chats"))
        viewModel.selectedType = .whatsapp
        viewModel.applyWhatsAppPayload(waPayload)

        let savedItem = try #require(viewModel.saveCurrentQR(toFolder: folder.id, customTitle: "WA"))
        let thumbnail = try #require(viewModel.savedQRThumbnailImage(for: savedItem))
        let decoded = try #require(QRCodeService.decodeQRPayload(from: thumbnail))

        #expect(decoded == expectedWire)
    }

    @Test("Saved folder live render succeeds with custom caption color and SF Symbol center mark")
    @MainActor
    func savedQRRenderWithCustomCaptionColorAndSymbolCenterMark() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-saved-caption-symbol")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let folder = try #require(viewModel.createFolder(name: "Branded"))
        viewModel.selectedType = .urlText
        viewModel.inputText = "https://pocketkit.app/branded"
        viewModel.centerMarkType = .symbol
        viewModel.centerSymbolPreset = .star
        viewModel.captionText = "Scan Here"
        viewModel.useCustomCaptionColor = true
        viewModel.captionColor = Color(red: 0.5, green: 0.1, blue: 0.8)

        let savedItem = try #require(viewModel.saveCurrentQR(toFolder: folder.id, customTitle: "Branded"))
        let thumbnail = try #require(viewModel.savedQRThumbnailImage(for: savedItem))

        #expect(thumbnail.size.width > 0)
        #expect(thumbnail.size.height > thumbnail.size.width)
    }

    @Test("swapColors swaps foreground and background cleanly in a single render step")
    @MainActor
    func swapColorsSwapsInSingleStep() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-swap-colors")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.inputText = "https://pocketkit.app/swap"
        let fg = Color(red: 0.1, green: 0.2, blue: 0.3)
        let bg = Color(red: 0.9, green: 0.8, blue: 0.7)
        viewModel.foregroundColor = fg
        viewModel.backgroundColor = bg

        let beforeCounter = viewModel.generationCounter
        viewModel.swapColors()
        let afterCounter = viewModel.generationCounter

        #expect(afterCounter == beforeCounter + 1)

        let newFG = try #require(NSColor(viewModel.foregroundColor).usingColorSpace(.sRGB))
        let newBG = try #require(NSColor(viewModel.backgroundColor).usingColorSpace(.sRGB))
        #expect(abs(newFG.redComponent - 0.9) < 0.01)
        #expect(abs(newBG.redComponent - 0.1) < 0.01)
    }

    @Test("Color preset mutation inside performUndoableStyleMutation triggers 1 render and 1 undo step")
    @MainActor
    func colorPresetSingleRenderAndSingleUndoStep() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-color-preset")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.inputText = "https://pocketkit.app/preset"
        let beforeCounter = viewModel.generationCounter
        let beforeUndoCount = viewModel.styleUndoStack.undoEntries.count

        viewModel.performUndoableStyleMutation(actionName: "Color Preset") {
            viewModel.foregroundColor = Color(red: 0.75, green: 0.15, blue: 0.25)
            viewModel.backgroundColor = Color(red: 0.20, green: 0.30, blue: 0.40)
        }

        #expect(viewModel.generationCounter == beforeCounter + 1)
        #expect(viewModel.styleUndoStack.undoEntries.count == beforeUndoCount + 1)

        let appliedFG = try #require(NSColor(viewModel.foregroundColor).usingColorSpace(.sRGB))
        let appliedBG = try #require(NSColor(viewModel.backgroundColor).usingColorSpace(.sRGB))
        #expect(abs(appliedFG.redComponent - 0.75) < 0.02)
        #expect(abs(appliedBG.redComponent - 0.20) < 0.02)

        viewModel.undoStyle()
        let restoredFG = try #require(NSColor(viewModel.foregroundColor).usingColorSpace(.sRGB))
        let restoredBG = try #require(NSColor(viewModel.backgroundColor).usingColorSpace(.sRGB))
        #expect(restoredFG.redComponent < 0.05)
        #expect(restoredBG.redComponent > 0.95)
    }
}

// MARK: - Suite 8: Custom Logo Undo/Redo, Quick Caption Undo & Views/Location/Event Helpers

@Suite("v0.3.3 Suite 8 — Custom Logo Undo/Redo, Quick Caption Undo & View Helpers")
struct QRHardeningSuite8UndoLocationAndEventHelperTests {
    @Test("Replacing Logo A with Logo B supports Undo restoring Logo A and Redo restoring Logo B")
    @MainActor
    func undoRedoCustomLogoSwapPreservesIdentity() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-logo-swap")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let logoA = try QRHardeningTestHelpers.makeOpaqueLogoNSImage(r: 0.9, g: 0.1, b: 0.1)
        let logoB = try QRHardeningTestHelpers.makeOpaqueLogoNSImage(r: 0.1, g: 0.2, b: 0.9)

        viewModel.logo = logoA
        #expect(viewModel.activeCenterImage === logoA)

        viewModel.performUndoableStyleMutation(actionName: "Choose Logo") {
            viewModel.logo = logoB
        }
        #expect(viewModel.activeCenterImage === logoB)
        #expect(viewModel.canUndoStyle)

        viewModel.undoStyle()
        #expect(viewModel.activeCenterImage === logoA)
        #expect(viewModel.canRedoStyle)

        viewModel.redoStyle()
        #expect(viewModel.activeCenterImage === logoB)
    }

    @Test("removeLogo clears center mark to .none and Undo restores exact previous logo image")
    @MainActor
    func removeLogoAndUndoRestoresPreviousLogo() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-remove-logo")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let logoA = try QRHardeningTestHelpers.makeTransparentLogoNSImage(r: 0.2, g: 0.7, b: 0.3)
        viewModel.logo = logoA
        #expect(viewModel.centerMarkType == .image)
        #expect(viewModel.activeCenterImage === logoA)

        viewModel.removeLogo()
        #expect(viewModel.centerMarkType == .none)
        #expect(viewModel.activeCenterImage == nil)
        #expect(viewModel.logo == nil)

        viewModel.undoStyle()
        #expect(viewModel.centerMarkType == .image)
        #expect(viewModel.activeCenterImage === logoA)
    }

    @Test("applySocialQuickCaption records an Undo step even when captionPosition is already .bottom")
    @MainActor
    func applySocialQuickCaptionRecordsUndoWhenAlreadyBottom() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-quick-caption")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .social
        viewModel.socialPlatform = .github
        viewModel.socialHandle = "pocketkit"
        viewModel.captionPosition = .bottom
        viewModel.captionText = "Old Caption"

        let undoCountBefore = viewModel.styleUndoStack.undoEntries.count
        viewModel.applySocialQuickCaption()

        #expect(viewModel.captionText == "@pocketkit")
        #expect(viewModel.styleUndoStack.undoEntries.count == undoCountBefore + 1)

        viewModel.undoStyle()
        #expect(viewModel.captionText == "Old Caption")
    }

    @Test("applySocialQuickCaption supports full Undo then Redo round-trip")
    @MainActor
    func applySocialQuickCaptionUndoThenRedo() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "vm-quick-caption-redo")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .social
        viewModel.socialPlatform = .github
        viewModel.socialHandle = "pocketkit"
        viewModel.captionPosition = .bottom
        viewModel.captionText = "Before"

        viewModel.applySocialQuickCaption()
        #expect(viewModel.captionText == "@pocketkit")

        viewModel.undoStyle()
        #expect(viewModel.captionText == "Before")

        viewModel.redoStyle()
        #expect(viewModel.captionText == "@pocketkit")
    }

    @Test("QRLocationMapPreview.formatCoordinate emits POSIX ASCII dot decimals")
    func locationMapPreviewFormatCoordinatePOSIX() {
        let latText = QRLocationMapPreview.formatCoordinate(23.8103)
        let lonText = QRLocationMapPreview.formatCoordinate(-122.4194)

        #expect(latText == "23.810300")
        #expect(lonText == "-122.419400")
        #expect(latText.allSatisfy(\.isASCII) == true)
        #expect(!latText.contains(","))
    }

    @Test("QREventDateTimePickerSheet.clampedEndDate clamps earlier candidate to minimumDate")
    func eventDateTimePickerClampsEarlierCandidate() {
        let start = Date(timeIntervalSince1970: 1_798_192_800)
        let earlier = start.addingTimeInterval(-1800)

        let clamped = QREventDateTimePickerSheet.clampedEndDate(earlier, minimumDate: start)
        #expect(clamped == start)
    }

    @Test("QREventDateTimePickerSheet.clampedEndDate preserves later candidate")
    func eventDateTimePickerPreservesLaterCandidate() {
        let start = Date(timeIntervalSince1970: 1_798_192_800)
        let later = start.addingTimeInterval(3600)

        let clamped = QREventDateTimePickerSheet.clampedEndDate(later, minimumDate: start)
        #expect(clamped == later)
    }

    @Test("QREventDateTimePickerSheet.clampedEndDate returns candidate unchanged when minimumDate is nil")
    func eventDateTimePickerNoMinimumLeavesDateUnchanged() {
        let candidate = Date(timeIntervalSince1970: 1_798_190_000)
        let clamped = QREventDateTimePickerSheet.clampedEndDate(candidate, minimumDate: nil)
        #expect(clamped == candidate)
    }

    @Test("QRLocationRequestHelper.cancel safely clears pending state and exposes 15s timeout defaults")
    @MainActor
    func locationRequestHelperCancelAndTimeoutDefaults() {
        let helper = QRLocationRequestHelper()
        #expect(!helper.isRequestInFlight)

        helper.cancel()
        helper.cancel()

        #expect(!helper.isRequestInFlight)
        #expect(QRLocationRequestHelper.defaultTimeoutDuration == .seconds(15))
        #expect(!QRLocationRequestHelper.timeoutFailureMessage.isEmpty)

        let timedOutOutcome = QRLocationRequestHelper.Outcome.timedOut(
            QRLocationRequestHelper.timeoutFailureMessage
        )
        #expect(timedOutOutcome == .timedOut(QRLocationRequestHelper.timeoutFailureMessage))
    }
}

// MARK: - Suite 9: Round-2 Audit Seal Regressions

@Suite("Suite 9 — Round-2 Audit Seal Regressions")
struct QRHardeningSuite9Round2AuditSealTests {
    @Test("Company-only vCard round-trip preserves empty first and last name")
    func companyOnlyVCardRoundTripPreservesEmptyName() {
        let contact = QRContactPayload(organization: "Acme Corp")
        let wire = QRCodeViewModel.encodeVCardPayload(contact)

        let parsed = QRCodeService.parseRawPayload(wire)
        guard case .contact(let decoded) = parsed else {
            Issue.record("Expected .contact payload for company-only vCard, got \(parsed)")
            return
        }

        #expect(decoded.firstName == "")
        #expect(decoded.lastName == "")
        #expect(decoded.organization == "Acme Corp")
    }

    @Test("Nickname-only vCard round-trip preserves empty first and last name")
    func nicknameOnlyVCardRoundTripPreservesEmptyName() {
        let contact = QRContactPayload(nickname: "Omar")
        let wire = QRCodeViewModel.encodeVCardPayload(contact)

        let parsed = QRCodeService.parseRawPayload(wire)
        guard case .contact(let decoded) = parsed else {
            Issue.record("Expected .contact payload for nickname-only vCard, got \(parsed)")
            return
        }

        #expect(decoded.firstName == "")
        #expect(decoded.lastName == "")
        #expect(decoded.organization == "")
        #expect(decoded.nickname == "Omar")
    }

    @Test("Person vCard with FN and no N still splits first and last name alongside ORG")
    func personVCardWithFNOnlyStillSplitsName() {
        let raw = [
            "BEGIN:VCARD",
            "VERSION:3.0",
            "FN:Ada Lovelace",
            "ORG:Analytical Engines",
            "END:VCARD"
        ].joined(separator: "\r\n")

        let parsed = QRCodeService.parseRawPayload(raw)
        guard case .contact(let decoded) = parsed else {
            Issue.record("Expected .contact payload for person vCard, got \(parsed)")
            return
        }

        #expect(decoded.firstName == "Ada")
        #expect(decoded.lastName == "Lovelace")
        #expect(decoded.organization == "Analytical Engines")
    }

    @Test("POSIX minute formatting emits ASCII zero-padded digits and QRLocationRequestHelper.cancel resets in-flight state")
    @MainActor
    func posixMinuteFormattingAndLocationHelperCancel() {
        let formatted = String(format: "%02d", locale: Locale(identifier: "en_US_POSIX"), 5)
        #expect(formatted == "05")
        #expect(formatted.allSatisfy(\.isASCII) == true)

        let helper = QRLocationRequestHelper()
        #expect(!helper.isRequestInFlight)
        helper.cancel()
        #expect(!helper.isRequestInFlight)
    }
}


// MARK: - Suite 10: v0.3.4 Deep Audit Regressions

@Suite("Suite 10 — v0.3.4 Deep Audit Regressions")
struct QRHardeningSuite10DeepAuditV034Tests {
    @Test("Cross-mode Undo/Redo isolates center symbol and caption style between .urlText and .wifi")
    @MainActor
    func crossModeUndoIsolatesCenterSymbolAndCaptionStyle() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-cross-mode-symbol")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        // Configure .wifi with its own center symbol and caption first
        viewModel.selectedType = .wifi
        viewModel.centerMarkType = .symbol
        viewModel.centerSymbolPreset = .wifi
        viewModel.captionText = "Guest Wi-Fi"
        viewModel.captionPosition = .top

        // Switch to .urlText and perform an undoable style mutation
        viewModel.selectedType = .urlText
        viewModel.performUndoableStyleMutation(actionName: "Style URL") {
            viewModel.centerMarkType = .symbol
            viewModel.centerSymbolPreset = .star
            viewModel.captionPosition = .bottom
        }
        #expect(viewModel.centerMarkConfig(for: .urlText).type == .symbol)
        #expect(viewModel.centerMarkConfig(for: .urlText).symbolPreset == .star)

        // Switch back to .wifi and invoke undoStyle()
        viewModel.selectedType = .wifi
        viewModel.undoStyle()

        // .wifi MUST remain completely untouched while .urlText reverts
        #expect(viewModel.centerMarkConfig(for: .wifi).type == .symbol)
        #expect(viewModel.centerMarkConfig(for: .wifi).symbolPreset == .wifi)
        #expect(viewModel.captionConfig(for: .wifi).text == "Guest Wi-Fi")
        #expect(viewModel.captionConfig(for: .wifi).position == .top)
        #expect(viewModel.centerMarkConfig(for: .urlText).type == .none)

        // Redo restores .urlText without polluting .wifi
        viewModel.redoStyle()
        #expect(viewModel.centerMarkConfig(for: .urlText).type == .symbol)
        #expect(viewModel.centerMarkConfig(for: .urlText).symbolPreset == .star)
        #expect(viewModel.centerMarkConfig(for: .wifi).symbolPreset == .wifi)
        #expect(viewModel.captionConfig(for: .wifi).text == "Guest Wi-Fi")
    }

    @Test("Cross-mode Undo/Redo isolates custom logo images across modes")
    @MainActor
    func crossModeUndoIsolatesCustomLogoImage() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-cross-mode-logo")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let urlLogo = try QRHardeningTestHelpers.makeOpaqueLogoNSImage(r: 0.9, g: 0.2, b: 0.1)
        let wifiLogo = try QRHardeningTestHelpers.makeOpaqueLogoNSImage(r: 0.1, g: 0.5, b: 0.9)

        viewModel.selectedType = .wifi
        viewModel.logo = wifiLogo

        viewModel.selectedType = .urlText
        viewModel.performUndoableStyleMutation(actionName: "Add URL Logo") {
            viewModel.logo = urlLogo
        }
        #expect(viewModel.activeCenterImage(for: .urlText) === urlLogo)

        // Switch to .wifi and undo — .wifi logo must stay intact while .urlText logo reverts
        viewModel.selectedType = .wifi
        viewModel.undoStyle()

        #expect(viewModel.activeCenterImage(for: .wifi) === wifiLogo)
        #expect(viewModel.activeCenterImage(for: .urlText) == nil)
        #expect(viewModel.centerMarkConfig(for: .urlText).type == .none)

        viewModel.redoStyle()
        #expect(viewModel.activeCenterImage(for: .urlText) === urlLogo)
        #expect(viewModel.activeCenterImage(for: .wifi) === wifiLogo)
    }

    @Test("Cross-mode Quick Caption Undo isolates .social caption from .urlText caption")
    @MainActor
    func crossModeQuickCaptionUndoIsolatesSocialFromURLText() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-cross-mode-caption")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .urlText
        viewModel.captionText = "My Site"

        viewModel.selectedType = .social
        viewModel.socialPlatform = .github
        viewModel.socialHandle = "pocketkit"
        viewModel.captionText = "Before Social"
        viewModel.applySocialQuickCaption()
        #expect(viewModel.captionConfig(for: .social).text == "@pocketkit")

        // Switch to .urlText and undo
        viewModel.selectedType = .urlText
        viewModel.undoStyle()

        #expect(viewModel.captionConfig(for: .urlText).text == "My Site")
        #expect(viewModel.captionConfig(for: .social).text == "Before Social")

        // Redo restores .social without touching .urlText
        viewModel.redoStyle()
        #expect(viewModel.captionConfig(for: .urlText).text == "My Site")
        #expect(viewModel.captionConfig(for: .social).text == "@pocketkit")
    }

    @Test("Cross-mode slider transaction Undo isolates centerScale to originating mode")
    @MainActor
    func crossModeSliderTransactionUndoIsolatesTargetMode() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-cross-mode-slider")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .wifi
        viewModel.centerScale = 0.28

        viewModel.selectedType = .urlText
        viewModel.centerScale = 0.20
        viewModel.beginStyleTransaction(actionName: "Resize Mark")
        viewModel.centerScale = 0.26
        viewModel.endStyleTransaction()

        viewModel.selectedType = .wifi
        viewModel.undoStyle()

        #expect(abs(viewModel.centerMarkConfig(for: .wifi).scale - 0.26) < 1e-6)
        #expect(abs(viewModel.centerMarkConfig(for: .urlText).scale - 0.20) < 1e-6)
    }

    @Test("QRBatchParser CSV respects custom maxPayloadUTF8Bytes and preserves default 2,953 formatting")
    func batchParserCSVRespectsCustomByteCapacity() throws {
        let payload1500 = String(repeating: "A", count: 1500)
        let csv = "payload,filename\n\(payload1500),row-1500\nhttps://apple.com,apple"

        let highECResult = QRBatchParser.parse(csv, maxPayloadUTF8Bytes: 1250)
        #expect(highECResult.items.count == 1)
        #expect(highECResult.items.first?.sanitizedFilename == "apple")
        #expect(highECResult.skippedRows.count == 1)
        let skippedReason = try #require(highECResult.skippedRows.first?.reason)
        #expect(skippedReason.contains("1,250 UTF-8 bytes"))

        // Default limit (2,953) accepts 1,500 bytes and rejects >2,953 with "2,953 UTF-8 bytes"
        let defaultResult = QRBatchParser.parse(csv)
        #expect(defaultResult.items.count == 2)
        #expect(defaultResult.skippedRows.isEmpty)

        let payload3000 = String(repeating: "B", count: 3000)
        let overMaxResult = QRBatchParser.parse("payload,filename\n\(payload3000),too-big")
        #expect(overMaxResult.items.isEmpty)
        let overMaxReason = try #require(overMaxResult.skippedRows.first?.reason)
        #expect(overMaxReason.contains("2,953 UTF-8 bytes"))
    }

    @Test("QRBatchParser line-by-line respects custom maxPayloadUTF8Bytes")
    func batchParserLineByLineRespectsCustomByteCapacity() throws {
        let payload1500 = String(repeating: "Z", count: 1500)
        let raw = "\(payload1500)\nhttps://pocketkit.app"

        let result = QRBatchParser.parse(raw, maxPayloadUTF8Bytes: 1250)
        #expect(result.items.count == 1)
        #expect(result.skippedRows.count == 1)
        let reason = try #require(result.skippedRows.first?.reason)
        #expect(reason.contains("1,250 UTF-8 bytes"))
    }

    @Test("activeBatchByteCapacity reflects .medium (2200), .quartile (1650), .high (1250), and logo lock (1250)")
    @MainActor
    func activeBatchByteCapacityTracksCorrectionLevelAndLogoLock() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-batch-cap")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.centerMarkType = .none
        viewModel.correctionLevel = .medium
        #expect(viewModel.activeBatchByteCapacity == 2200)

        viewModel.correctionLevel = .quartile
        #expect(viewModel.activeBatchByteCapacity == 1650)

        viewModel.correctionLevel = .high
        #expect(viewModel.activeBatchByteCapacity == 1250)

        viewModel.correctionLevel = .low
        #expect(viewModel.activeBatchByteCapacity == 2200)

        // Enabling a center mark with auto-boost locks EC to .high (1250)
        viewModel.autoBoostErrorCorrectionForCenterMark = true
        viewModel.centerMarkType = .symbol
        #expect(viewModel.isErrorCorrectionLocked == true)
        #expect(viewModel.activeBatchByteCapacity == 1250)
    }

    @Test("refreshBatchParseResult re-validates batchRawInput against updated Studio error correction")
    @MainActor
    func refreshBatchParseResultRevalidatesAgainstStudioCapacity() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-batch-refresh")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.centerMarkType = .none
        viewModel.correctionLevel = .low
        viewModel.batchRawInput = String(repeating: "X", count: 1500)
        #expect(viewModel.batchParseResult.items.count == 1)
        #expect(viewModel.batchParseResult.skippedRows.isEmpty)

        viewModel.correctionLevel = .high
        viewModel.refreshBatchParseResult()

        #expect(viewModel.batchParseResult.items.isEmpty)
        #expect(viewModel.batchParseResult.skippedRows.count == 1)
        let reason = try #require(viewModel.batchParseResult.skippedRows.first?.reason)
        #expect(reason.contains("1,250 UTF-8 bytes"))
    }

    @Test("QRBatchExporter enforces active EC byte capacity per item")
    func batchExporterSkipsOversizedRowForHighEC() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-batch-export-cap")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oversizedItem = QRBatchItem(
            rowNumber: 1,
            payload: String(repeating: "Q", count: 1500),
            sanitizedFilename: "oversized",
            caption: nil
        )
        var snapshot = QRDesignSnapshot.default
        snapshot.correctionLevel = .high

        let report = await QRBatchExporter.export(
            items: [oversizedItem],
            format: .png,
            outputFolderURL: tempDir,
            designSnapshot: snapshot
        )

        #expect(report.succeededCount == 0)
        #expect(report.skippedRows.count == 1)
        let reason = try #require(report.skippedRows.first?.reason)
        #expect(reason.contains("1,250 UTF-8 bytes"))
    }

    @Test("renderSavedQRThumbnailAsync returns non-nil NSImage for saved item with custom caption color and SF Symbol")
    @MainActor
    func renderSavedQRThumbnailAsyncRendersCustomCaptionAndSymbol() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-async-thumb")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let folder = try #require(viewModel.createFolder(name: "AsyncThumb"))
        viewModel.selectedType = .urlText
        viewModel.inputText = "https://pocketkit.app/async-thumb"
        viewModel.centerMarkType = .symbol
        viewModel.centerSymbolPreset = .star
        viewModel.captionText = "Scan Async"
        viewModel.useCustomCaptionColor = true
        viewModel.captionColor = Color(red: 0.2, green: 0.4, blue: 0.8)

        let savedItem = try #require(viewModel.saveCurrentQR(toFolder: folder.id, customTitle: "Async"))
        let thumbnail = try #require(await viewModel.renderSavedQRThumbnailAsync(for: savedItem))

        #expect(thumbnail.size.width > 0)
        #expect(thumbnail.size.height > thumbnail.size.width)
    }

    @Test("Setting outputDimension triggers QR regeneration via didSet only when value changes")
    @MainActor
    func outputDimensionDidSetTriggersRegeneration() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-output-dim")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.inputText = "https://pocketkit.app/dimension"
        let beforeCounter = viewModel.generationCounter

        viewModel.outputDimension = 2048
        #expect(viewModel.generationCounter == beforeCounter + 1)

        // Assigning the same dimension must not schedule a duplicate render
        viewModel.outputDimension = 2048
        #expect(viewModel.generationCounter == beforeCounter + 1)
    }

    @Test("shareableQRPNG.exportFilename matches Wi-Fi template slug ('PocketKit-WiFi.png')")
    @MainActor
    func shareableQRPNGExportFilenameMatchesWiFiSlug() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-share-wifi")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .wifi
        viewModel.wifiSSID = "PocketNet"
        await viewModel.generationTask?.value

        let shareable = try #require(viewModel.shareableQRPNG)
        #expect(shareable.exportFilename == "PocketKit-WiFi.png")
    }

    @Test("shareableQRPNG.exportFilename tracks Email and Social platform slugs")
    @MainActor
    func shareableQRPNGExportFilenameTracksEmailAndSocialSlugs() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v034-share-slugs")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .email
        viewModel.emailTo = "team@pocketkit.app"
        await viewModel.generationTask?.value
        let emailShare = try #require(viewModel.shareableQRPNG)
        #expect(emailShare.exportFilename == "PocketKit-Email.png")

        viewModel.selectedType = .social
        viewModel.socialPlatform = .github
        viewModel.socialHandle = "pocketkit"
        await viewModel.generationTask?.value
        let socialShare = try #require(viewModel.shareableQRPNG)
        #expect(socialShare.exportFilename == "PocketKit-GitHub.png")
    }
}
// MARK: - Suite 11: v0.3.5 Complete Audit Regressions

@Suite("Suite 11 — v0.3.5 Complete Audit Regressions")
struct QRHardeningSuite11CompleteAuditV035Tests {

    // MARK: - Batch Parsing & Mode Override

    @Test("Auto mode keeps plain comma text as Line-by-Line without splitting payload")
    func batchAutoModeKeepsCommaPlainTextLineByLine() throws {
        let result = QRBatchParser.parse("Hello, world", mode: .auto)
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.skippedRows.isEmpty)
        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == "Hello, world")
    }

    @Test("Auto mode keeps geo: URI with comma coordinates as Line-by-Line")
    func batchAutoModeKeepsGeoURILineByLine() throws {
        let result = QRBatchParser.parse("geo:23.8103,90.4125", mode: .auto)
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.skippedRows.isEmpty)
        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == "geo:23.8103,90.4125")
    }

    @Test("Auto mode keeps multi-comma postal address as Line-by-Line")
    func batchAutoModeKeepsCommaAddressLineByLine() throws {
        let input = "123 Main St, Dhaka, Bangladesh"
        let result = QRBatchParser.parse(input, mode: .auto)
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.skippedRows.isEmpty)
        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == input)
    }

    @Test("Auto mode keeps URL containing comma query parameter as Line-by-Line")
    func batchAutoModeKeepsCommaQueryURLLineByLine() throws {
        let input = "https://example.com/?tags=a,b"
        let result = QRBatchParser.parse(input, mode: .auto)
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.skippedRows.isEmpty)
        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == input)
    }

    @Test("Auto mode parses website,filename,caption CSV headers cleanly")
    func batchAutoModeParsesWebsiteFilenameCaptionCSV() throws {
        let csv = "website,filename,caption\nhttps://a.com,alpha,Visit"
        let result = QRBatchParser.parse(csv, mode: .auto)
        #expect(result.detectedFormatDescription.contains("CSV"))
        #expect(result.skippedRows.isEmpty)
        let item = try #require(result.items.first)
        #expect(result.items.count == 1)
        #expect(item.payload == "https://a.com")
        #expect(item.sanitizedFilename == "alpha")
        #expect(item.caption == "Visit")
    }

    @Test("Auto mode parses site,name CSV headers cleanly")
    func batchAutoModeParsesSiteNameCSV() throws {
        let csv = "site,name\nhttps://a.com,a"
        let result = QRBatchParser.parse(csv, mode: .auto)
        #expect(result.detectedFormatDescription.contains("CSV"))
        let item = try #require(result.items.first)
        #expect(result.items.count == 1)
        #expect(item.payload == "https://a.com")
        #expect(item.sanitizedFilename == "a")
    }

    @Test("Auto mode parses uri,id CSV headers cleanly")
    func batchAutoModeParsesUriIdCSV() throws {
        let csv = "uri,id\nhttps://a.com,1"
        let result = QRBatchParser.parse(csv, mode: .auto)
        #expect(result.detectedFormatDescription.contains("CSV"))
        let item = try #require(result.items.first)
        #expect(result.items.count == 1)
        #expect(item.payload == "https://a.com")
        #expect(item.sanitizedFilename == "1")
    }

    @Test("Auto mode parses value,slug CSV headers cleanly")
    func batchAutoModeParsesValueSlugCSV() throws {
        let csv = "value,slug\nHello,hi"
        let result = QRBatchParser.parse(csv, mode: .auto)
        #expect(result.detectedFormatDescription.contains("CSV"))
        let item = try #require(result.items.first)
        #expect(result.items.count == 1)
        #expect(item.payload == "Hello")
        #expect(item.sanitizedFilename == "hi")
    }

    @Test("Explicit .lineByLine mode forces valid CSV input to remain Line-by-Line")
    func batchModeLineByLineForcesValidCSVToLineByLine() throws {
        let csv = "payload,filename\nhttps://a.com,alpha"
        let result = QRBatchParser.parse(csv, mode: .lineByLine)
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.items.count == 2)
        #expect(result.items[0].payload == "payload,filename")
        #expect(result.items[1].payload == "https://a.com,alpha")
    }

    @Test("Explicit .csv mode forces unquoted comma text into CSV parsing")
    func batchModeCSVForcesUnquotedCommaTextIntoCSV() throws {
        let result = QRBatchParser.parse("Hello, world", mode: .csv)
        #expect(result.detectedFormatDescription.contains("CSV"))
        let item = try #require(result.items.first)
        #expect(result.items.count == 1)
        #expect(item.payload == "Hello")
        #expect(item.sanitizedFilename == "world")
    }

    // MARK: - Non-Overwriting Batch Export

    @Test("uniqueExportFilename appends -2 when primary filename already exists")
    func uniqueExportFilenameAppendsSuffixOnExistingCollision() {
        var existing: Set<String> = ["alpha.png"]
        let resolved = QRBatchExporter.uniqueExportFilename(
            baseName: "alpha",
            fileExtension: "png",
            existingLowercasedFilenames: &existing
        )
        #expect(resolved == "alpha-2.png")
        #expect(existing.contains("alpha-2.png"))
    }

    @Test("uniqueExportFilename avoids collisions case-insensitively across APFS/HFS+")
    func uniqueExportFilenameDetectsCollisionsCaseInsensitively() {
        var existing: Set<String> = [
            "alpha.png",
            "ALPHA-2.png".lowercased()
        ]
        let resolved = QRBatchExporter.uniqueExportFilename(
            baseName: "Alpha",
            fileExtension: "png",
            existingLowercasedFilenames: &existing
        )
        #expect(resolved == "Alpha-3.png")
        #expect(existing.contains("alpha-3.png"))
    }

    @Test("uniqueExportFilename records each allocated name to prevent sequential overwrites")
    func uniqueExportFilenameHandlesSequentialDuplicates() {
        var existing: Set<String> = []
        let first = QRBatchExporter.uniqueExportFilename(
            baseName: "beta",
            fileExtension: "svg",
            existingLowercasedFilenames: &existing
        )
        let second = QRBatchExporter.uniqueExportFilename(
            baseName: "BETA",
            fileExtension: "svg",
            existingLowercasedFilenames: &existing
        )
        #expect(first == "beta.svg")
        #expect(second == "BETA-2.svg")
    }

    @Test("QRBatchExporter writes website-2.png and leaves existing website.png bytes untouched")
    func batchExporterPreservesExistingFileAndWritesSuffixedCopy() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-batch-no-overwrite")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let existingURL = tempDir.appendingPathComponent("website.png", isDirectory: false)
        let sentinelBytes = Data("EXISTING-USER-FILE-DO-NOT-OVERWRITE".utf8)
        try sentinelBytes.write(to: existingURL, options: .atomic)

        let item = QRBatchItem(
            rowNumber: 1,
            payload: "https://pocketkit.app/v035-non-overwrite",
            sanitizedFilename: "website",
            caption: nil
        )
        let report = await QRBatchExporter.export(
            items: [item],
            format: .png,
            outputFolderURL: tempDir,
            designSnapshot: .default
        )

        #expect(report.succeededCount == 1)
        #expect(report.skippedRows.isEmpty)

        // Original file bytes MUST be completely untouched
        let untouchedBytes = try Data(contentsOf: existingURL)
        #expect(untouchedBytes == sentinelBytes)

        // Newly exported file MUST be written alongside as website-2.png with valid PNG signature
        let newURL = tempDir.appendingPathComponent("website-2.png", isDirectory: false)
        #expect(FileManager.default.fileExists(atPath: newURL.path))
        let newPNGBytes = try Data(contentsOf: newURL)
        #expect(Array(newPNGBytes.prefix(4)) == [0x89, 0x50, 0x4E, 0x47])
    }

    // MARK: - Social Query/Fragment, Event Missing-SUMMARY, SVG Font Fallback & Multi-QR Decode

    @Test("Social parser keeps GitHub URL with query string as .urlOrText intact")
    func socialParserPreservesGitHubQueryURLAsURLOrText() {
        let raw = "https://github.com/octocat?tab=repositories"
        let parsed = QRCodeService.parseRawPayload(raw)
        guard case .urlOrText(let decoded) = parsed else {
            Issue.record("Expected .urlOrText for query URL, got \(parsed)")
            return
        }
        #expect(decoded == raw)
    }

    @Test("Social parser keeps YouTube handle URL with query string as .urlOrText intact")
    func socialParserPreservesYouTubeQueryURLAsURLOrText() {
        let raw = "https://www.youtube.com/@pocketkit?sub_confirmation=1"
        let parsed = QRCodeService.parseRawPayload(raw)
        guard case .urlOrText(let decoded) = parsed else {
            Issue.record("Expected .urlOrText for YouTube query URL, got \(parsed)")
            return
        }
        #expect(decoded == raw)
    }

    @Test("Social parser keeps GitHub URL with fragment as .urlOrText intact")
    func socialParserPreservesGitHubFragmentURLAsURLOrText() {
        let raw = "https://github.com/octocat#sponsors"
        let parsed = QRCodeService.parseRawPayload(raw)
        guard case .urlOrText(let decoded) = parsed else {
            Issue.record("Expected .urlOrText for fragment URL, got \(parsed)")
            return
        }
        #expect(decoded == raw)
    }

    @Test("Social parser still recognizes clean GitHub profile URL as .social(.github, octocat)")
    func socialParserStillParsesCleanGitHubProfile() {
        let parsed = QRCodeService.parseRawPayload("https://github.com/octocat")
        guard case .social(let social) = parsed else {
            Issue.record("Expected .social(.github, octocat), got \(parsed)")
            return
        }
        #expect(social.platform == .github)
        #expect(social.handle == "octocat")
    }

    @Test("Event parser imports VEVENT without SUMMARY as Untitled Event and encodes valid iCal")
    func eventParserMissingSummaryFallsBackToUntitledEvent() {
        let rawICal = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "BEGIN:VEVENT",
            "DTSTART:20261225T100000Z",
            "DTEND:20261225T110000Z",
            "END:VEVENT",
            "END:VCALENDAR"
        ].joined(separator: "\r\n")

        let parsed = QRCodeService.parseRawPayload(rawICal)
        guard case .event(let event) = parsed else {
            Issue.record("Expected .event payload for VEVENT without SUMMARY, got \(parsed)")
            return
        }

        #expect(event.title == "Untitled Event")
        let encoded = QRCodeService.encodeEventPayload(event)
        #expect(!encoded.isEmpty)
        #expect(encoded.contains("BEGIN:VEVENT"))
        #expect(encoded.contains("SUMMARY:Untitled Event"))
    }

    @Test("All 4 QRCaptionFontStyle cases emit cross-platform fallback font families in SVG")
    @MainActor
    func svgCaptionFontStylesIncludeCrossPlatformFallbacks() throws {
        let cases: [(QRCaptionFontStyle, [String])] = [
            (.sfPro, ["Segoe UI", "Roboto"]),
            (.sfRounded, ["Segoe UI", "Roboto"]),
            (.sfMono, ["Consolas"]),
            (.newYork, ["Times New Roman"])
        ]

        for (fontStyle, expectedAnyTokens) in cases {
            let style = QRHardeningTestHelpers.makeStyle(
                captionText: "Scan Me",
                captionFontStyle: fontStyle
            )
            let generated = QRCodeService.shared.generate(
                payload: "https://pocketkit.app/svg-fonts",
                correctionLevel: .medium,
                foregroundColor: .black,
                backgroundColor: .white,
                dimension: 512,
                margin: 2,
                style: style
            )
            let svg = try #require(generated.svgString)
            let hasFallback = expectedAnyTokens.contains { svg.contains($0) }
            #expect(hasFallback == true, "Expected \(fontStyle) SVG font-family to include cross-platform fallback")
        }
    }

    @Test("QRCodeService.decodeQRResult returns totalDetectedCount == 1 and exact payload for single QR PNG")
    @MainActor
    func decodeQRResultReturnsSingleCountAndExactPayload() throws {
        let payload = "https://pocketkit.app/v035-decode-result"
        let generated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            style: .default
        )
        let pngData = try #require(generated.data)
        let decoded = try #require(QRCodeService.decodeQRResult(from: pngData))

        #expect(decoded.totalDetectedCount == 1)
        #expect(decoded.payload == payload)
    }

    // MARK: - Corrupt Backup Logo-Pruning Protection

    @Test("Quarantined corrupt qr-folders.json protects shared HistoryLogos PNGs from pruning")
    @MainActor
    func folderStoreQuarantineProtectsSharedLogosFromPruning() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-corrupt-folder-prune")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        // Save a logo QR into a folder so the PNG lives in HistoryLogos/
        let folder = try #require(viewModel.createFolder(name: "Brand"))
        let logo = try QRHardeningTestHelpers.makeOpaqueLogoNSImage(r: 0.2, g: 0.5, b: 0.9)
        viewModel.selectedType = .urlText
        viewModel.inputText = "https://pocketkit.app/folder-logo"
        viewModel.logo = logo
        let savedItem = try #require(viewModel.saveCurrentQR(toFolder: folder.id, customTitle: "Brand QR"))
        let assetID = try #require(savedItem.entry.designSnapshot.centerMark.logoAssetID)
        let logoURL = try #require(viewModel.historyStore.logoFileURL(for: assetID))
        #expect(FileManager.default.fileExists(atPath: logoURL.path))

        // Corrupt qr-folders.json on disk, then reload a fresh ViewModel (quarantining the corrupt file)
        try Data("{corrupt-folders-json:::".utf8).write(to: viewModel.folderStore.fileURL, options: .atomic)
        let (reloadedVM, _) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)

        #expect(reloadedVM.folders.isEmpty)
        #expect(reloadedVM.folderStore.hasQuarantinedCorruptBackups() == true)

        // Saving a brand-new logo-free history entry triggers pruneUnusedHistoryLogos(...)
        reloadedVM.selectedType = .urlText
        reloadedVM.inputText = "https://pocketkit.app/new-history-entry"
        reloadedVM.recordCurrentQRInHistory(force: true)

        // The folder's logo PNG MUST remain on disk while a corrupt backup is quarantined
        #expect(FileManager.default.fileExists(atPath: logoURL.path))
    }

    @Test("Quarantined corrupt history.json protects shared HistoryLogos PNGs from pruning")
    @MainActor
    func historyStoreQuarantineProtectsSharedLogosFromPruning() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-corrupt-history-prune")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        // Record a history entry with a custom logo
        let logo = try QRHardeningTestHelpers.makeOpaqueLogoNSImage(r: 0.8, g: 0.3, b: 0.2)
        viewModel.selectedType = .urlText
        viewModel.inputText = "https://pocketkit.app/history-logo"
        viewModel.logo = logo
        viewModel.recordCurrentQRInHistory(force: true)

        let historyEntry = try #require(viewModel.historyEntries.first)
        let assetID = try #require(historyEntry.designSnapshot.centerMark.logoAssetID)
        let logoURL = try #require(viewModel.historyStore.logoFileURL(for: assetID))
        #expect(FileManager.default.fileExists(atPath: logoURL.path))

        // Corrupt history.json on disk, then reload a fresh ViewModel (quarantining history.json)
        try Data("not-valid-json{{{".utf8).write(to: viewModel.historyStore.historyFileURL, options: .atomic)
        let (reloadedVM, _) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)

        #expect(reloadedVM.historyEntries.isEmpty)
        #expect(reloadedVM.historyStore.hasQuarantinedCorruptBackups() == true)

        // Saving a new logo-free folder item triggers pruneUnusedHistoryLogos(...)
        let folder = try #require(reloadedVM.createFolder(name: "Fresh"))
        reloadedVM.selectedType = .urlText
        reloadedVM.inputText = "https://pocketkit.app/no-logo"
        _ = reloadedVM.saveCurrentQR(toFolder: folder.id, customTitle: "No Logo")

        // The history entry's logo PNG MUST remain on disk while a corrupt backup is quarantined
        #expect(FileManager.default.fileExists(atPath: logoURL.path))
    }

    @Test("clearAllHistory preserves HistoryLogos PNGs when a quarantined corrupt folder backup exists")
    @MainActor
    func clearAllHistoryPreservesLogosWhenFolderBackupQuarantined() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-corrupt-clear-history")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let folder = try #require(viewModel.createFolder(name: "Saved"))
        let logo = try QRHardeningTestHelpers.makeOpaqueLogoNSImage(r: 0.1, g: 0.7, b: 0.4)
        viewModel.inputText = "https://pocketkit.app/protected-logo"
        viewModel.logo = logo
        let savedItem = try #require(viewModel.saveCurrentQR(toFolder: folder.id, customTitle: "Protected"))
        let assetID = try #require(savedItem.entry.designSnapshot.centerMark.logoAssetID)
        let logoURL = try #require(viewModel.historyStore.logoFileURL(for: assetID))

        try Data("<<<corrupt>>>".utf8).write(to: viewModel.folderStore.fileURL, options: .atomic)
        let (reloadedVM, _) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        #expect(reloadedVM.folderStore.hasQuarantinedCorruptBackups() == true)

        reloadedVM.clearAllHistory()
        #expect(FileManager.default.fileExists(atPath: logoURL.path))
    }

    // MARK: - Wi-Fi Redaction, Open Wi-Fi Messages, Copy PNG Guard & Quiet Zone Default

    @Test("QRHistoryEntry.isWiFiPasswordRedacted is false for None, nopass, and empty encryption")
    func wifiRedactionFlagIsFalseForOpenNetworks() {
        let openNone = QRHistoryEntry(
            payload: .wifi(ssid: "CafeGuest", encryption: "None", isHidden: false)
        )
        let openWire = QRHistoryEntry(
            payload: .wifi(ssid: "CafeGuest", encryption: "nopass", isHidden: false)
        )
        let openEmpty = QRHistoryEntry(
            payload: .wifi(ssid: "CafeGuest", encryption: "", isHidden: false)
        )

        #expect(openNone.isWiFiPasswordRedacted == false)
        #expect(openWire.isWiFiPasswordRedacted == false)
        #expect(openEmpty.isWiFiPasswordRedacted == false)
    }

    @Test("QRHistoryEntry.isWiFiPasswordRedacted is true for WPA, WPA2, WPA3, SAE, WEP, and EAP")
    func wifiRedactionFlagIsTrueForPasswordProtectedNetworks() {
        let protectedTokens = [
            "WPA/WPA2",
            "WPA",
            "WPA3",
            "SAE",
            "WEP",
            "WPA2-Enterprise (EAP)"
        ]
        let allRedacted = protectedTokens.allSatisfy { token in
            let entry = QRHistoryEntry(
                payload: .wifi(ssid: "OfficeNet", encryption: token, isHidden: false)
            )
            return entry.isWiFiPasswordRedacted
        }
        #expect(allRedacted == true)
    }

    @Test("restoreHistoryEntry on Open Wi-Fi posts clean restore message without password warning")
    @MainActor
    func restoreHistoryEntryOpenWiFiDoesNotPostPasswordWarning() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-restore-open-wifi")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let openEntry = QRHistoryEntry(
            payload: .wifi(ssid: "LobbyFree", encryption: "None", isHidden: false)
        )
        viewModel.restoreHistoryEntry(openEntry)

        let feedback = try #require(viewModel.latestFeedback?.message)
        #expect(feedback == "Restored Wi-Fi QR from History")
        #expect(!feedback.contains("re-enter"))
    }

    @Test("restoreHistoryEntry posts exact redaction warnings for WPA/WPA2 and WPA2-Enterprise (EAP)")
    @MainActor
    func restoreHistoryEntryProtectedAndEAPWiFiPostExactWarnings() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-restore-wpa-eap")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let wpaEntry = QRHistoryEntry(
            payload: .wifi(ssid: "HomeWiFi", encryption: "WPA/WPA2", isHidden: false)
        )
        viewModel.restoreHistoryEntry(wpaEntry)
        #expect(viewModel.latestFeedback?.message == "Restored Wi-Fi QR — re-enter password for privacy")

        let eapEntry = QRHistoryEntry(
            payload: .wifi(
                ssid: "CorpWiFi",
                encryption: "WPA2-Enterprise (EAP)",
                isHidden: false,
                eapMethod: "PEAP",
                eapPhase2Method: "MSCHAPV2"
            )
        )
        viewModel.restoreHistoryEntry(eapEntry)
        #expect(viewModel.latestFeedback?.message == "Restored Wi-Fi QR — re-enter credentials for privacy")
    }

    @Test("openSavedQR posts clean title message for Open Wi-Fi and exact warnings for WPA/EAP")
    @MainActor
    func openSavedQROpenAndProtectedWiFiPostExactMessages() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-open-saved-wifi")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let openItem = QRSavedQRItem(
            title: "Lobby Guest",
            entry: QRHistoryEntry(
                payload: .wifi(ssid: "LobbyGuest", encryption: "None", isHidden: false)
            )
        )
        viewModel.openSavedQR(openItem)
        let openMessage = try #require(viewModel.latestFeedback?.message)
        #expect(openMessage == "Opened \"Lobby Guest\"")
        #expect(!openMessage.contains("re-enter"))

        let wpaItem = QRSavedQRItem(
            title: "Home Wi-Fi",
            entry: QRHistoryEntry(
                payload: .wifi(ssid: "Home", encryption: "WPA/WPA2", isHidden: false)
            )
        )
        viewModel.openSavedQR(wpaItem)
        #expect(viewModel.latestFeedback?.message == "Opened Wi-Fi QR — re-enter password for privacy")

        let eapItem = QRSavedQRItem(
            title: "Enterprise Wi-Fi",
            entry: QRHistoryEntry(
                payload: .wifi(ssid: "Corp", encryption: "WPA2-Enterprise (EAP)", isHidden: false)
            )
        )
        viewModel.openSavedQR(eapItem)
        #expect(viewModel.latestFeedback?.message == "Opened Wi-Fi QR — re-enter credentials for privacy")
    }

    @Test("copySavedQRPNG returns false for WPA2, WPA3, and EAP password-redacted saved items")
    @MainActor
    func copySavedQRPNGBlocksPasswordRedactedWiFiItems() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-copy-redacted-block")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let wpa2Item = QRSavedQRItem(
            title: "WPA2 Net",
            entry: QRHistoryEntry(payload: .wifi(ssid: "WPA2Net", encryption: "WPA/WPA2", isHidden: false))
        )
        let wpa3Item = QRSavedQRItem(
            title: "WPA3 Net",
            entry: QRHistoryEntry(payload: .wifi(ssid: "WPA3Net", encryption: "WPA3", isHidden: false))
        )
        let eapItem = QRSavedQRItem(
            title: "EAP Net",
            entry: QRHistoryEntry(payload: .wifi(ssid: "EAPNet", encryption: "WPA2-Enterprise (EAP)", isHidden: false))
        )

        #expect(viewModel.copySavedQRPNG(wpa2Item) == false)
        #expect(viewModel.copySavedQRPNG(wpa3Item) == false)
        #expect(viewModel.copySavedQRPNG(eapItem) == false)
    }

    @Test("copySavedQRPNG returns true for Open Wi-Fi (None) and URL saved items")
    @MainActor
    func copySavedQRPNGSucceedsForOpenWiFiAndURLItems() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-copy-open-url")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let openWiFiItem = QRSavedQRItem(
            title: "Open Cafe",
            entry: QRHistoryEntry(payload: .wifi(ssid: "OpenCafe", encryption: "None", isHidden: false))
        )
        let urlItem = QRSavedQRItem(
            title: "PocketKit Home",
            entry: QRHistoryEntry(payload: .urlOrText(content: "https://pocketkit.app"))
        )

        #expect(viewModel.copySavedQRPNG(openWiFiItem) == true)
        #expect(viewModel.copySavedQRPNG(urlItem) == true)
    }

    @Test("Fresh QRCodeViewModel defaults to Quiet Zone 2.0 and has nil batchStyleScanabilityWarning")
    @MainActor
    func freshViewModelUsesQuietZoneDefaultTwoAndNoScanabilityWarning() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-default-margin-2")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        #expect(QRDesignSnapshot.defaultMargin == 2.0)
        #expect(viewModel.margin == 2.0)
        #expect(viewModel.captureDesignSnapshot().margin == 2.0)
        #expect(viewModel.batchStyleScanabilityWarning == nil)
    }

    @Test("batchStyleScanabilityWarning flags failed scan, low contrast, inverted colors, and margin < 2")
    @MainActor
    func batchStyleScanabilityWarningFlagsAllUnscannableStyles() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-batch-warning")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        // 1. Default crisp black-on-white with margin 2 -> nil
        #expect(viewModel.batchStyleScanabilityWarning == nil)

        // 2. Margin < 2 -> quiet zone warning
        viewModel.margin = 0
        let marginWarning = try #require(viewModel.batchStyleScanabilityWarning)
        #expect(marginWarning.contains("Quiet zone"))
        viewModel.margin = 2

        // 3. Inverted colors (white on black) -> light-on-dark warning
        viewModel.foregroundColor = .white
        viewModel.backgroundColor = .black
        let invertedWarning = try #require(viewModel.batchStyleScanabilityWarning)
        #expect(invertedWarning.contains("Light-on-dark"))

        // 4. Low contrast (light gray on white) -> contrast ratio warning
        viewModel.foregroundColor = Color(.sRGB, red: 0.78, green: 0.78, blue: 0.78, opacity: 1.0)
        viewModel.backgroundColor = .white
        let contrastWarning = try #require(viewModel.batchStyleScanabilityWarning)
        #expect(contrastWarning.contains("Low foreground/background contrast"))

        // 5. Failed scan verification takes top priority
        viewModel.foregroundColor = .black
        viewModel.backgroundColor = .white
        viewModel.scanVerificationState = .failed
        let scanWarning = try #require(viewModel.batchStyleScanabilityWarning)
        #expect(scanWarning.contains("failed scan verification"))
    }

    @Test("QRWiFiSecurityType.requiresPassword is false only for Open (.none) networks")
    func wifiSecurityTypeRequiresPasswordReflectsOpenVsProtected() {
        #expect(QRWiFiSecurityType.none.requiresPassword == false)
        #expect(QRWiFiSecurityType.wpa.requiresPassword == true)
        #expect(QRWiFiSecurityType.wpa3.requiresPassword == true)
        #expect(QRWiFiSecurityType.wep.requiresPassword == true)
        #expect(QRWiFiSecurityType.wpa2EAP.requiresPassword == true)
    }

    // MARK: - History Caption Undo, Location Focus Nonce & Stale Batch Report Reset

    @Test("Restoring a history entry makes both design snapshot and captionText undoable via undoStyle")
    @MainActor
    func restoreHistoryEntryCaptionTextIsUndoable() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-history-caption-undo")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .urlText
        viewModel.inputText = "https://pocketkit.app/before"
        viewModel.captionText = "Original Caption"
        viewModel.moduleStyle = .sharp

        let restoredEntry = QRHistoryEntry(
            payload: .urlOrText(content: "https://pocketkit.app/after"),
            captionText: "Restored Caption",
            designSnapshot: QRDesignSnapshot(moduleStyle: .dots, margin: 4.0)
        )
        viewModel.restoreHistoryEntry(restoredEntry)

        #expect(viewModel.captionText == "Restored Caption")
        #expect(viewModel.moduleStyle == .dots)
        #expect(viewModel.margin == 4.0)
        #expect(viewModel.canUndoStyle == true)

        // Pressing Undo must revert BOTH the visual style and the previous captionText
        viewModel.undoStyle()
        #expect(viewModel.captionText == "Original Caption")
        #expect(viewModel.moduleStyle == .sharp)
        #expect(viewModel.margin == 2.0)

        // Pressing Redo must re-apply BOTH the restored captionText and visual style
        viewModel.redoStyle()
        #expect(viewModel.captionText == "Restored Caption")
        #expect(viewModel.moduleStyle == .dots)
        #expect(viewModel.margin == 4.0)
    }

    @Test("Restoring a .location history entry increments locationMapFocusNonce")
    @MainActor
    func restoreLocationHistoryEntryIncrementsLocationMapFocusNonce() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-loc-history-nonce")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let initialNonce = viewModel.locationMapFocusNonce
        let locationEntry = QRHistoryEntry(
            payload: .location(
                QRLocationPayload(
                    latitude: "23.8103",
                    longitude: "90.4125",
                    label: "Dhaka Office",
                    format: .googleMaps
                )
            )
        )
        viewModel.restoreHistoryEntry(locationEntry)

        #expect(viewModel.selectedType == .location)
        #expect(viewModel.locationMapFocusNonce == initialNonce + 1)
    }

    @Test("Opening a saved .location QR item increments locationMapFocusNonce")
    @MainActor
    func openSavedLocationQRIncrementsLocationMapFocusNonce() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-loc-saved-nonce")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let initialNonce = viewModel.locationMapFocusNonce
        let savedLocation = QRSavedQRItem(
            title: "Headquarters",
            entry: QRHistoryEntry(
                payload: .location(
                    QRLocationPayload(
                        latitude: "37.3346",
                        longitude: "-122.0090",
                        label: "Apple Park",
                        format: .appleMaps
                    )
                )
            )
        )
        viewModel.openSavedQR(savedLocation)

        #expect(viewModel.selectedType == .location)
        #expect(viewModel.locationMapFocusNonce == initialNonce + 1)
    }

    @Test("Changing batchExportFormat, batchUsePerRowCaption, or batchInputMode clears stale batchReport when idle")
    @MainActor
    func changingBatchExportFormatCaptionToggleOrInputModeClearsStaleBatchReport() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-batch-report-reset")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let sampleReport = QRBatchReport(
            outputFolderURL: tempDir,
            totalAttempted: 2,
            succeededCount: 2,
            skippedRows: [],
            wasCancelled: false
        )

        // 1. Changing batchExportFormat clears stale report
        viewModel.batchReport = sampleReport
        viewModel.batchExportFormat = .svg
        #expect(viewModel.batchReport == nil)

        // 2. Changing batchUsePerRowCaption clears stale report
        viewModel.batchReport = sampleReport
        viewModel.batchUsePerRowCaption = false
        #expect(viewModel.batchReport == nil)

        // 3. Changing batchInputMode clears stale report
        viewModel.batchReport = sampleReport
        viewModel.batchInputMode = .csv
        #expect(viewModel.batchReport == nil)
    }

    @Test("Changing batchInputMode immediately reparses active batchRawInput on ViewModel")
    @MainActor
    func changingBatchInputModeReparsesActiveBatchRawInput() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v035-batch-mode-reparse")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.batchRawInput = "Hello, world"
        #expect(viewModel.batchInputMode == .auto)
        #expect(viewModel.batchParseResult.detectedFormatDescription == "Line-by-Line")
        #expect(viewModel.batchParseResult.items.first?.payload == "Hello, world")

        viewModel.batchInputMode = .csv
        #expect(viewModel.batchParseResult.detectedFormatDescription.contains("CSV"))
        #expect(viewModel.batchParseResult.items.first?.payload == "Hello")
        #expect(viewModel.batchParseResult.items.first?.sanitizedFilename == "world")

        viewModel.batchInputMode = .lineByLine
        #expect(viewModel.batchParseResult.detectedFormatDescription == "Line-by-Line")
        #expect(viewModel.batchParseResult.items.first?.payload == "Hello, world")
    }
}

// MARK: - Suite 12 — v0.3.6 Final Seal Regressions

@Suite("Suite 12 — v0.3.6 Final Seal Regressions")
struct QRCodeStudioFinalSealV036Tests {

    @Test("Batch auto-mode keeps unquoted mailto: multi-recipient lists in Line-by-Line mode")
    func mailtoMultiRecipientStaysLineByLine() {
        let result = QRBatchParser.parse("mailto:a@b.com,c@d.com")
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == "mailto:a@b.com,c@d.com")
    }

    @Test("Batch auto-mode handles case-insensitive MAILTO: multi-recipient while keeping mailto CSV filenames")
    func mailtoCaseInsensitiveAndCSVFilenameParity() {
        let multiRecipient = QRBatchParser.parse("MAILTO:alice@example.com,bob@example.com")
        #expect(multiRecipient.detectedFormatDescription == "Line-by-Line")
        #expect(multiRecipient.items.count == 1)
        #expect(multiRecipient.items.first?.payload == "MAILTO:alice@example.com,bob@example.com")

        let csvWithFilename = QRBatchParser.parse("mailto:alice@example.com,invoice_01")
        #expect(csvWithFilename.detectedFormatDescription.contains("CSV"))
        #expect(csvWithFilename.items.count == 1)
        #expect(csvWithFilename.items.first?.payload == "mailto:alice@example.com")
        #expect(csvWithFilename.items.first?.sanitizedFilename == "invoice_01")
    }

    @Test("Batch auto-mode keeps multi-row 3-comma query URLs in Line-by-Line mode")
    func multiRowThreeCommaQueryURLsStayLineByLine() {
        let input = "https://site.com/?tags=a,b,c\nhttps://site.com/?tags=d,e,f"
        let result = QRBatchParser.parse(input)
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.items.count == 2)
        #expect(result.items[0].payload == "https://site.com/?tags=a,b,c")
        #expect(result.items[1].payload == "https://site.com/?tags=d,e,f")
    }

    @Test("Batch auto-mode keeps single-row multi-comma query URL in Line-by-Line mode")
    func singleRowMultiCommaQueryURLStaysLineByLine() {
        let input = "https://site.com/search?a=1,b=2,c=3"
        let result = QRBatchParser.parse(input)
        #expect(result.detectedFormatDescription == "Line-by-Line")
        #expect(result.items.count == 1)
        #expect(result.items.first?.payload == input)
    }

    @Test("copySavedQRPNG returns false when payload exceeds QR Version 40 capacity (no fallback image)")
    @MainActor
    func copySavedQRPNGReturnsFalseOnOversizedPayload() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v036-copy-sync-overflow")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let oversizedItem = QRSavedQRItem(
            title: "Oversized Payload",
            entry: QRHistoryEntry(
                payload: .urlOrText(content: String(repeating: "A", count: 5000))
            )
        )

        #expect(viewModel.copySavedQRPNG(oversizedItem) == false)
    }

    @Test("copySavedQRPNGAsync returns false when payload exceeds QR Version 40 capacity (no fallback image)")
    @MainActor
    func copySavedQRPNGAsyncReturnsFalseOnOversizedPayload() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v036-copy-async-overflow")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let oversizedItem = QRSavedQRItem(
            title: "Oversized Async Payload",
            entry: QRHistoryEntry(
                payload: .urlOrText(content: String(repeating: "B", count: 5000))
            )
        )

        let copied = await viewModel.copySavedQRPNGAsync(oversizedItem)
        #expect(copied == false)
    }

    @Test("copySavedQRPNGAsync returns true for valid saved URL item and copies PNG data")
    @MainActor
    func copySavedQRPNGAsyncReturnsTrueForValidSavedURLItem() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v036-copy-async-valid")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let validItem = QRSavedQRItem(
            title: "Apple",
            entry: QRHistoryEntry(
                payload: .urlOrText(content: "https://apple.com")
            )
        )

        let copied = await viewModel.copySavedQRPNGAsync(validItem)
        #expect(copied == true)
        let pngBytes = NSPasteboard.general.data(forType: .png)
        #expect(pngBytes != nil)
        #expect((pngBytes?.count ?? 0) > 100)
    }

    @Test("copySavedQRPNGAsync returns false for password-redacted Wi-Fi saved items")
    @MainActor
    func copySavedQRPNGAsyncReturnsFalseForRedactedWiFiItem() async throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v036-copy-async-wifi")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let redactedWiFiItem = QRSavedQRItem(
            title: "Office Wi-Fi",
            entry: QRHistoryEntry(
                payload: .wifi(ssid: "OfficeNet", encryption: "WPA", isHidden: false)
            )
        )
        #expect(redactedWiFiItem.entry.isWiFiPasswordRedacted == true)

        let copied = await viewModel.copySavedQRPNGAsync(redactedWiFiItem)
        #expect(copied == false)
    }

    @Test("Applying custom preset with missing logo file falls back to .none while preserving backingShape/scale and posting error")
    @MainActor
    func applyingCustomPresetWithMissingLogoFallsBackGracefully() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v036-missing-preset-logo")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        var snapshot = QRDesignSnapshot.default
        snapshot.centerMark = QRCenterMarkStyleSnapshot(
            type: .image,
            backingShape: .circle,
            scale: 0.24,
            autoBoostErrorCorrection: false,
            logoAssetID: "non-existent-logo-asset-id"
        )
        let preset = QRStylePreset(
            name: "Brand Circle",
            includesCenterMark: true,
            snapshot: snapshot
        )

        viewModel.applyCustomPreset(preset)

        #expect(viewModel.centerMarkType == .none)
        #expect(viewModel.centerBackingShape == .circle)
        #expect(abs(viewModel.centerScale - 0.24) < 1e-9)
        #expect(viewModel.latestFeedback?.isError == true)
        #expect(viewModel.latestFeedback?.message.contains("logo file missing") == true)
    }

    @Test("Semi-transparent background with circle center backing renders cleanly across PNG, SVG (no backing circle), and Vector PDF")
    @MainActor
    func semiTransparentBackgroundWithCircleBackingRendersAcrossPNGSVGAndPDF() throws {
        let semiTransparentBG = Color(red: 1.0, green: 1.0, blue: 1.0, opacity: 0.5)
        var style = QRStyleOptions.default
        style.centerBackingShape = .circle
        style.centerScale = 0.22
        style.centerSymbolName = "star.fill"

        let generated = QRCodeService.shared.generate(
            payload: "https://apple.com",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: semiTransparentBG,
            dimension: 512,
            margin: 2,
            logo: nil,
            style: style,
            autoBoostErrorCorrection: true
        )

        #expect(generated.image != nil)
        #expect(generated.data != nil)

        let svg = try #require(generated.svgString)
        #expect(svg.contains("<svg"))
        #expect(!svg.contains("<circle"))

        let pdfData = QRCodeService.shared.generatePDF(
            payload: "https://apple.com",
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: semiTransparentBG,
            pageDimension: 512,
            margin: 2,
            logo: nil,
            style: style,
            autoBoostErrorCorrection: true,
            colorSpace: .sRGB
        )
        let pdfBytes = try #require(pdfData)
        #expect(pdfBytes.starts(with: Data("%PDF-".utf8)))
    }

    @Test("History and folder saves preserve backingShape/scale/autoBoost and warn when custom logo fails to persist")
    @MainActor
    func historyAndFolderSavePreserveCenterMarkStyleWhenLogoPersistenceFails() throws {
        let tempDir = try QRHardeningTestHelpers.makeTemporaryDirectory(label: "v036-logo-persist-fail")
        let suite = "com.pocketkit.tests.\(UUID().uuidString)"
        let (viewModel, defaults) = QRHardeningTestHelpers.makeIsolatedViewModel(in: tempDir, suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        viewModel.selectedType = .urlText
        viewModel.inputText = "https://pocketkit.app"
        viewModel.centerMarkType = .image
        viewModel.centerBackingShape = .circle
        viewModel.centerScale = 0.23
        viewModel.autoBoostErrorCorrectionForCenterMark = false
        // Zero-sized NSImage has no bitmap representation so PNG encoding fails deterministically
        viewModel.logoImage = NSImage()

        viewModel.recordCurrentQRInHistory(force: true)
        let historyEntry = try #require(viewModel.historyEntries.first)
        #expect(historyEntry.designSnapshot.centerMark.type == .none)
        #expect(historyEntry.designSnapshot.centerMark.logoAssetID == nil)
        #expect(historyEntry.designSnapshot.centerMark.backingShape == .circle)
        #expect(abs(historyEntry.designSnapshot.centerMark.scale - 0.23) < 1e-9)
        #expect(historyEntry.designSnapshot.centerMark.autoBoostErrorCorrection == false)

        let folder = try #require(viewModel.createFolder(name: "Audit"))
        let savedItem = try #require(viewModel.saveCurrentQR(toFolder: folder.id, customTitle: "Broken Logo Item"))
        #expect(savedItem.entry.designSnapshot.centerMark.type == .none)
        #expect(savedItem.entry.designSnapshot.centerMark.logoAssetID == nil)
        #expect(savedItem.entry.designSnapshot.centerMark.backingShape == .circle)
        #expect(abs(savedItem.entry.designSnapshot.centerMark.scale - 0.23) < 1e-9)
        #expect(savedItem.entry.designSnapshot.centerMark.autoBoostErrorCorrection == false)
        #expect(viewModel.latestFeedback?.isError == true)
        #expect(viewModel.latestFeedback?.message == "Saved to Audit (custom logo couldn't be saved)")
    }
}
