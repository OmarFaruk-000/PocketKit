//
//  QRStylePresetStore.swift
//  PocketKit
//

import Foundation
import AppKit

/// Offline disk persistence store for user-saved QR style presets and external
/// custom center logo PNG assets (`Application Support/PocketKit/QRPresets/`).
///
/// Preset JSON (`presets.json`) stores only lightweight metadata and `QRDesignSnapshot`
/// values; custom center logos are stored externally in `PresetLogos/<assetID>.png`
/// and never embedded as Base64 data inside JSON.
struct QRStylePresetStore: Sendable {
    nonisolated static let presetsFilename = "presets.json"
    nonisolated static let logosDirectoryName = "PresetLogos"

    nonisolated static var defaultBaseDirectoryURL: URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory

        return appSupport
            .appendingPathComponent("PocketKit", isDirectory: true)
            .appendingPathComponent("QRPresets", isDirectory: true)
    }

    let baseDirectoryURL: URL
    let presetsFileURL: URL
    let logosDirectoryURL: URL

    nonisolated init(baseDirectoryURL: URL = QRStylePresetStore.defaultBaseDirectoryURL) {
        self.baseDirectoryURL = baseDirectoryURL
        self.presetsFileURL = baseDirectoryURL.appendingPathComponent(
            Self.presetsFilename,
            isDirectory: false
        )
        self.logosDirectoryURL = baseDirectoryURL.appendingPathComponent(
            Self.logosDirectoryName,
            isDirectory: true
        )
    }

    // MARK: - Preset JSON Persistence

    /// Loads saved custom presets from `presets.json`.
    /// Returns an empty array cleanly if the file does not exist or contains corrupt data.
    /// Non-empty corrupt JSON is quarantined alongside the store before returning `[]`.
    nonisolated func loadPresets() -> [QRStylePreset] {
        guard FileManager.default.fileExists(atPath: presetsFileURL.path),
              let data = try? Data(contentsOf: presetsFileURL),
              !data.isEmpty else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([QRStylePreset].self, from: data)
        } catch {
            quarantineCorruptFileIfNeeded(at: presetsFileURL)
            return []
        }
    }

    /// Atomically persists custom presets to `presets.json` using ISO-8601 dates.
    nonisolated func savePresets(_ presets: [QRStylePreset]) throws {
        try ensureDirectoriesExist()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(presets)
        try data.write(to: presetsFileURL, options: .atomic)
    }

    // MARK: - External Logo PNG Asset Storage

    /// Encodes `image` cleanly as PNG data, writes it atomically to
    /// `PresetLogos/<assetID>.png`, and returns the generated UUID `assetID`.
    nonisolated func saveLogoImage(_ image: NSImage) -> String? {
        guard let pngData = Self.encodePNGData(from: image) else {
            return nil
        }

        do {
            try ensureDirectoriesExist()
            let assetID = UUID().uuidString
            guard let fileURL = logoFileURL(for: assetID) else {
                return nil
            }
            try pngData.write(to: fileURL, options: .atomic)
            return assetID
        } catch {
            return nil
        }
    }

    /// Safely resolves and loads `PresetLogos/<assetID>.png` as an `NSImage`.
    /// Rejects asset identifiers containing path separators or traversal sequences.
    nonisolated func loadLogoImage(assetID: String) -> NSImage? {
        guard let fileURL = logoFileURL(for: assetID),
              FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return NSImage(data: data)
    }

    /// Removes `PresetLogos/<assetID>.png` if present, ignoring missing-file errors.
    nonisolated func deleteLogoImage(assetID: String) {
        guard let fileURL = logoFileURL(for: assetID),
              FileManager.default.fileExists(atPath: fileURL.path) else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Resolves the validated on-disk PNG path for a given `assetID`, returning `nil`
    /// if the identifier is empty or contains path separators / traversal tokens.
    nonisolated func logoFileURL(for assetID: String) -> URL? {
        let trimmed = assetID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed == assetID,
              !assetID.contains("/"),
              !assetID.contains("\\"),
              !assetID.contains(".."),
              !assetID.contains("\0") else {
            return nil
        }

        let candidateURL = logosDirectoryURL.appendingPathComponent(
            "\(assetID).png",
            isDirectory: false
        )
        let standardizedLogosPath = logosDirectoryURL.standardizedFileURL.path
        let standardizedCandidatePath = candidateURL.standardizedFileURL.path
        guard standardizedCandidatePath.hasPrefix(standardizedLogosPath + "/") else {
            return nil
        }

        return candidateURL
    }

    // MARK: - Internal Helpers

    private nonisolated func ensureDirectoriesExist() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: logosDirectoryURL, withIntermediateDirectories: true)
    }

    private nonisolated func quarantineCorruptFileIfNeeded(at fileURL: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        let timestamp = String(
            format: "%04d%02d%02d-%02d%02d%02d",
            locale: Locale(identifier: "en_US_POSIX"),
            comps.year ?? 2000,
            comps.month ?? 1,
            comps.day ?? 1,
            comps.hour ?? 0,
            comps.minute ?? 0,
            comps.second ?? 0
        )
        let shortUUID = String(UUID().uuidString.prefix(8)).lowercased()
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension
        let quarantinedName = ext.isEmpty
            ? "\(stem).corrupt-\(timestamp)-\(shortUUID)"
            : "\(stem).corrupt-\(timestamp)-\(shortUUID).\(ext)"
        let destinationURL = fileURL.deletingLastPathComponent().appendingPathComponent(quarantinedName, isDirectory: false)
        try? fm.moveItem(at: fileURL, to: destinationURL)
    }

    private nonisolated static func encodePNGData(from image: NSImage) -> Data? {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
            if let pngData = bitmapRep.representation(using: .png, properties: [:]) {
                return pngData
            }
        }

        if let tiffData = image.tiffRepresentation,
           let bitmapRep = NSBitmapImageRep(data: tiffData),
           let pngData = bitmapRep.representation(using: .png, properties: [:]) {
            return pngData
        }

        return nil
    }
}
