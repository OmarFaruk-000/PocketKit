import Foundation

/// Persisted snapshot of a single Developer Tools execution for offline history replay.
nonisolated struct DevToolHistoryEntry: Identifiable, Codable, Equatable, Sendable {
    /// Maximum number of characters stored per text field (`input`, `secondaryInput`, `output`)
    /// so pasting multi-megabyte payloads never bloats `history.json`.
    nonisolated static let maxStoredFieldCharacters: Int = 65_536

    let id: UUID
    let tool: DeveloperTool
    let input: String
    let secondaryInput: String
    let output: String
    let options: [String: String]
    let summary: String
    let timestamp: Date
    let wasTruncated: Bool

    nonisolated init(
        id: UUID = UUID(),
        tool: DeveloperTool,
        input: String,
        secondaryInput: String = "",
        output: String = "",
        options: [String: String] = [:],
        summary: String? = nil,
        timestamp: Date = Date(),
        wasTruncated: Bool = false
    ) {
        let cappedInput = Self.truncateIfNeeded(input)
        let cappedSecondary = Self.truncateIfNeeded(secondaryInput)
        let cappedOutput = Self.truncateIfNeeded(output)

        self.id = id
        self.tool = tool
        self.input = cappedInput.value
        self.secondaryInput = cappedSecondary.value
        self.output = cappedOutput.value
        self.options = options

        let trimmedSummary = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedSummary, !trimmedSummary.isEmpty {
            self.summary = trimmedSummary
        } else {
            self.summary = Self.makeAutoSummary(
                tool: tool,
                input: cappedInput.value,
                secondaryInput: cappedSecondary.value,
                output: cappedOutput.value
            )
        }

        self.timestamp = timestamp
        self.wasTruncated = wasTruncated
            || cappedInput.truncated
            || cappedSecondary.truncated
            || cappedOutput.truncated
    }

    /// Compares semantic content for consecutive history deduplication.
    nonisolated func matchesContent(of other: DevToolHistoryEntry) -> Bool {
        tool == other.tool
            && input == other.input
            && secondaryInput == other.secondaryInput
            && output == other.output
            && options == other.options
    }

    private nonisolated static func truncateIfNeeded(
        _ text: String,
        maxCharacters: Int = maxStoredFieldCharacters
    ) -> (value: String, truncated: Bool) {
        guard maxCharacters >= 0 else { return ("", !text.isEmpty) }
        // Fast O(1) path: every Character requires at least 1 UTF-8 byte.
        if text.utf8.count <= maxCharacters {
            return (text, false)
        }
        guard let cutoff = text.index(text.startIndex, offsetBy: maxCharacters, limitedBy: text.endIndex),
              cutoff < text.endIndex
        else {
            return (text, false)
        }
        return (String(text[..<cutoff]), true)
    }

    private nonisolated static func makeAutoSummary(
        tool: DeveloperTool,
        input: String,
        secondaryInput: String,
        output: String
    ) -> String {
        let candidate = [input, output, secondaryInput].first {
            !$0.prefix(256).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        guard let candidate else {
            return tool.rawValue
        }

        // Collapse whitespace only within a small bounded prefix for O(1) cost on large payloads.
        let collapsed = candidate
            .prefix(256)
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")

        guard !collapsed.isEmpty else {
            return tool.rawValue
        }

        let maxPreviewLength = 60
        let preview: String
        if collapsed.count > maxPreviewLength {
            preview = String(collapsed.prefix(maxPreviewLength)) + "…"
        } else {
            preview = collapsed
        }

        return "\(tool.shortName): \(preview)"
    }
}

/// Reusable saved scratchpad or snippet for a specific Developer Tool.
nonisolated struct DevToolSnippet: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var tool: DeveloperTool
    var input: String
    var secondaryInput: String
    var options: [String: String]
    var tags: [String]
    var notes: String
    let createdAt: Date
    var updatedAt: Date

    nonisolated init(
        id: UUID = UUID(),
        title: String,
        tool: DeveloperTool,
        input: String,
        secondaryInput: String = "",
        options: [String: String] = [:],
        tags: [String] = [],
        notes: String = "",
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.tool = tool
        self.input = input
        self.secondaryInput = secondaryInput
        self.options = options
        self.tags = tags
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

/// Persisted workspace preferences for Developer Tools.
/// Decodes resiliently from partial or older JSON schemas by falling back to defaults per field.
nonisolated struct DevToolsPreferences: Codable, Equatable, Sendable {
    var lastSelectedToolRawValue: String?
    var isHistoryPaused: Bool
    var excludeSensitiveToolsFromHistory: Bool
    var smartPasteAutoBannerEnabled: Bool
    var perToolOptions: [String: [String: String]]

    nonisolated static let `default` = DevToolsPreferences(
        lastSelectedToolRawValue: nil,
        isHistoryPaused: false,
        excludeSensitiveToolsFromHistory: true,
        smartPasteAutoBannerEnabled: true,
        perToolOptions: [:]
    )

    nonisolated init(
        lastSelectedToolRawValue: String? = nil,
        isHistoryPaused: Bool = false,
        excludeSensitiveToolsFromHistory: Bool = true,
        smartPasteAutoBannerEnabled: Bool = true,
        perToolOptions: [String: [String: String]] = [:]
    ) {
        self.lastSelectedToolRawValue = lastSelectedToolRawValue
        self.isHistoryPaused = isHistoryPaused
        self.excludeSensitiveToolsFromHistory = excludeSensitiveToolsFromHistory
        self.smartPasteAutoBannerEnabled = smartPasteAutoBannerEnabled
        self.perToolOptions = perToolOptions
    }

    private enum CodingKeys: String, CodingKey {
        case lastSelectedToolRawValue
        case isHistoryPaused
        case excludeSensitiveToolsFromHistory
        case smartPasteAutoBannerEnabled
        case perToolOptions
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DevToolsPreferences.default

        self.lastSelectedToolRawValue = try container.decodeIfPresent(
            String.self,
            forKey: .lastSelectedToolRawValue
        ) ?? defaults.lastSelectedToolRawValue

        self.isHistoryPaused = try container.decodeIfPresent(
            Bool.self,
            forKey: .isHistoryPaused
        ) ?? defaults.isHistoryPaused

        self.excludeSensitiveToolsFromHistory = try container.decodeIfPresent(
            Bool.self,
            forKey: .excludeSensitiveToolsFromHistory
        ) ?? defaults.excludeSensitiveToolsFromHistory

        self.smartPasteAutoBannerEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .smartPasteAutoBannerEnabled
        ) ?? defaults.smartPasteAutoBannerEnabled

        self.perToolOptions = try container.decodeIfPresent(
            [String: [String: String]].self,
            forKey: .perToolOptions
        ) ?? defaults.perToolOptions
    }

    /// Returns whether history recording is permitted for the given tool under current preferences.
    nonisolated func shouldRecordHistory(for tool: DeveloperTool) -> Bool {
        guard !isHistoryPaused else { return false }
        if excludeSensitiveToolsFromHistory && tool.isSensitiveByDefault {
            return false
        }
        return true
    }
}
