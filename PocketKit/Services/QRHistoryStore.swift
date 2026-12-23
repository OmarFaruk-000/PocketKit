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
    /// Non-empty corrupt JSON is quarantined alongside the store before returning `[]`.
    nonisolated func loadEntries() -> [QRHistoryEntry] {
        guard FileManager.default.fileExists(atPath: historyFileURL.path),
              let data = try? Data(contentsOf: historyFileURL),
              !data.isEmpty else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let decoded = try decoder.decode([QRHistoryEntry].self, from: data)
            return Array(decoded.prefix(Self.maxEntries))
        } catch {
            quarantineCorruptFileIfNeeded(at: historyFileURL)
            return []
        }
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

    /// Returns `true` if any quarantined corrupt backup file (containing `".corrupt-"`)
    /// exists inside `baseDirectoryURL`, protecting shared logo assets from pruning.
    nonisolated func hasQuarantinedCorruptBackups() -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: baseDirectoryURL.path),
              let contents = try? fm.contentsOfDirectory(
                at: baseDirectoryURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return false
        }
        return contents.contains { $0.lastPathComponent.contains(".corrupt-") }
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

// MARK: - Saved QR Folders Data Model & Offline Persistence

/// A single QR code saved inside a user folder, wrapping a full `QRHistoryEntry`
/// snapshot so template fields, colors, gradients, module/eye styles, center mark,
/// caption, quiet zone, error correction, and export resolution round-trip cleanly.
struct QRSavedQRItem: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    let createdAt: Date
    var updatedAt: Date
    var entry: QRHistoryEntry

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case createdAt
        case updatedAt
        case entry
    }

    nonisolated init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        entry: QRHistoryEntry
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.entry = entry
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.title = try container.decode(String.self, forKey: .title)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? self.createdAt
        self.entry = try container.decode(QRHistoryEntry.self, forKey: .entry)
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(entry, forKey: .entry)
    }

    /// Template type represented by this saved QR item's payload snapshot.
    nonisolated var qrType: QRType {
        switch entry.payload {
        case .urlOrText: return .urlText
        case .wifi: return .wifi
        case .contact: return .vcard
        case .email: return .email
        case .phoneSMS: return .phoneSMS
        case .event: return .event
        case .location: return .location
        case .whatsapp: return .whatsapp
        case .social: return .social
        }
    }

    static func == (lhs: QRSavedQRItem, rhs: QRSavedQRItem) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.createdAt == rhs.createdAt
            && lhs.updatedAt == rhs.updatedAt
            && lhs.entry.id == rhs.entry.id
            && lhs.entry.payload == rhs.entry.payload
            && lhs.entry.captionText == rhs.entry.captionText
            && Self.designSnapshotsEqual(lhs.entry.designSnapshot, rhs.entry.designSnapshot)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
        hasher.combine(createdAt)
        hasher.combine(updatedAt)
        hasher.combine(entry.id)
        hasher.combine(entry.captionText)
    }

    private nonisolated static func designSnapshotsEqual(
        _ lhs: QRDesignSnapshot,
        _ rhs: QRDesignSnapshot
    ) -> Bool {
        func colorsEqual(_ a: QRColorRGBA, _ b: QRColorRGBA) -> Bool {
            a.red == b.red && a.green == b.green && a.blue == b.blue && a.alpha == b.alpha
        }

        return colorsEqual(lhs.foregroundColor, rhs.foregroundColor)
            && colorsEqual(lhs.backgroundColor, rhs.backgroundColor)
            && lhs.isTransparentBackground == rhs.isTransparentBackground
            && lhs.useGradient == rhs.useGradient
            && colorsEqual(lhs.gradientEndColor, rhs.gradientEndColor)
            && lhs.gradientDirection == rhs.gradientDirection
            && lhs.moduleStyle == rhs.moduleStyle
            && lhs.finderEyeStyle == rhs.finderEyeStyle
            && lhs.correctionLevel == rhs.correctionLevel
            && lhs.outputDimension == rhs.outputDimension
            && lhs.margin == rhs.margin
            && lhs.centerMark.type == rhs.centerMark.type
            && lhs.centerMark.symbolName == rhs.centerMark.symbolName
            && colorsEqual(lhs.centerMark.symbolColor, rhs.centerMark.symbolColor)
            && lhs.centerMark.logoAssetID == rhs.centerMark.logoAssetID
            && lhs.centerMark.backingShape == rhs.centerMark.backingShape
            && lhs.centerMark.scale == rhs.centerMark.scale
            && lhs.centerMark.autoBoostErrorCorrection == rhs.centerMark.autoBoostErrorCorrection
            && lhs.centerMark.centerImageFitMode == rhs.centerMark.centerImageFitMode
            && lhs.captionStyle.position == rhs.captionStyle.position
            && lhs.captionStyle.fontStyle == rhs.captionStyle.fontStyle
            && lhs.captionStyle.weight == rhs.captionStyle.weight
            && lhs.captionStyle.size == rhs.captionStyle.size
            && lhs.captionStyle.useCustomColor == rhs.captionStyle.useCustomColor
            && colorsEqual(lhs.captionStyle.customColor, rhs.captionStyle.customColor)
    }
}

