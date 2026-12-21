//
//  PocketKitApp.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/6/26.
//

import SwiftUI

@main
struct PocketKitApp: App {
    init() {
        QRCodeService.cleanupTemporaryShareFiles()
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .frame(minWidth: 1040, minHeight: 730)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                AboutPocketKitCommandButton()
            }
            SidebarCommands()
            QRStudioCommands()
            UnitConverterCommands()
            CommandMenu("Tools") {
                Button("QR Code Studio") {
                    NotificationCenter.default.post(name: Notification.Name("NavigateToTool"), object: nil, userInfo: ["tool": ToolSection.qrCode])
                }.keyboardShortcut("1", modifiers: .command)
                Button("Smart Unit Converter") {
                    NotificationCenter.default.post(name: Notification.Name("NavigateToTool"), object: nil, userInfo: ["tool": ToolSection.unitConverter])
                }.keyboardShortcut("2", modifiers: .command)
                Button("Developer Tools") {
                    NotificationCenter.default.post(name: Notification.Name("NavigateToTool"), object: nil, userInfo: ["tool": ToolSection.textTools])
                }.keyboardShortcut("3", modifiers: .command)
            }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1120, height: 760)

        // Single-instance About window (a `Window` scene never duplicates).
        Window("About PocketKit", id: AboutPocketKitView.windowID) {
            AboutPocketKitView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(UnitPoint(x: 0.5, y: 0.30))
        .windowBackgroundDragBehavior(.enabled)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        MenuBarExtra("PocketKit", systemImage: "wrench.and.screwdriver") {
            MenuBarQuickAccessView()
        }
        .menuBarExtraStyle(.window)
    }
}

private struct QRStudioCommands: Commands {
    @FocusedValue(\.qrStudioCommandTarget) private var target
    @FocusedValue(\.unitConverterCommandTarget) private var unitTarget

    private var canExportOrPrint: Bool {
        target?.canExportOrPrint ?? false
    }

    private var canResetVisualStyle: Bool {
        target?.canResetVisualStyle ?? false
    }

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            if let unitTarget {
                Button("Save Conversion to History") {
                    unitTarget.saveToHistory()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!unitTarget.canSave)
            } else {
                Button("Save QR as PNG...") {
                    target?.savePNG()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!canExportOrPrint)

                Button("Save QR Style Preset...") {
                    target?.viewModel?.presentSavePresetSheet()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(target == nil)

                Divider()

                Button("Batch Export QR Codes...") {
                    target?.viewModel?.presentBatchExportSheet()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(target?.viewModel == nil)
            }
        }

        CommandGroup(replacing: .printItem) {
            Button("Print QR Code...") {
                target?.printQRCode()
            }
            .keyboardShortcut("p", modifiers: .command)
            .disabled(!canExportOrPrint)
        }

        CommandGroup(after: .pasteboard) {
            Divider()

            if let unitTarget {
                Button("Copy Converted Value") {
                    unitTarget.copyResult()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!unitTarget.canCopyResult)

                Button("Copy Conversion Equation") {
                    unitTarget.copyEquation()
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(!unitTarget.canCopyResult)
            } else {
                Button("Copy QR Image") {
                    target?.copyQRImage()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!canExportOrPrint)

                Button("Paste & Decode QR Image") {
                    target?.pasteAndDecodeQRImage()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(target == nil)

                Divider()

                Button("Reset QR Style") {
                    target?.resetVisualStyle()
                }
                .disabled(!canResetVisualStyle)
            }
        }

        CommandGroup(after: .sidebar) {
            Divider()

            if let unitTarget {
                Button("Show Conversion History") {
                    unitTarget.toggleHistory()
                }
                .keyboardShortcut("y", modifiers: .command)
            } else {
                Button("Show QR History") {
                    target?.viewModel?.toggleHistoryPopover()
                }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(target == nil)
            }
        }
    }
}

private struct UnitConverterCommands: Commands {
    @FocusedValue(\.unitConverterCommandTarget) private var unitTarget

    var body: some Commands {
        CommandMenu("Converter") {
            Button("Focus Smart Quick Bar") {
                unitTarget?.focusSmartBar()
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(unitTarget == nil)

            Button("Swap Units") {
                unitTarget?.swapUnits()
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(unitTarget == nil || !(unitTarget?.canSwap ?? false))

            Button("Pin / Unpin Current Pair") {
                unitTarget?.togglePin()
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(unitTarget == nil)

            Divider()

            Button("Show Pinned Pairs") {
                unitTarget?.toggleFavorites()
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(unitTarget == nil)

            Button("Unit Converter Guide") {
                unitTarget?.toggleGuide()
            }
            .keyboardShortcut("g", modifiers: [.command, .option])
            .disabled(unitTarget == nil)

            Divider()

            Button("Undo Conversion") {
                unitTarget?.undo()
            }
            .disabled(unitTarget == nil || !(unitTarget?.canUndo ?? false))

            Button("Redo Conversion") {
                unitTarget?.redo()
            }
            .disabled(unitTarget == nil || !(unitTarget?.canRedo ?? false))
        }
    }
}
