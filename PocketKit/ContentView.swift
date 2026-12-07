//
//  ContentView.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/6/26.
//

import SwiftUI

enum ToolSection: String, CaseIterable, Identifiable {
    case qrCode = "QR Code Studio"
    case unitConverter = "Unit Converter"
    case textTools = "Developer Tools"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .qrCode: return "qrcode"
        case .unitConverter: return "arrow.left.arrow.right"
        case .textTools: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

struct ContentView: View {
    @State private var selectedTool: ToolSection? = .qrCode

    var body: some View {
        NavigationSplitView {
            List(ToolSection.allCases, selection: $selectedTool) { tool in
                NavigationLink(value: tool) {
                    Label(tool.rawValue, systemImage: tool.icon)
                }
            }
            .navigationTitle("PocketKit")
            .listStyle(.sidebar)
            .frame(minWidth: 200)
        } detail: {
            Group {
                switch selectedTool {
                case .qrCode:
                    QRCodeStudioView()
                case .unitConverter:
                    UnitConverterView()
                case .textTools:
                    TextToolView()
                case .none:
                    ContentUnavailableView("Select a Tool", systemImage: "macwindow.badge.plus")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, minHeight: 520)
        .background {
            Button("") { selectedTool = .qrCode }.keyboardShortcut("1", modifiers: .command).opacity(0)
            Button("") { selectedTool = .unitConverter }.keyboardShortcut("2", modifiers: .command).opacity(0)
            Button("") { selectedTool = .textTools }.keyboardShortcut("3", modifiers: .command).opacity(0)
        }
    }
}

#Preview {
    ContentView()
}
