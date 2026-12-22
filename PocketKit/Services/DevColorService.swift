import Foundation

// MARK: - Models

struct DevRGBAColor: Equatable, Hashable, Codable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    nonisolated init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = Self.clampUnit(red)
        self.green = Self.clampUnit(green)
        self.blue = Self.clampUnit(blue)
        self.alpha = Self.clampUnit(alpha)
    }

    nonisolated init(redByte: Int, greenByte: Int, blueByte: Int, alpha: Double = 1.0) {
        self.red = Double(Self.clampByte(redByte)) / 255.0
        self.green = Double(Self.clampByte(greenByte)) / 255.0
        self.blue = Double(Self.clampByte(blueByte)) / 255.0
        self.alpha = Self.clampUnit(alpha)
    }

    nonisolated var redByte: Int { Int((red * 255.0).rounded()) }
    nonisolated var greenByte: Int { Int((green * 255.0).rounded()) }
    nonisolated var blueByte: Int { Int((blue * 255.0).rounded()) }
    nonisolated var alphaByte: Int { Int((alpha * 255.0).rounded()) }

    nonisolated static let black = DevRGBAColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
    nonisolated static let white = DevRGBAColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    nonisolated static let clear = DevRGBAColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)

    private nonisolated static func clampUnit(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }

    private nonisolated static func clampByte(_ value: Int) -> Int {
        min(max(value, 0), 255)
    }
}

struct DevHSLColor: Equatable, Sendable {
    let hue: Double
    let saturation: Double
    let lightness: Double
    let alpha: Double

    nonisolated init(hue: Double, saturation: Double, lightness: Double, alpha: Double = 1.0) {
        self.hue = Self.normalizeHue(hue)
        self.saturation = Self.clampPercent(saturation)
        self.lightness = Self.clampPercent(lightness)
        self.alpha = Self.clampUnit(alpha)
    }

    private nonisolated static func normalizeHue(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        var h = value.truncatingRemainder(dividingBy: 360.0)
        if h < 0 { h += 360.0 }
        if h >= 360.0 || h == 0.0 { return 0.0 }
        return h
    }

    private nonisolated static func clampPercent(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 100.0)
    }

    private nonisolated static func clampUnit(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }
}

struct DevHSBColor: Equatable, Sendable {
    let hue: Double
    let saturation: Double
    let brightness: Double
    let alpha: Double

    nonisolated init(hue: Double, saturation: Double, brightness: Double, alpha: Double = 1.0) {
        self.hue = Self.normalizeHue(hue)
        self.saturation = Self.clampPercent(saturation)
        self.brightness = Self.clampPercent(brightness)
        self.alpha = Self.clampUnit(alpha)
    }

    private nonisolated static func normalizeHue(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        var h = value.truncatingRemainder(dividingBy: 360.0)
        if h < 0 { h += 360.0 }
        if h >= 360.0 || h == 0.0 { return 0.0 }
        return h
    }

    private nonisolated static func clampPercent(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 100.0)
    }

    private nonisolated static func clampUnit(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }
}

struct ColorCodeSnippets: Equatable, Sendable {
    let hex: String
    let hexWithAlpha: String
    let cssRGB: String
    let cssHSL: String
    let swiftUIColor: String
    let nsColor: String

    nonisolated init(
        hex: String,
        hexWithAlpha: String,
        cssRGB: String,
        cssHSL: String,
        swiftUIColor: String,
        nsColor: String
    ) {
        self.hex = hex
        self.hexWithAlpha = hexWithAlpha
        self.cssRGB = cssRGB
        self.cssHSL = cssHSL
        self.swiftUIColor = swiftUIColor
        self.nsColor = nsColor
    }
}

