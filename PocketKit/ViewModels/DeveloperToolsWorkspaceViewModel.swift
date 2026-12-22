import Foundation
import Observation

/// Isolated per-tool workspace state, Smart Paste routing, and optional offline persistence
/// for PocketKit's developer tools.
@Observable
@MainActor
final class DeveloperToolsWorkspaceViewModel {
    let storage: DevToolsStorageService
    let persistsChanges: Bool

    var selectedTool: DeveloperTool = .json
    var buffers: [DeveloperTool: DevToolBuffer] = [:]
    var toolSearchQuery: String = ""
    var smartPasteInput: String = ""
    var smartPasteDetections: [SmartPasteDetection] = []
    var lastStatusMessage: String? = nil

    // Persisted collections & UI filter state
    var history: [DevToolHistoryEntry] = []
    var historySearchText: String = ""
    var historyToolFilter: DeveloperTool? = nil
    var isEditingHistory: Bool = false
    var selectedHistoryIDs: Set<UUID> = []

    var snippets: [DevToolSnippet] = []
    var snippetSearchText: String = ""
    var snippetToolFilter: DeveloperTool? = nil

    var pinnedTools: [DeveloperTool] = []
    var preferences: DevToolsPreferences = .default

    @ObservationIgnored nonisolated(unsafe) private var historyObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var snippetsObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var pinnedToolsObserver: NSObjectProtocol?

    init(
        selectedTool: DeveloperTool = .json,
        storage: DevToolsStorageService = .shared,
        persistsChanges: Bool = false
    ) {
        self.selectedTool = selectedTool
        self.storage = storage
        self.persistsChanges = persistsChanges

        if persistsChanges {
            loadPersistedState()
            attachStorageObservers()
        }
    }

    deinit {
        if let historyObserver {
            NotificationCenter.default.removeObserver(historyObserver)
        }
        if let snippetsObserver {
            NotificationCenter.default.removeObserver(snippetsObserver)
        }
        if let pinnedToolsObserver {
            NotificationCenter.default.removeObserver(pinnedToolsObserver)
        }
    }

    // MARK: - Persistence Lifecycle

    func loadPersistedState() {
        history = storage.loadHistory()
        snippets = storage.loadSnippets()
        pinnedTools = storage.loadPinnedTools()
        preferences = storage.loadPreferences()

        if let lastRawValue = preferences.lastSelectedToolRawValue,
           let restoredTool = DeveloperTool(rawValue: lastRawValue) {
            selectedTool = restoredTool
        }

        for (rawTool, savedOptions) in preferences.perToolOptions {
            guard let tool = DeveloperTool(rawValue: rawTool), !savedOptions.isEmpty else {
                continue
            }
            var targetBuffer = buffers[tool] ?? .empty
            for (key, value) in savedOptions {
                targetBuffer.options[key] = value
            }
            buffers[tool] = targetBuffer
        }
    }

    private func attachStorageObservers() {
        let expectedPath = storage.baseDirectoryURL.path
        let center = NotificationCenter.default

        historyObserver = center.addObserver(
            forName: DevToolsStorageService.historyDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let storePath = notification.userInfo?[DevToolsStorageService.storePathUserInfoKey] as? String,
                  storePath == expectedPath
            else {
                return
            }
            MainActor.assumeIsolated {
                self?.reloadHistoryFromStorage()
            }
        }

        snippetsObserver = center.addObserver(
            forName: DevToolsStorageService.snippetsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let storePath = notification.userInfo?[DevToolsStorageService.storePathUserInfoKey] as? String,
                  storePath == expectedPath
            else {
                return
            }
            MainActor.assumeIsolated {
                self?.reloadSnippetsFromStorage()
            }
        }

        pinnedToolsObserver = center.addObserver(
            forName: DevToolsStorageService.pinnedToolsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let storePath = notification.userInfo?[DevToolsStorageService.storePathUserInfoKey] as? String,
                  storePath == expectedPath
            else {
                return
            }
            MainActor.assumeIsolated {
                self?.reloadPinnedToolsFromStorage()
            }
        }
    }

    // MARK: - Computed Properties

    var activeGroup: DeveloperToolGroup {
        selectedTool.group
    }

    var filteredTools: [DeveloperTool] {
        DeveloperTool.search(toolSearchQuery)
    }

    var topSmartPasteDetection: SmartPasteDetection? {
        smartPasteDetections.first
    }

