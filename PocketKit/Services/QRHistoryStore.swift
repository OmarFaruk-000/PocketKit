//
//  QRHistoryStore.swift
//  PocketKit
//

import Foundation
import AppKit

/// Offline disk persistence store for privacy-first QR history entries and external
/// custom center logo PNG assets (`Application Support/PocketKit/QRHistory/`).
///
/// History JSON (`history.json`) stores only lightweight metadata, redacted payload
/// snapshots (never Wi-Fi passwords), and `QRDesignSnapshot` values; custom center
/// logos are stored externally in `HistoryLogos/<assetID>.png` and never embedded as
/// Base64 data inside JSON.
struct QRHistoryStore: Sendable {
    nonisolated static let historyFilename = "history.json"
    nonisolated static let logosDirectoryName = "HistoryLogos"
    nonisolated static let maxEntries = 30

    nonisolated static var defaultBaseDirectoryURL: URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory

        return appSupport
            .appendingPathComponent("PocketKit", isDirectory: true)
            .appendingPathComponent("QRHistory", isDirectory: true)
    }

    let baseDirectoryURL: URL
    let historyFileURL: URL
    let logosDirectoryURL: URL

    nonisolated init(baseDirectoryURL: URL = QRHistoryStore.defaultBaseDirectoryURL) {
        self.baseDirectoryURL = baseDirectoryURL
        self.historyFileURL = baseDirectoryURL.appendingPathComponent(
            Self.historyFilename,
            isDirectory: false
        )
        self.logosDirectoryURL = baseDirectoryURL.appendingPathComponent(
            Self.logosDirectoryName,
            isDirectory: true
        )
    }

    // MARK: - History JSON Persistence

    /// Loads saved history entries from `history.json`.
    /// Returns an empty array gracefully if the file does not exist or contains corrupt data.
    nonisolated func loadEntries() -> [QRHistoryEntry] {
        guard FileManager.default.fileExists(atPath: historyFileURL.path),
              let data = try? Data(contentsOf: historyFileURL),
              !data.isEmpty else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = (try? decoder.decode([QRHistoryEntry].self, from: data)) ?? []
        return Array(decoded.prefix(Self.maxEntries))
    }

    /// Atomically persists history entries (capped to `maxEntries`) to `history.json`
    /// using ISO-8601 dates.
    nonisolated func saveEntries(_ entries: [QRHistoryEntry]) throws {
        try ensureDirectoriesExist()

        let capped = Array(entries.prefix(Self.maxEntries))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(capped)
        try data.write(to: historyFileURL, options: .atomic)
    }

    // MARK: - External Logo PNG Asset Storage

    /// Encodes `image` cleanly as PNG data, writes it atomically to
    /// `HistoryLogos/<assetID>.png`, and returns the generated UUID `assetID`.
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

    /// Safely resolves and loads `HistoryLogos/<assetID>.png` as an `NSImage`.
    /// Rejects asset identifiers containing path separators or traversal sequences.
    nonisolated func loadLogoImage(assetID: String) -> NSImage? {
        guard let data = loadLogoPNGData(assetID: assetID) else {
            return nil
        }
        return NSImage(data: data)
    }

    /// Safely reads the raw PNG bytes for `HistoryLogos/<assetID>.png`, returning `nil`
    /// for missing files or invalid identifiers.
    nonisolated func loadLogoPNGData(assetID: String) -> Data? {
        guard let fileURL = logoFileURL(for: assetID),
              FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        return try? Data(contentsOf: fileURL)
    }

    /// Removes `HistoryLogos/<assetID>.png` if present, ignoring missing-file errors.
    nonisolated func deleteLogoImage(assetID: String) {
        guard let fileURL = logoFileURL(for: assetID),
              FileManager.default.fileExists(atPath: fileURL.path) else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Removes all cached logo PNG files from `HistoryLogos/` cleanly.
    nonisolated func deleteAllLogoImages() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: logosDirectoryURL.path),
              let contents = try? fm.contentsOfDirectory(
                at: logosDirectoryURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return
        }

        for fileURL in contents {
            try? fm.removeItem(at: fileURL)
        }
    }

    /// Deletes any logo PNG files in `HistoryLogos/` whose `assetID` is not present
    /// in `referencedIDs`, preventing orphaned logo assets from accumulating on disk.
    nonisolated func pruneUnusedLogos(keeping referencedIDs: Set<String>) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: logosDirectoryURL.path),
              let contents = try? fm.contentsOfDirectory(
                at: logosDirectoryURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return
        }

        for fileURL in contents where fileURL.pathExtension.caseInsensitiveCompare("png") == .orderedSame {
            let assetID = fileURL.deletingPathExtension().lastPathComponent
            if !referencedIDs.contains(assetID) {
                try? fm.removeItem(at: fileURL)
            }
        }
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

    nonisolated static func encodePNGData(from image: NSImage) -> Data? {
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
