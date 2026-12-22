import Foundation
import Observation

@MainActor
extension DeveloperToolsWorkspaceViewModel {
    // MARK: - History Filtering & Privacy Guard

    var filteredHistory: [DevToolHistoryEntry] {
        let query = historySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return history.filter { entry in
            if let toolFilter = historyToolFilter, entry.tool != toolFilter {
                return false
            }
            guard !query.isEmpty else { return true }
            return entry.tool.rawValue.localizedCaseInsensitiveContains(query)
                || entry.tool.shortName.localizedCaseInsensitiveContains(query)
                || entry.summary.localizedCaseInsensitiveContains(query)
                || entry.input.localizedCaseInsensitiveContains(query)
                || entry.output.localizedCaseInsensitiveContains(query)
        }
    }

    func shouldRecordHistory(for tool: DeveloperTool) -> Bool {
        preferences.shouldRecordHistory(for: tool)
    }

    // MARK: - Recording & Restoring History

    @discardableResult
    func recordHistory(
        for tool: DeveloperTool? = nil,
        summary: String? = nil,
        force: Bool = false
    ) -> DevToolHistoryEntry? {
        let target = tool ?? selectedTool
        if !force && !shouldRecordHistory(for: target) {
            return nil
        }

        let targetBuffer = buffer(for: target)
        let hasInput = !targetBuffer.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSecondary = !targetBuffer.secondaryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasOutput = !targetBuffer.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasInput || hasSecondary || hasOutput else {
            return nil
        }

        let entry = DevToolHistoryEntry(
            tool: target,
            input: targetBuffer.input,
            secondaryInput: targetBuffer.secondaryInput,
            output: targetBuffer.output,
            options: targetBuffer.options,
            summary: summary
        )

        if persistsChanges {
            let result = storage.appendHistoryEntry(entry)
            history = result.history
            return result.didInsert ? entry : nil
        }

        if history.first?.matchesContent(of: entry) == true {
            return nil
        }
        history = Array(([entry] + history).prefix(DevToolsStorageService.maxHistoryEntries))
        return entry
    }

    func restoreHistoryEntry(_ entry: DevToolHistoryEntry) {
        selectTool(entry.tool)
        buffers[entry.tool] = DevToolBuffer(
            input: entry.input,
            secondaryInput: entry.secondaryInput,
            output: entry.output,
            options: entry.options
        )
    }

    // MARK: - Selection, Deletion & Live Reload

    func toggleHistorySelection(_ id: UUID) {
        if selectedHistoryIDs.contains(id) {
            selectedHistoryIDs.remove(id)
        } else {
            selectedHistoryIDs.insert(id)
        }
    }

    func selectAllFilteredHistory() {
        selectedHistoryIDs = Set(filteredHistory.map(\.id))
    }

    func deleteHistoryEntry(_ entry: DevToolHistoryEntry) {
        selectedHistoryIDs.remove(entry.id)
        if persistsChanges {
            history = storage.removeHistoryEntries(ids: [entry.id])
        } else {
            history.removeAll { $0.id == entry.id }
        }
        if history.isEmpty {
            isEditingHistory = false
            selectedHistoryIDs.removeAll()
        }
    }

    func deleteSelectedHistory() {
        guard !selectedHistoryIDs.isEmpty else { return }
        let idsToDelete = selectedHistoryIDs
        selectedHistoryIDs.removeAll()
        if persistsChanges {
            history = storage.removeHistoryEntries(ids: idsToDelete)
        } else {
            history.removeAll { idsToDelete.contains($0.id) }
        }
        if history.isEmpty {
            isEditingHistory = false
        }
    }

    func clearHistory() {
        history = []
        selectedHistoryIDs.removeAll()
        isEditingHistory = false
        if persistsChanges {
            storage.clearHistory()
        }
    }

    func reloadHistoryFromStorage() {
        let loaded = storage.loadHistory()
        history = loaded
        let validIDs = Set(loaded.map(\.id))
        selectedHistoryIDs.formIntersection(validIDs)
        if loaded.isEmpty {
            isEditingHistory = false
        }
    }
}
