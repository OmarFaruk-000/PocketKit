import Foundation
import Observation

/// Isolated per-tool workspace state and Smart Paste routing for PocketKit's developer tools.
@Observable
@MainActor
final class DeveloperToolsWorkspaceViewModel {
    var selectedTool: DeveloperTool = .json
    var buffers: [DeveloperTool: DevToolBuffer] = [:]
    var toolSearchQuery: String = ""
    var smartPasteInput: String = ""
    var smartPasteDetections: [SmartPasteDetection] = []
    var lastStatusMessage: String? = nil

    init(selectedTool: DeveloperTool = .json) {
        self.selectedTool = selectedTool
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
        selectedTool = detection.tool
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