    var activeBuffer: DevToolBuffer {
        get { buffers[selectedTool] ?? .empty }
        set { buffers[selectedTool] = newValue }
    }

    var activeInput: String {
        get { activeBuffer.input }
        set { updateInput(newValue) }
    }

    var activeSecondaryInput: String {
        get { activeBuffer.secondaryInput }
        set { updateSecondaryInput(newValue) }
    }

    var activeOutput: String {
        get { activeBuffer.output }
        set { updateOutput(newValue) }
    }

    // MARK: - Per-Tool Buffer APIs

    func selectTool(_ tool: DeveloperTool) {
        selectedTool = tool
        if persistsChanges {
            preferences.lastSelectedToolRawValue = tool.rawValue
            storage.savePreferences(preferences)
        }
    }

    func buffer(for tool: DeveloperTool) -> DevToolBuffer {
        buffers[tool] ?? .empty
    }

    func updateInput(_ text: String, for tool: DeveloperTool? = nil) {
        let target = tool ?? selectedTool
        var targetBuffer = buffers[target] ?? .empty
        targetBuffer.input = text
        buffers[target] = targetBuffer
    }

    func updateSecondaryInput(_ text: String, for tool: DeveloperTool? = nil) {
        let target = tool ?? selectedTool
        var targetBuffer = buffers[target] ?? .empty
        targetBuffer.secondaryInput = text
        buffers[target] = targetBuffer
    }

    func updateOutput(_ text: String, for tool: DeveloperTool? = nil) {
        let target = tool ?? selectedTool
        var targetBuffer = buffers[target] ?? .empty
        targetBuffer.output = text
        buffers[target] = targetBuffer
    }

    func setOption(_ value: String?, forKey key: String, tool: DeveloperTool? = nil) {
        let target = tool ?? selectedTool
        var targetBuffer = buffers[target] ?? .empty
        if let value {
            targetBuffer.options[key] = value
        } else {
            targetBuffer.options.removeValue(forKey: key)
        }
        buffers[target] = targetBuffer

        if persistsChanges {
            if targetBuffer.options.isEmpty {
                preferences.perToolOptions.removeValue(forKey: target.rawValue)
            } else {
                preferences.perToolOptions[target.rawValue] = targetBuffer.options
            }
            storage.savePreferences(preferences)
        }
    }

    func option(forKey key: String, tool: DeveloperTool? = nil) -> String? {
        let target = tool ?? selectedTool
        return buffers[target]?.options[key]
    }

    func loadSample(for tool: DeveloperTool? = nil) {
        let target = tool ?? selectedTool
        var targetBuffer = buffers[target] ?? .empty
        targetBuffer.input = target.defaultSampleInput
        targetBuffer.output = ""
        buffers[target] = targetBuffer
    }

    func clearBuffer(for tool: DeveloperTool? = nil) {
        let target = tool ?? selectedTool
        buffers[target] = .empty
    }

    @discardableResult
    func swapInputAndOutput(for tool: DeveloperTool? = nil) -> Bool {
        let target = tool ?? selectedTool
        var targetBuffer = buffers[target] ?? .empty
        guard !targetBuffer.output.isEmpty else { return false }
        swap(&targetBuffer.input, &targetBuffer.output)
        buffers[target] = targetBuffer
        return true
    }

    func resetAllBuffers() {
        buffers.removeAll()
        smartPasteInput = ""
        smartPasteDetections = []
        lastStatusMessage = nil
    }

    // MARK: - Smart Paste Auto-Detection APIs

    @discardableResult
    func analyzeSmartPaste(_ text: String, limit: Int = 4) -> [SmartPasteDetection] {
        smartPasteInput = text
        let detections = DevSmartDetectorService.shared.detect(text, limit: limit)
        smartPasteDetections = detections
        return detections
    }

    @discardableResult
    func applySmartPaste(_ text: String, targetDetection: SmartPasteDetection? = nil) -> SmartPasteDetection? {
        guard let detection = targetDetection ?? analyzeSmartPaste(text).first else {
            return nil
        }
        selectTool(detection.tool)
        updateInput(text, for: detection.tool)
        smartPasteDetections = []
        lastStatusMessage = "Opened in \(detection.tool.shortName) (\(detection.badge))"
        return detection
    }

    func clearSmartPaste() {
        smartPasteInput = ""
        smartPasteDetections = []
    }
}
