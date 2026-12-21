//
//  QRCodeUndoTests.swift
//  PocketKitTests
//

import XCTest
import SwiftUI
import AppKit
@testable import PocketKitCore

final class QRCodeUndoTests: XCTestCase {

    // MARK: - Helpers

    private func makeSolidLogoImage(width: Int = 40, height: Int = 40, color: NSColor = .systemTeal) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 32
        )!
        for y in 0..<height {
            for x in 0..<width {
                rep.setColor(color, atX: x, y: y)
            }
        }
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    private func assertColorEqual(
        _ lhs: QRColorRGBA,
        _ rhs: QRColorRGBA,
        accuracy: Double = 0.0005,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(lhs.red, rhs.red, accuracy: accuracy, "red mismatch", file: file, line: line)
        XCTAssertEqual(lhs.green, rhs.green, accuracy: accuracy, "green mismatch", file: file, line: line)
        XCTAssertEqual(lhs.blue, rhs.blue, accuracy: accuracy, "blue mismatch", file: file, line: line)
        XCTAssertEqual(lhs.alpha, rhs.alpha, accuracy: accuracy, "alpha mismatch", file: file, line: line)
    }

    // MARK: - 1. Discrete Style Mutation -> Undo -> Redo

    @MainActor
    func testDiscreteStyleMutationUndoAndRedo() {
        let vm = QRCodeViewModel()

        XCTAssertFalse(vm.canUndoStyle)
        XCTAssertFalse(vm.canRedoStyle)
        XCTAssertNil(vm.undoActionName)
        XCTAssertNil(vm.redoActionName)
        XCTAssertFalse(vm.canResetVisualStyle)

        vm.performUndoableStyleMutation(actionName: "Module Style") {
            vm.moduleStyle = .rounded
            vm.finderEyeStyle = .soft
        }

        XCTAssertEqual(vm.moduleStyle, .rounded)
        XCTAssertEqual(vm.finderEyeStyle, .soft)
        XCTAssertTrue(vm.canUndoStyle)
        XCTAssertFalse(vm.canRedoStyle)
        XCTAssertEqual(vm.undoActionName, "Module Style")
        XCTAssertNil(vm.redoActionName)
        XCTAssertTrue(vm.canResetVisualStyle)

        // No-op mutation must not record a duplicate undo entry
        vm.performUndoableStyleMutation(actionName: "No-Op Style") {
            vm.moduleStyle = .rounded
        }
        XCTAssertEqual(vm.styleUndoStack.undoEntries.count, 1)
        XCTAssertEqual(vm.undoActionName, "Module Style")

        // Undo restores original style
        vm.undoStyle()
        XCTAssertEqual(vm.moduleStyle, .sharp)
        XCTAssertEqual(vm.finderEyeStyle, .square)
        XCTAssertFalse(vm.canUndoStyle)
        XCTAssertTrue(vm.canRedoStyle)
        XCTAssertNil(vm.undoActionName)
        XCTAssertEqual(vm.redoActionName, "Module Style")
        XCTAssertFalse(vm.canResetVisualStyle)

        // Redo re-applies mutated style
        vm.redoStyle()
        XCTAssertEqual(vm.moduleStyle, .rounded)
        XCTAssertEqual(vm.finderEyeStyle, .soft)
        XCTAssertTrue(vm.canUndoStyle)
        XCTAssertFalse(vm.canRedoStyle)
        XCTAssertEqual(vm.undoActionName, "Module Style")
        XCTAssertNil(vm.redoActionName)
        XCTAssertTrue(vm.canResetVisualStyle)
    }

    // MARK: - 2. Explicit Slider Transaction Coalescing

    @MainActor
    func testSliderTransactionCoalescesRapidDragUpdatesIntoSingleUndoStep() {
        let vm = QRCodeViewModel()
        let initialScale = vm.centerScale
        XCTAssertEqual(initialScale, 0.20, accuracy: 0.0001)

        vm.beginStyleTransaction(actionName: "Center Mark Size")

        // Simulate 25 rapid slider drag updates across the range
        for step in 1...25 {
            let progress = Double(step) / 25.0
            vm.centerScale = 0.13 + (0.12 * progress) // ends at 0.25
        }

        // Intermediate drag updates must not push entries prior to endStyleTransaction
        XCTAssertEqual(vm.styleUndoStack.undoEntries.count, 0)

        vm.endStyleTransaction()

        XCTAssertEqual(vm.styleUndoStack.undoEntries.count, 1)
        XCTAssertEqual(vm.undoActionName, "Center Mark Size")
        XCTAssertEqual(vm.centerScale, 0.25, accuracy: 0.0001)

        // Single undo restores the exact pre-drag value
        vm.undoStyle()
        XCTAssertEqual(vm.centerScale, initialScale, accuracy: 0.0001)
        XCTAssertFalse(vm.canUndoStyle)
        XCTAssertTrue(vm.canRedoStyle)

        // Single redo restores the final post-drag value
        vm.redoStyle()
        XCTAssertEqual(vm.centerScale, 0.25, accuracy: 0.0001)
        XCTAssertTrue(vm.canUndoStyle)
        XCTAssertFalse(vm.canRedoStyle)
    }

    // MARK: - 3. Time-Windowed ColorPicker Coalescing

    @MainActor
    func testTimeWindowedCoalescedMutationsCollapseSameKeyAndSplitDifferentKeyOrExpiredWindow() {
        let vm = QRCodeViewModel()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let fgStep1 = QRColorRGBA(red: 0.15, green: 0.20, blue: 0.50, alpha: 1.0)
        let fgStep2 = QRColorRGBA(red: 0.25, green: 0.30, blue: 0.60, alpha: 1.0)
        let fgStep3 = QRColorRGBA(red: 0.35, green: 0.40, blue: 0.70, alpha: 1.0)

        // Rapid continuous foreground drag inside 0.75s coalescing window (extending timestamp)
        vm.recordCoalescedStyleMutation(
            key: "foregroundColor",
            actionName: "Foreground Color",
            window: 0.75,
            now: t0
        ) {
            vm.foregroundColor = fgStep1.color
        }

        vm.recordCoalescedStyleMutation(
            key: "foregroundColor",
            actionName: "Foreground Color",
            window: 0.75,
            now: t0.addingTimeInterval(0.30)
        ) {
            vm.foregroundColor = fgStep2.color
        }

        vm.recordCoalescedStyleMutation(
            key: "foregroundColor",
            actionName: "Foreground Color",
            window: 0.75,
            now: t0.addingTimeInterval(0.85) // 0.55s after previous update -> still within 0.75s window
        ) {
            vm.foregroundColor = fgStep3.color
        }

        XCTAssertEqual(vm.styleUndoStack.undoEntries.count, 1)
        XCTAssertEqual(vm.undoActionName, "Foreground Color")

        // Different key within the time window must create a separate 2nd undo step
        let bgStep1 = QRColorRGBA(red: 0.92, green: 0.95, blue: 0.99, alpha: 1.0)
        vm.recordCoalescedStyleMutation(
            key: "backgroundColor",
            actionName: "Background Color",
            window: 0.75,
            now: t0.addingTimeInterval(1.00)
        ) {
            vm.backgroundColor = bgStep1.color
        }

        XCTAssertEqual(vm.styleUndoStack.undoEntries.count, 2)
        XCTAssertEqual(vm.undoActionName, "Background Color")

        // Same key after window expires (> 0.75s) must create a separate 3rd undo step
        let bgStep2 = QRColorRGBA(red: 0.85, green: 0.90, blue: 0.96, alpha: 1.0)
        vm.recordCoalescedStyleMutation(
            key: "backgroundColor",
            actionName: "Background Color",
            window: 0.75,
            now: t0.addingTimeInterval(1.90)
        ) {
            vm.backgroundColor = bgStep2.color
        }

        XCTAssertEqual(vm.styleUndoStack.undoEntries.count, 3)

        // Undo 3 -> restores bgStep1 while keeping fgStep3
        vm.undoStyle()
        assertColorEqual(QRColorRGBA(color: vm.backgroundColor), bgStep1)
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), fgStep3)

        // Undo 2 -> restores default white background while keeping fgStep3
        vm.undoStyle()
        assertColorEqual(QRColorRGBA(color: vm.backgroundColor), .white)
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), fgStep3)

        // Undo 1 -> restores default black foreground
        vm.undoStyle()
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), .black)
        XCTAssertFalse(vm.canUndoStyle)
    }

    // MARK: - 4. Safe, Undoable resetVisualStyle()

    @MainActor
    func testResetVisualStylePreservesPayloadCaptionTextAndCustomCenterMarkAndIsUndoable() {
        let vm = QRCodeViewModel()
        let customLogo = makeSolidLogoImage(width: 48, height: 48, color: .systemTeal)

        vm.inputText = "https://pocketkit.app/power-step-2"
        vm.captionText = "Scan for Studio Demo"
        vm.logo = customLogo
        vm.centerBackingShape = .circle
        vm.centerScale = 0.24
        vm.centerImageFitMode = .fill

        // Custom payload, caption text, and center mark alone do not dirty visual/caption styling
        XCTAssertFalse(vm.canResetVisualStyle)

        let customForeground = QRColorRGBA(red: 0.14, green: 0.26, blue: 0.62, alpha: 1.0)
        let customBackground = QRColorRGBA(red: 0.94, green: 0.96, blue: 1.0, alpha: 1.0)
        let customGradientEnd = QRColorRGBA(red: 0.72, green: 0.18, blue: 0.48, alpha: 1.0)
        let customCaptionColor = QRColorRGBA(red: 0.32, green: 0.12, blue: 0.54, alpha: 1.0)

        vm.performUndoableStyleMutation(actionName: "Custom Theme") {
            vm.foregroundColor = customForeground.color
            vm.backgroundColor = customBackground.color
            vm.isTransparentBackground = true
            vm.useGradient = true
            vm.gradientEndColor = customGradientEnd.color
            vm.gradientDirection = .horizontal
            vm.moduleStyle = .dots
            vm.finderEyeStyle = .circle
            vm.outputDimension = 2048
            vm.margin = 5
            vm.captionPosition = .top
            vm.captionFontStyle = .sfRounded
            vm.captionWeight = .bold
            vm.captionSize = 0.074
            vm.useCustomCaptionColor = true
            vm.captionColor = customCaptionColor.color
        }

        XCTAssertTrue(vm.canResetVisualStyle)

        // Execute undoable visual style reset
        vm.resetVisualStyle()

        // Visual & caption styling reset to defaults
        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), .black)
        assertColorEqual(QRColorRGBA(color: vm.backgroundColor), .white)
        XCTAssertFalse(vm.isTransparentBackground)
        XCTAssertFalse(vm.useGradient)
        XCTAssertEqual(vm.gradientDirection, .diagonal)
        XCTAssertEqual(vm.moduleStyle, .sharp)
        XCTAssertEqual(vm.finderEyeStyle, .square)
        XCTAssertEqual(vm.outputDimension, 1024)
        XCTAssertEqual(vm.margin, 0.0)
        XCTAssertEqual(vm.captionPosition, .bottom)
        XCTAssertEqual(vm.captionFontStyle, .sfPro)
        XCTAssertEqual(vm.captionWeight, .semibold)
        XCTAssertEqual(vm.captionSize, QRStyleOptions.defaultCaptionSize, accuracy: 0.0001)
        XCTAssertFalse(vm.useCustomCaptionColor)
        XCTAssertFalse(vm.canResetVisualStyle)
        XCTAssertEqual(vm.undoActionName, "Reset Style")
        XCTAssertEqual(vm.latestFeedback?.message, "Visual style reset")

        // User payload, caption copy, and custom center mark strictly preserved
        XCTAssertEqual(vm.inputText, "https://pocketkit.app/power-step-2")
        XCTAssertEqual(vm.captionText, "Scan for Studio Demo")
        XCTAssertEqual(vm.centerMarkType, .image)
        XCTAssertTrue(vm.activeCenterImage === customLogo)
        XCTAssertEqual(vm.centerBackingShape, .circle)
        XCTAssertEqual(vm.centerScale, 0.24, accuracy: 0.0001)
        XCTAssertEqual(vm.centerImageFitMode, .fill)

        // Undo immediately restores all custom colors, shapes, and caption styling
        vm.undoStyle()

        assertColorEqual(QRColorRGBA(color: vm.foregroundColor), customForeground)
        assertColorEqual(QRColorRGBA(color: vm.backgroundColor), customBackground)
        XCTAssertTrue(vm.isTransparentBackground)
        XCTAssertTrue(vm.useGradient)
        assertColorEqual(QRColorRGBA(color: vm.gradientEndColor), customGradientEnd)
        XCTAssertEqual(vm.gradientDirection, .horizontal)
        XCTAssertEqual(vm.moduleStyle, .dots)
        XCTAssertEqual(vm.finderEyeStyle, .circle)
        XCTAssertEqual(vm.outputDimension, 2048)
        XCTAssertEqual(vm.margin, 5)
        XCTAssertEqual(vm.captionPosition, .top)
        XCTAssertEqual(vm.captionFontStyle, .sfRounded)
        XCTAssertEqual(vm.captionWeight, .bold)
        XCTAssertEqual(vm.captionSize, 0.074, accuracy: 0.0001)
        XCTAssertTrue(vm.useCustomCaptionColor)
        assertColorEqual(QRColorRGBA(color: vm.captionColor), customCaptionColor)
        XCTAssertTrue(vm.canResetVisualStyle)
        XCTAssertEqual(vm.inputText, "https://pocketkit.app/power-step-2")
        XCTAssertEqual(vm.captionText, "Scan for Studio Demo")
        XCTAssertTrue(vm.activeCenterImage === customLogo)
    }

    // MARK: - 5. Redo Invalidation on New Edit & Max Depth Cap (50)

    @MainActor
    func testNewMutationAfterUndoClearsRedoStackAndHistoryDepthCapsAtFifty() {
        let vm = QRCodeViewModel()

        vm.performUndoableStyleMutation(actionName: "Module Style") {
            vm.moduleStyle = .rounded
        }
        vm.performUndoableStyleMutation(actionName: "Eye Style") {
            vm.finderEyeStyle = .circle
        }

        vm.undoStyle()
        XCTAssertTrue(vm.canRedoStyle)
        XCTAssertEqual(vm.redoActionName, "Eye Style")

        // Performing a new mutation after undo must clear the redo stack
        vm.performUndoableStyleMutation(actionName: "Quiet Zone") {
            vm.margin = 5
        }
        XCTAssertFalse(vm.canRedoStyle)
        XCTAssertNil(vm.redoActionName)

        // Push 60 distinct edits onto a fresh ViewModel and verify depth caps at 50
        let boundedVM = QRCodeViewModel()
        for step in 1...60 {
            let red = Double(step) / 100.0
            boundedVM.performUndoableStyleMutation(actionName: "Step \(step)") {
                boundedVM.foregroundColor = Color(.sRGB, red: red, green: 0.20, blue: 0.30, opacity: 1.0)
            }
        }

        XCTAssertEqual(boundedVM.styleUndoStack.undoEntries.count, QRStyleUndoStack.defaultMaxDepth)
        XCTAssertEqual(boundedVM.styleUndoStack.undoEntries.count, 50)
        XCTAssertEqual(boundedVM.undoActionName, "Step 60")

        for _ in 1...50 {
            XCTAssertTrue(boundedVM.canUndoStyle)
            boundedVM.undoStyle()
        }

        XCTAssertFalse(boundedVM.canUndoStyle)
        // Steps 1...10 were evicted; the oldest retained undo snapshot was the state right before Step 11 (i.e. Step 10)
        assertColorEqual(
            QRColorRGBA(color: boundedVM.foregroundColor),
            QRColorRGBA(red: 0.10, green: 0.20, blue: 0.30, alpha: 1.0)
        )
    }

    // MARK: - 6. Window UndoManager Bridge & Clean Detach

    @MainActor
    func testUndoManagerBridgeSyncsActionsAndScrubsCleanlyOnDetach() {
        let vm = QRCodeViewModel()
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        vm.attachUndoManager(undoManager)

        vm.performUndoableStyleMutation(actionName: "Module Style") {
            vm.moduleStyle = .dots
        }

        XCTAssertTrue(undoManager.canUndo)
        XCTAssertEqual(undoManager.undoActionName, "Module Style")

        // Native ⌘Z via UndoManager
        undoManager.undo()
        XCTAssertEqual(vm.moduleStyle, .sharp)
        XCTAssertFalse(vm.canUndoStyle)
        XCTAssertTrue(vm.canRedoStyle)
        XCTAssertTrue(undoManager.canRedo)
        XCTAssertEqual(undoManager.redoActionName, "Module Style")

        // Native ⇧⌘Z via UndoManager
        undoManager.redo()
        XCTAssertEqual(vm.moduleStyle, .dots)
        XCTAssertTrue(vm.canUndoStyle)
        XCTAssertTrue(undoManager.canUndo)

        // Detaching on view disappear removes window UndoManager actions while retaining ViewModel stack
        vm.detachUndoManager()
        XCTAssertFalse(undoManager.canUndo)
        XCTAssertTrue(vm.canUndoStyle)

        vm.undoStyle()
        XCTAssertEqual(vm.moduleStyle, .sharp)
        XCTAssertFalse(vm.canUndoStyle)
    }
}
