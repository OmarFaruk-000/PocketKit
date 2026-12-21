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

    private var canExportOrPrint: Bool {
        target?.canExportOrPrint ?? false
    }

    private var canResetVisualStyle: Bool {
        target?.canResetVisualStyle ?? false
    }

    var body: some Commands {
        CommandGroup(after: .saveItem) {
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

        CommandGroup(replacing: .printItem) {
            Button("Print QR Code...") {
                target?.printQRCode()
            }
            .keyboardShortcut("p", modifiers: .command)
            .disabled(!canExportOrPrint)
        }

        CommandGroup(after: .pasteboard) {
            Divider()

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

        CommandGroup(after: .sidebar) {
            Divider()

            Button("Show QR History") {
                target?.viewModel?.toggleHistoryPopover()
            }
            .keyboardShortcut("y", modifiers: .command)
            .disabled(target == nil)
        }
    }
}
