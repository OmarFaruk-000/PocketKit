import Foundation
import Observation

@MainActor
extension DeveloperToolsWorkspaceViewModel {
    // MARK: - Snippets Filtering

    var filteredSnippets: [DevToolSnippet] {
        let query = snippetSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return snippets.filter { snippet in
            if let toolFilter = snippetToolFilter, snippet.tool != toolFilter {
                return false
            }
            guard !query.isEmpty else { return true }
            return snippet.title.localizedCaseInsensitiveContains(query)
                || snippet.tool.rawValue.localizedCaseInsensitiveContains(query)
                || snippet.tool.shortName.localizedCaseInsensitiveContains(query)
                || snippet.tags.contains(where: { $0.localizedCaseInsensitiveContains(query) })
                || snippet.notes.localizedCaseInsensitiveContains(query)
                || snippet.input.localizedCaseInsensitiveContains(query)
        }
    }

    // MARK: - Snippets CRUD & Loading

    @discardableResult
    func saveCurrentBufferAsSnippet(
        title: String,
        tool: DeveloperTool? = nil,
        tags: [String] = [],
        notes: String = ""
    ) -> DevToolSnippet? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return nil
        }

        let target = tool ?? selectedTool
        let targetBuffer = buffer(for: target)
        let hasInput = !targetBuffer.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSecondary = !targetBuffer.secondaryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasInput || hasSecondary else {
            return nil
        }

        let snippet = DevToolSnippet(
            title: trimmedTitle,
            tool: target,
            input: targetBuffer.input,
            secondaryInput: targetBuffer.secondaryInput,
            options: targetBuffer.options,
            tags: Self.normalizedSnippetTags(tags),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        if persistsChanges {
            snippets = storage.upsertSnippet(snippet)
        } else {
            snippets = Array(([snippet] + snippets).prefix(DevToolsStorageService.maxSnippets))
        }
        return snippet
    }

    @discardableResult
    func updateSnippet(_ snippet: DevToolSnippet) -> DevToolSnippet? {
        let trimmedTitle = snippet.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return nil
        }

        var updated = snippet
        updated.title = trimmedTitle
        updated.tags = Self.normalizedSnippetTags(snippet.tags)
        updated.notes = snippet.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.updatedAt = Date()

        if persistsChanges {
            snippets = storage.upsertSnippet(updated)
        } else {
            var next = snippets
            next.removeAll { $0.id == updated.id }
            next.insert(updated, at: 0)
            snippets = Array(next.prefix(DevToolsStorageService.maxSnippets))
        }
        return updated
    }

    func loadSnippet(_ snippet: DevToolSnippet) {
        selectTool(snippet.tool)
        buffers[snippet.tool] = DevToolBuffer(
            input: snippet.input,
            secondaryInput: snippet.secondaryInput,
            output: "",
            options: snippet.options
        )
        lastStatusMessage = "Loaded snippet \"\(snippet.title)\""
    }

    func deleteSnippet(_ snippet: DevToolSnippet) {
        deleteSnippets(ids: [snippet.id])
    }

    func deleteSnippets(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        if persistsChanges {
            snippets = storage.removeSnippets(ids: ids)
        } else {
            snippets.removeAll { ids.contains($0.id) }
        }
    }

    func reloadSnippetsFromStorage() {
        snippets = storage.loadSnippets()
    }

    // MARK: - Helpers

    private static func normalizedSnippetTags(_ tags: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        result.reserveCapacity(tags.count)
        for rawTag in tags {
            let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if seen.insert(trimmed.lowercased()).inserted {
                result.append(trimmed)
            }
        }
        return result
    }
}
