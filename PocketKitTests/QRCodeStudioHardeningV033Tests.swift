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
