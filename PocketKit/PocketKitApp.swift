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
        WindowGroup {
            ContentView()
                .frame(minWidth: 740, minHeight: 540)
        }
        .commands {
            SidebarCommands()
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1120, height: 740)
    }
}