struct WCAGContrastResult: Equatable, Sendable {
    let foreground: DevRGBAColor
    let background: DevRGBAColor
    let effectiveForeground: DevRGBAColor
    let foregroundLuminance: Double
    let backgroundLuminance: Double
    let ratio: Double
    let formattedRatio: String
    let passesAANormal: Bool
    let passesAALarge: Bool
    let passesAAANormal: Bool
    let passesAAALarge: Bool
    let passesUIComponents: Bool
    let ratingLabel: String

    nonisolated init(
        foreground: DevRGBAColor,
        background: DevRGBAColor,
        effectiveForeground: DevRGBAColor,
        foregroundLuminance: Double,
        backgroundLuminance: Double,
        ratio: Double,
        formattedRatio: String,
        passesAANormal: Bool,
        passesAALarge: Bool,
        passesAAANormal: Bool,
        passesAAALarge: Bool,
        passesUIComponents: Bool,
        ratingLabel: String
    ) {
        self.foreground = foreground
        self.background = background
        self.effectiveForeground = effectiveForeground
        self.foregroundLuminance = foregroundLuminance
        self.backgroundLuminance = backgroundLuminance
        self.ratio = ratio
        self.formattedRatio = formattedRatio
        self.passesAANormal = passesAANormal
        self.passesAALarge = passesAALarge
        self.passesAAANormal = passesAAANormal
        self.passesAAALarge = passesAAALarge
        self.passesUIComponents = passesUIComponents
        self.ratingLabel = ratingLabel
    }
}

struct ColorPaletteSwatch: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let hex: String
    let color: DevRGBAColor
    let contrastOnWhite: Double
    let contrastOnBlack: Double

    nonisolated init(
        id: String,
        label: String,
        hex: String,
        color: DevRGBAColor,
        contrastOnWhite: Double,
        contrastOnBlack: Double
    ) {
        self.id = id
        self.label = label
        self.hex = hex
        self.color = color
        self.contrastOnWhite = contrastOnWhite
        self.contrastOnBlack = contrastOnBlack
    }
}

enum DevColorError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case invalidFormat(String)
    case outOfRange(String)

    nonisolated var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Color input is empty."
        case .invalidFormat(let message):
            return message
        case .outOfRange(let message):
            return message
        }
    }
}

// MARK: - Service

final class DevColorService: Sendable {
    nonisolated static let shared = DevColorService()

    private nonisolated static let posixLocale = Locale(identifier: "en_US_POSIX")

    private nonisolated static let namedColors: [String: DevRGBAColor] = [
        "black": DevRGBAColor(redByte: 0, greenByte: 0, blueByte: 0),
        "white": DevRGBAColor(redByte: 255, greenByte: 255, blueByte: 255),
        "red": DevRGBAColor(redByte: 255, greenByte: 0, blueByte: 0),
        "green": DevRGBAColor(redByte: 0, greenByte: 128, blueByte: 0),
        "blue": DevRGBAColor(redByte: 0, greenByte: 0, blueByte: 255),
        "yellow": DevRGBAColor(redByte: 255, greenByte: 255, blueByte: 0),
        "cyan": DevRGBAColor(redByte: 0, greenByte: 255, blueByte: 255),
        "magenta": DevRGBAColor(redByte: 255, greenByte: 0, blueByte: 255),
        "orange": DevRGBAColor(redByte: 255, greenByte: 165, blueByte: 0),
        "purple": DevRGBAColor(redByte: 128, greenByte: 0, blueByte: 128),
        "pink": DevRGBAColor(redByte: 255, greenByte: 192, blueByte: 203),
        "gray": DevRGBAColor(redByte: 128, greenByte: 128, blueByte: 128),
        "grey": DevRGBAColor(redByte: 128, greenByte: 128, blueByte: 128),
        "silver": DevRGBAColor(redByte: 192, greenByte: 192, blueByte: 192),
        "maroon": DevRGBAColor(redByte: 128, greenByte: 0, blueByte: 0),
        "navy": DevRGBAColor(redByte: 0, greenByte: 0, blueByte: 128),
        "teal": DevRGBAColor(redByte: 0, greenByte: 128, blueByte: 128),
        "olive": DevRGBAColor(redByte: 128, greenByte: 128, blueByte: 0),
        "lime": DevRGBAColor(redByte: 0, greenByte: 255, blueByte: 0),
        "aqua": DevRGBAColor(redByte: 0, greenByte: 255, blueByte: 255),
        "fuchsia": DevRGBAColor(redByte: 255, greenByte: 0, blueByte: 255),
        "indigo": DevRGBAColor(redByte: 75, greenByte: 0, blueByte: 130),
        "coral": DevRGBAColor(redByte: 255, greenByte: 127, blueByte: 80),
        "gold": DevRGBAColor(redByte: 255, greenByte: 215, blueByte: 0),
        "transparent": DevRGBAColor.clear
    ]

