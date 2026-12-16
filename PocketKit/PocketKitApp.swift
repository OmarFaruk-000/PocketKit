//
//  PocketKitApp.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/6/26.
//

import SwiftUI

@main
struct PocketKitApp: App {
    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .frame(minWidth: 740, minHeight: 540)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                AboutPocketKitCommandButton()
            }
            SidebarCommands()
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
        .defaultSize(width: 1120, height: 740)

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