/// User-created folder organizing saved QR codes offline on disk.
struct QRFolder: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    let createdAt: Date
    var items: [QRSavedQRItem]

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case createdAt
        case items
    }

    nonisolated init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        items: [QRSavedQRItem] = []
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.items = items
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.items = try container.decodeIfPresent([QRSavedQRItem].self, forKey: .items) ?? []
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(items, forKey: .items)
    }
}

/// Offline atomic JSON persistence store for saved QR folders
/// (`Application Support/PocketKit/qr-folders.json`).
///
/// Saved folder thumbnails are rendered strictly in memory from redacted
/// `QRSavedQRItem.entry` snapshots; no QR PNG thumbnail files are ever written to disk.
struct QRFolderStore: Sendable {
    nonisolated static let foldersFilename = "qr-folders.json"
    nonisolated static let legacyThumbnailsDirectoryName = "QRFolderThumbnails"

    nonisolated static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory

        return appSupport
            .appendingPathComponent("PocketKit", isDirectory: true)
            .appendingPathComponent(Self.foldersFilename, isDirectory: false)
    }

    let fileURL: URL

    nonisolated init(fileURL: URL = QRFolderStore.defaultFileURL) {
        self.fileURL = fileURL
        cleanupLegacyThumbnailsIfNeeded()
    }

    /// Loads saved folders from disk, returning an empty array gracefully if the file
    /// does not exist or contains corrupt data. Non-empty corrupt JSON is quarantined
    /// alongside the store before returning `[]`. Also silently removes any legacy
    /// `QRFolderThumbnails` directory if present.
    nonisolated func loadFolders() -> [QRFolder] {
        cleanupLegacyThumbnailsIfNeeded()

        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              !data.isEmpty else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([QRFolder].self, from: data)
        } catch {
            quarantineCorruptFileIfNeeded(at: fileURL)
            return []
        }
    }

    /// Atomically persists folders to disk using ISO-8601 dates.
    nonisolated func saveFolders(_ folders: [QRFolder]) throws {
        let parentDirectory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDirectory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(folders)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Returns `true` if any quarantined corrupt backup file for this folder store
    /// (starting with `<stem>.corrupt-`) exists alongside `fileURL`, protecting shared
    /// logo assets from destructive pruning.
    nonisolated func hasQuarantinedCorruptBackups() -> Bool {
        let parentDirectory = fileURL.deletingLastPathComponent()
        let fm = FileManager.default
        guard fm.fileExists(atPath: parentDirectory.path),
              let contents = try? fm.contentsOfDirectory(
                at: parentDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return false
        }
        let corruptPrefix = fileURL.deletingPathExtension().lastPathComponent + ".corrupt-"
        return contents.contains { $0.lastPathComponent.hasPrefix(corruptPrefix) }
    }

    /// Safely and silently removes any legacy `QRFolderThumbnails` directory inside
    /// the store's base directory so previously cached QR PNG thumbnails are wiped cleanly.
    nonisolated func cleanupLegacyThumbnailsIfNeeded() {
        let legacyDirectoryURL = fileURL
            .deletingLastPathComponent()
            .appendingPathComponent(Self.legacyThumbnailsDirectoryName, isDirectory: true)
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: legacyDirectoryURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return
        }
        try? fm.removeItem(at: legacyDirectoryURL)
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
}
