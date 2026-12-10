//
//  PocketKitApp.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/6/26.
//

import SwiftUI

private struct MinWindowSizeModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(minWidth: 380, minHeight: 440)
    }
}

@main
struct PocketKitApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .modifier(MinWindowSizeModifier())
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1140, height: 740)
        .commands {
            CommandMenu("Utilities") {
                ForEach(ToolSection.allCases) { tool in
                    Button(tool.rawValue) {
                        NotificationCenter.default.post(name: NSNotification.Name("NavigateToTool"), object: nil, userInfo: ["tool": tool])
                    }
                    .keyboardShortcut(KeyEquivalent(Character(tool.shortcutNumber)), modifiers: .command)
                }
            }
        }
    }
}
