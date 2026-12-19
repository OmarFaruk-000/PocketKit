//
//  QRStylePreset.swift
//  PocketKit
//

import Foundation

/// Versioned, forward-compatible user style preset backed by `QRDesignSnapshot`.
/// Custom center logos are referenced strictly by external `logoAssetID` inside
/// `snapshot.centerMark` and are never embedded as Base64 data in preset JSON.
struct QRStylePreset: Identifiable, Codable, Sendable, Equatable {
    nonisolated static let currentSchemaVersion: Int = 1
    nonisolated static let fallbackPresetName: String = "Untitled Preset"

    var schemaVersion: Int
    var id: UUID
    var name: String
    var createdAt: Date
    var includesCenterMark: Bool
    var snapshot: QRDesignSnapshot

    /// True when the preset was saved with center mark styling enabled and has an
    /// active SF Symbol or custom image emblem.
    nonisolated var hasIncludedCenterMarkIndicator: Bool {
        includesCenterMark && snapshot.centerMark.type != .none
    }

    nonisolated init(
        schemaVersion: Int = QRStylePreset.currentSchemaVersion,
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.towardZero)),
        includesCenterMark: Bool = true,
        snapshot: QRDesignSnapshot = .default
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.schemaVersion = schemaVersion > 0 ? schemaVersion : Self.currentSchemaVersion
        self.id = id
        self.name = trimmed.isEmpty ? Self.fallbackPresetName : trimmed
        self.createdAt = createdAt
        self.includesCenterMark = includesCenterMark
        self.snapshot = snapshot
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case name
        case createdAt
        case includesCenterMark
        case snapshot
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let decodedSchemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? Self.currentSchemaVersion
        let decodedID = try container.decodeIfPresent(UUID.self, forKey: .id)
            ?? UUID()
        let rawName = try container.decodeIfPresent(String.self, forKey: .name)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedName: String
        if let rawName, !rawName.isEmpty {
            decodedName = rawName
        } else {
            decodedName = Self.fallbackPresetName
        }
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
            ?? Date(timeIntervalSince1970: 0)
        let decodedIncludesCenterMark = try container.decodeIfPresent(Bool.self, forKey: .includesCenterMark)
            ?? false
        let decodedSnapshot = try container.decodeIfPresent(QRDesignSnapshot.self, forKey: .snapshot)
            ?? .default

        self.init(
            schemaVersion: decodedSchemaVersion,
            id: decodedID,
            name: decodedName,
            createdAt: decodedCreatedAt,
            includesCenterMark: decodedIncludesCenterMark,
            snapshot: decodedSnapshot
        )
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(includesCenterMark, forKey: .includesCenterMark)
        try container.encode(snapshot, forKey: .snapshot)
    }
}
