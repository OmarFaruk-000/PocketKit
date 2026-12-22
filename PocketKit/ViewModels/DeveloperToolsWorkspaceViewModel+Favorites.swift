import Foundation
import Observation

@MainActor
extension DeveloperToolsWorkspaceViewModel {
    // MARK: - Pinned Tools

    func isToolPinned(_ tool: DeveloperTool) -> Bool {
        pinnedTools.contains(tool)
    }

    var isSelectedToolPinned: Bool {
        isToolPinned(selectedTool)
    }

    @discardableResult
    func togglePin(for tool: DeveloperTool? = nil) -> Bool {
        let target = tool ?? selectedTool
        if persistsChanges {
            let result = storage.togglePinnedTool(target)
            pinnedTools = result.pinned
            return result.isPinned
        }

        if let existingIndex = pinnedTools.firstIndex(of: target) {
            pinnedTools.remove(at: existingIndex)
            return false
        } else {
            pinnedTools.append(target)
            return true
        }
    }

    func movePinnedTool(from sourceIndex: Int, to destinationIndex: Int) {
        guard pinnedTools.indices.contains(sourceIndex),
              pinnedTools.indices.contains(destinationIndex),
              sourceIndex != destinationIndex
        else {
            return
        }

        let moved = pinnedTools.remove(at: sourceIndex)
        pinnedTools.insert(moved, at: destinationIndex)

        if persistsChanges {
            storage.savePinnedTools(pinnedTools)
        }
    }

    func reloadPinnedToolsFromStorage() {
        pinnedTools = storage.loadPinnedTools()
    }

    // MARK: - Workspace Preferences

    func setHistoryPaused(_ paused: Bool) {
        preferences.isHistoryPaused = paused
        if persistsChanges {
            storage.savePreferences(preferences)
        }
    }

    func setExcludeSensitiveToolsFromHistory(_ exclude: Bool) {
        preferences.excludeSensitiveToolsFromHistory = exclude
        if persistsChanges {
            storage.savePreferences(preferences)
        }
    }

    func setSmartPasteAutoBannerEnabled(_ enabled: Bool) {
        preferences.smartPasteAutoBannerEnabled = enabled
        if persistsChanges {
            storage.savePreferences(preferences)
        }
    }
}