    nonisolated init() {}

    nonisolated func parse(_ input: String) throws -> DevRGBAColor {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DevColorError.emptyInput
        }

        let lower = trimmed.lowercased()

        if let named = Self.namedColors[lower] {
            return named
        }

        if let openParen = lower.firstIndex(of: "(") {
            guard lower.hasSuffix(")") else {
                throw DevColorError.invalidFormat("Missing closing ')' in '\(input)'.")
            }
            let functionName = String(lower[..<openParen]).trimmingCharacters(in: .whitespaces)
            let argsStart = lower.index(after: openParen)
            let argsEnd = lower.index(before: lower.endIndex)
            let argsBody = String(lower[argsStart..<argsEnd])
            return try parseFunctionalColor(name: functionName, body: argsBody, originalInput: input)
        }

        return try parseHexColor(trimmed)
    }

    nonisolated func toHSL(_ color: DevRGBAColor) -> DevHSLColor {
        let r = color.red
        let g = color.green
        let b = color.blue
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC

        let lightness = (maxC + minC) / 2.0
        let saturation: Double
        let hue: Double

        if delta == 0.0 {
            hue = 0.0
            saturation = 0.0
        } else {
            let denom = 1.0 - abs(2.0 * lightness - 1.0)
            saturation = denom == 0.0 ? 0.0 : delta / denom
            hue = Self.computeHueDegrees(r: r, g: g, b: b, maxC: maxC, delta: delta)
        }

        return DevHSLColor(
            hue: hue,
            saturation: saturation * 100.0,
            lightness: lightness * 100.0,
            alpha: color.alpha
        )
    }

    nonisolated func fromHSL(_ hsl: DevHSLColor) -> DevRGBAColor {
        let h = hsl.hue
        let s = hsl.saturation / 100.0
        let l = hsl.lightness / 100.0

        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c / 2.0

        let (r1, g1, b1) = Self.rgbSectorComponents(hue: h, chroma: c, secondary: x)
        return DevRGBAColor(red: r1 + m, green: g1 + m, blue: b1 + m, alpha: hsl.alpha)
    }

    nonisolated func toHSB(_ color: DevRGBAColor) -> DevHSBColor {
        let r = color.red
        let g = color.green
        let b = color.blue
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC

        let brightness = maxC
        let saturation = maxC == 0.0 ? 0.0 : delta / maxC
        let hue = delta == 0.0 ? 0.0 : Self.computeHueDegrees(r: r, g: g, b: b, maxC: maxC, delta: delta)

        return DevHSBColor(
            hue: hue,
            saturation: saturation * 100.0,
            brightness: brightness * 100.0,
            alpha: color.alpha
        )
    }

    nonisolated func fromHSB(_ hsb: DevHSBColor) -> DevRGBAColor {
        let h = hsb.hue
        let s = hsb.saturation / 100.0
        let v = hsb.brightness / 100.0

        let c = v * s
        let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = v - c

        let (r1, g1, b1) = Self.rgbSectorComponents(hue: h, chroma: c, secondary: x)
        return DevRGBAColor(red: r1 + m, green: g1 + m, blue: b1 + m, alpha: hsb.alpha)
    }

    nonisolated func snippets(for color: DevRGBAColor, uppercaseHex: Bool = true) -> ColorCodeSnippets {
        let rByte = color.redByte
        let gByte = color.greenByte
        let bByte = color.blueByte
        let aByte = color.alphaByte
        let isOpaque = aByte == 255

        let byteFormat = uppercaseHex ? "%02X" : "%02x"
        let rHex = String(format: byteFormat, locale: Self.posixLocale, rByte)
        let gHex = String(format: byteFormat, locale: Self.posixLocale, gByte)
        let bHex = String(format: byteFormat, locale: Self.posixLocale, bByte)
        let aHex = String(format: byteFormat, locale: Self.posixLocale, aByte)

        let hexWithAlpha = "#\(rHex)\(gHex)\(bHex)\(aHex)"
        let hex = isOpaque ? "#\(rHex)\(gHex)\(bHex)" : hexWithAlpha

        let alphaShort = Self.formatCompactAlpha(color.alpha)
        let cssRGB = isOpaque
            ? "rgb(\(rByte), \(gByte), \(bByte))"
            : "rgba(\(rByte), \(gByte), \(bByte), \(alphaShort))"

        let hsl = toHSL(color)
        let hInt = Int(hsl.hue.rounded()) % 360
        let sInt = Int(hsl.saturation.rounded())
        let lInt = Int(hsl.lightness.rounded())
        let cssHSL = isOpaque
            ? "hsl(\(hInt), \(sInt)%, \(lInt)%)"
            : "hsla(\(hInt), \(sInt)%, \(lInt)%, \(alphaShort))"

        let rFixed = String(format: "%.3f", locale: Self.posixLocale, color.red)
        let gFixed = String(format: "%.3f", locale: Self.posixLocale, color.green)
        let bFixed = String(format: "%.3f", locale: Self.posixLocale, color.blue)
        let aFixed = String(format: "%.3f", locale: Self.posixLocale, color.alpha)

        let swiftUIColor = isOpaque
            ? "Color(red: \(rFixed), green: \(gFixed), blue: \(bFixed))"
            : "Color(red: \(rFixed), green: \(gFixed), blue: \(bFixed), opacity: \(aFixed))"

        let nsColor = "NSColor(srgbRed: \(rFixed), green: \(gFixed), blue: \(bFixed), alpha: \(aFixed))"

        return ColorCodeSnippets(
            hex: hex,
            hexWithAlpha: hexWithAlpha,
            cssRGB: cssRGB,
            cssHSL: cssHSL,
            swiftUIColor: swiftUIColor,
            nsColor: nsColor
        )
    }

    nonisolated func composite(foreground: DevRGBAColor, over background: DevRGBAColor) -> DevRGBAColor {
        let fa = foreground.alpha
        let ba = background.alpha
        let outAlpha = fa + ba * (1.0 - fa)
        guard outAlpha > 0.0 else {
            return .clear
        }

        let invFa = 1.0 - fa
        let outR = (foreground.red * fa + background.red * ba * invFa) / outAlpha
        let outG = (foreground.green * fa + background.green * ba * invFa) / outAlpha
        let outB = (foreground.blue * fa + background.blue * ba * invFa) / outAlpha

        return DevRGBAColor(red: outR, green: outG, blue: outB, alpha: outAlpha)
    }

    nonisolated func relativeLuminance(of color: DevRGBAColor) -> Double {
        let r = Self.linearizeSRGB(color.red)
        let g = Self.linearizeSRGB(color.green)
        let b = Self.linearizeSRGB(color.blue)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    nonisolated func contrastRatio(
        foreground: DevRGBAColor,
        background: DevRGBAColor
    ) -> WCAGContrastResult {
        let effectiveForeground = foreground.alpha < 1.0
            ? composite(foreground: foreground, over: background)
            : foreground
        let fgLuminance = relativeLuminance(of: effectiveForeground)
        let bgLuminance = relativeLuminance(of: background)

        let lighter = max(fgLuminance, bgLuminance)
        let darker = min(fgLuminance, bgLuminance)
        let ratio = (lighter + 0.05) / (darker + 0.05)
        let formattedRatio = String(format: "%.2f:1", locale: Self.posixLocale, ratio)

        let passesAANormal = ratio >= 4.5
        let passesAALarge = ratio >= 3.0
        let passesAAANormal = ratio >= 7.0
        let passesAAALarge = ratio >= 4.5
        let passesUIComponents = ratio >= 3.0

        let ratingLabel: String
        if passesAAANormal {
            ratingLabel = "AAA"
        } else if passesAANormal {
            ratingLabel = "AA"
        } else if passesAALarge {
            ratingLabel = "AA Large"
        } else {
            ratingLabel = "Fail"
        }

        return WCAGContrastResult(
            foreground: foreground,
            background: background,
            effectiveForeground: effectiveForeground,
            foregroundLuminance: fgLuminance,
            backgroundLuminance: bgLuminance,
            ratio: ratio,
            formattedRatio: formattedRatio,
            passesAANormal: passesAANormal,
            passesAALarge: passesAALarge,
            passesAAANormal: passesAAANormal,
            passesAAALarge: passesAAALarge,
            passesUIComponents: passesUIComponents,
            ratingLabel: ratingLabel
        )
    }

    nonisolated func recommendedTextColor(on background: DevRGBAColor) -> DevRGBAColor {
        let blackContrast = contrastRatio(foreground: .black, background: background).ratio
        let whiteContrast = contrastRatio(foreground: .white, background: background).ratio
        return blackContrast >= whiteContrast ? .black : .white
    }

    nonisolated func mix(_ a: DevRGBAColor, with b: DevRGBAColor, ratio: Double) -> DevRGBAColor {
        let t = ratio.isFinite ? min(max(ratio, 0.0), 1.0) : 0.0
        let inv = 1.0 - t
        return DevRGBAColor(
            red: a.red * inv + b.red * t,
            green: a.green * inv + b.green * t,
            blue: a.blue * inv + b.blue * t,
            alpha: a.alpha * inv + b.alpha * t
        )
    }

    nonisolated func generateTintsAndShades(
        for color: DevRGBAColor,
        steps: Int = 5
    ) -> (tints: [ColorPaletteSwatch], shades: [ColorPaletteSwatch]) {
        guard steps > 0 else {
            return (tints: [], shades: [])
        }

        let tintTarget = DevRGBAColor(red: 1.0, green: 1.0, blue: 1.0, alpha: color.alpha)
        let shadeTarget = DevRGBAColor(red: 0.0, green: 0.0, blue: 0.0, alpha: color.alpha)

        var tints: [ColorPaletteSwatch] = []
        var shades: [ColorPaletteSwatch] = []
        tints.reserveCapacity(steps)
        shades.reserveCapacity(steps)

        for step in 1...steps {
            let ratio = Double(step) / Double(steps + 1)
            let percent = Int((ratio * 100.0).rounded())

            let tintColor = mix(color, with: tintTarget, ratio: ratio)
            tints.append(ColorPaletteSwatch(
                id: "tint-\(step)",
                label: "Tint \(percent)%",
                hex: snippets(for: tintColor).hex,
                color: tintColor,
                contrastOnWhite: contrastRatio(foreground: tintColor, background: .white).ratio,
                contrastOnBlack: contrastRatio(foreground: tintColor, background: .black).ratio
            ))

            let shadeColor = mix(color, with: shadeTarget, ratio: ratio)
            shades.append(ColorPaletteSwatch(
                id: "shade-\(step)",
                label: "Shade \(percent)%",
                hex: snippets(for: shadeColor).hex,
                color: shadeColor,
                contrastOnWhite: contrastRatio(foreground: shadeColor, background: .white).ratio,
                contrastOnBlack: contrastRatio(foreground: shadeColor, background: .black).ratio
            ))
        }

        return (tints: tints, shades: shades)
    }

    // MARK: - Private Parsing Helpers

    private nonisolated func parseHexColor(_ input: String) throws -> DevRGBAColor {
        let hex = input.hasPrefix("#") ? String(input.dropFirst()) : input
        let validLengths: Set<Int> = [3, 4, 6, 8]
        guard validLengths.contains(hex.count) else {
            throw DevColorError.invalidFormat("Unsupported color format: '\(input)'.")
        }

        let chars = Array(hex)
        for ch in chars where !ch.isHexDigit {
            throw DevColorError.invalidFormat("Invalid hex character '\(ch)' in '\(input)'.")
        }

        func hexByte(_ pair: String) throws -> Int {
            guard let value = Int(pair, radix: 16) else {
                throw DevColorError.invalidFormat("Invalid hex component '\(pair)' in '\(input)'.")
            }
            return value
        }

        switch chars.count {
        case 3:
            let r = try hexByte(String([chars[0], chars[0]]))
            let g = try hexByte(String([chars[1], chars[1]]))
            let b = try hexByte(String([chars[2], chars[2]]))
            return DevRGBAColor(redByte: r, greenByte: g, blueByte: b)

        case 4:
            let r = try hexByte(String([chars[0], chars[0]]))
            let g = try hexByte(String([chars[1], chars[1]]))
            let b = try hexByte(String([chars[2], chars[2]]))
            let a = try hexByte(String([chars[3], chars[3]]))
            return DevRGBAColor(redByte: r, greenByte: g, blueByte: b, alpha: Double(a) / 255.0)

        case 6:
            let r = try hexByte(String(chars[0...1]))
            let g = try hexByte(String(chars[2...3]))
            let b = try hexByte(String(chars[4...5]))
            return DevRGBAColor(redByte: r, greenByte: g, blueByte: b)

        case 8:
            let r = try hexByte(String(chars[0...1]))
            let g = try hexByte(String(chars[2...3]))
            let b = try hexByte(String(chars[4...5]))
            let a = try hexByte(String(chars[6...7]))
            return DevRGBAColor(redByte: r, greenByte: g, blueByte: b, alpha: Double(a) / 255.0)

        default:
            throw DevColorError.invalidFormat("Unsupported hex length in '\(input)'.")
        }
    }

    private nonisolated func parseFunctionalColor(
        name: String,
        body: String,
        originalInput: String
    ) throws -> DevRGBAColor {
        guard !body.contains("(") && !body.contains(")") else {
            throw DevColorError.invalidFormat("Malformed parentheses in '\(originalInput)'.")
        }

        let (channels, alphaToken) = try splitFunctionalArguments(body, originalInput: originalInput)

        switch name {
        case "rgb", "rgba":
            let r = try parseRGBChannel(channels[0], originalInput: originalInput)
            let g = try parseRGBChannel(channels[1], originalInput: originalInput)
            let b = try parseRGBChannel(channels[2], originalInput: originalInput)
            let alpha = try alphaToken.map { try parseAlphaChannel($0, originalInput: originalInput) } ?? 1.0
            return DevRGBAColor(red: r, green: g, blue: b, alpha: alpha)

        case "hsl", "hsla":
            let h = try parseHueDegrees(channels[0], originalInput: originalInput)
            let s = try parsePercentageChannel(channels[1], name: "Saturation", originalInput: originalInput)
            let l = try parsePercentageChannel(channels[2], name: "Lightness", originalInput: originalInput)
            let alpha = try alphaToken.map { try parseAlphaChannel($0, originalInput: originalInput) } ?? 1.0
            return fromHSL(DevHSLColor(hue: h, saturation: s, lightness: l, alpha: alpha))

        case "hsb", "hsba", "hsv", "hsva":
            let h = try parseHueDegrees(channels[0], originalInput: originalInput)
            let s = try parsePercentageChannel(channels[1], name: "Saturation", originalInput: originalInput)
            let b = try parsePercentageChannel(channels[2], name: "Brightness", originalInput: originalInput)
            let alpha = try alphaToken.map { try parseAlphaChannel($0, originalInput: originalInput) } ?? 1.0
            return fromHSB(DevHSBColor(hue: h, saturation: s, brightness: b, alpha: alpha))

        default:
            throw DevColorError.invalidFormat("Unsupported color function '\(name)' in '\(originalInput)'.")
        }
    }

    private nonisolated func splitFunctionalArguments(
        _ body: String,
        originalInput: String
    ) throws -> (channels: [String], alpha: String?) {
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else {
            throw DevColorError.invalidFormat("Missing arguments in '\(originalInput)'.")
        }

        let hasComma = trimmedBody.contains(",")
        let hasSlash = trimmedBody.contains("/")

        if hasComma && hasSlash {
            throw DevColorError.invalidFormat(
                "Cannot mix comma and slash separators in '\(originalInput)'."
            )
        }

        if hasComma {
            let parts = trimmedBody
                .split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

            guard parts.allSatisfy({ !$0.isEmpty }) else {
                throw DevColorError.invalidFormat("Empty argument in '\(originalInput)'.")
            }

            if parts.count == 3 {
                return (channels: parts, alpha: nil)
            } else if parts.count == 4 {
                return (channels: Array(parts[0...2]), alpha: parts[3])
            } else {
                throw DevColorError.invalidFormat(
                    "Expected 3 or 4 arguments in '\(originalInput)'."
                )
            }
        }

        if hasSlash {
            let slashParts = trimmedBody.split(separator: "/", omittingEmptySubsequences: false)
            guard slashParts.count == 2 else {
                throw DevColorError.invalidFormat("Invalid '/' separator in '\(originalInput)'.")
            }
            let colorTokens = slashParts[0]
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
            let alphaTokens = slashParts[1]
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)

            guard colorTokens.count == 3, alphaTokens.count == 1 else {
                throw DevColorError.invalidFormat(
                    "Expected 3 channels before '/' and 1 alpha value after '/' in '\(originalInput)'."
                )
            }
            return (channels: colorTokens, alpha: alphaTokens[0])
        }

        let tokens = trimmedBody
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)

        guard tokens.count == 3 else {
            throw DevColorError.invalidFormat("Expected 3 channel values in '\(originalInput)'.")
        }
        return (channels: tokens, alpha: nil)
    }

    private nonisolated func parseRGBChannel(_ token: String, originalInput: String) throws -> Double {
        if token.hasSuffix("%") {
            let numberPart = String(token.dropLast())
            guard let percent = Double(numberPart), percent.isFinite else {
                throw DevColorError.invalidFormat("Invalid RGB percentage '\(token)' in '\(originalInput)'.")
            }
            guard (0.0...100.0).contains(percent) else {
                throw DevColorError.outOfRange("RGB percentage '\(token)' must be within 0%...100%.")
            }
            return percent / 100.0
        }

        guard let value = Double(token), value.isFinite else {
            throw DevColorError.invalidFormat("Invalid RGB channel '\(token)' in '\(originalInput)'.")
        }
        guard (0.0...255.0).contains(value) else {
            throw DevColorError.outOfRange("RGB channel '\(token)' must be within 0...255.")
        }
        return value / 255.0
    }

    private nonisolated func parseAlphaChannel(_ token: String, originalInput: String) throws -> Double {
        if token.hasSuffix("%") {
            let numberPart = String(token.dropLast())
            guard let percent = Double(numberPart), percent.isFinite else {
                throw DevColorError.invalidFormat("Invalid alpha percentage '\(token)' in '\(originalInput)'.")
            }
            guard (0.0...100.0).contains(percent) else {
                throw DevColorError.outOfRange("Alpha percentage '\(token)' must be within 0%...100%.")
            }
            return percent / 100.0
        }

        guard let value = Double(token), value.isFinite else {
            throw DevColorError.invalidFormat("Invalid alpha value '\(token)' in '\(originalInput)'.")
        }
        guard (0.0...1.0).contains(value) else {
            throw DevColorError.outOfRange("Alpha value '\(token)' must be within 0...1.")
        }
        return value
    }

    private nonisolated func parseHueDegrees(_ token: String, originalInput: String) throws -> Double {
        let numberString: String
        let scale: Double

        if token.hasSuffix("deg") {
            numberString = String(token.dropLast(3))
            scale = 1.0
        } else if token.hasSuffix("grad") {
            numberString = String(token.dropLast(4))
            scale = 0.9
        } else if token.hasSuffix("rad") {
            numberString = String(token.dropLast(3))
            scale = 180.0 / .pi
        } else if token.hasSuffix("turn") {
            numberString = String(token.dropLast(4))
            scale = 360.0
        } else {
            numberString = token
            scale = 1.0
        }

        guard let raw = Double(numberString), raw.isFinite else {
            throw DevColorError.invalidFormat("Invalid hue '\(token)' in '\(originalInput)'.")
        }

        var degrees = (raw * scale).truncatingRemainder(dividingBy: 360.0)
        if degrees < 0 { degrees += 360.0 }
        return degrees == 360.0 ? 0.0 : degrees
    }

    private nonisolated func parsePercentageChannel(
        _ token: String,
        name: String,
        originalInput: String
    ) throws -> Double {
        let numberPart = token.hasSuffix("%") ? String(token.dropLast()) : token
        guard let value = Double(numberPart), value.isFinite else {
            throw DevColorError.invalidFormat("Invalid \(name.lowercased()) '\(token)' in '\(originalInput)'.")
        }
        guard (0.0...100.0).contains(value) else {
            throw DevColorError.outOfRange("\(name) '\(token)' must be within 0%...100%.")
        }
        return value
    }

    // MARK: - Private Color Math Helpers

    private nonisolated static func linearizeSRGB(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    private nonisolated static func computeHueDegrees(
        r: Double,
        g: Double,
        b: Double,
        maxC: Double,
        delta: Double
    ) -> Double {
        var hue: Double
        if maxC == r {
            hue = 60.0 * (((g - b) / delta).truncatingRemainder(dividingBy: 6.0))
        } else if maxC == g {
            hue = 60.0 * (((b - r) / delta) + 2.0)
        } else {
            hue = 60.0 * (((r - g) / delta) + 4.0)
        }
        if hue < 0 { hue += 360.0 }
        return hue == 360.0 ? 0.0 : hue
    }

    private nonisolated static func rgbSectorComponents(
        hue: Double,
        chroma: Double,
        secondary: Double
    ) -> (Double, Double, Double) {
        switch hue {
        case 0.0..<60.0:
            return (chroma, secondary, 0.0)
        case 60.0..<120.0:
            return (secondary, chroma, 0.0)
        case 120.0..<180.0:
            return (0.0, chroma, secondary)
        case 180.0..<240.0:
            return (0.0, secondary, chroma)
        case 240.0..<300.0:
            return (secondary, 0.0, chroma)
        default:
            return (chroma, 0.0, secondary)
        }
    }

    private nonisolated static func formatCompactAlpha(_ alpha: Double) -> String {
        var formatted = String(format: "%.3f", locale: posixLocale, alpha)
        while formatted.contains(".") && formatted.hasSuffix("0") {
            formatted.removeLast()
        }
        if formatted.hasSuffix(".") {
            formatted.removeLast()
        }
        return formatted
    }
}
