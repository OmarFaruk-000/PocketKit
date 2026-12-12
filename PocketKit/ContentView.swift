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
    @State private var isSidebarHidden: Bool = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            VStack(alignment: .leading, spacing: 0) {
                // Refined App Header
                AppHeaderView()
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 24)

                List(selection: $selectedTool) {
                    Section {
                        ForEach(ToolSection.allCases) { tool in
                            NavigationLink(value: tool) {
                                Label {
                                    Text(tool.rawValue)
                                        .fontWeight(.medium)
                                } icon: {
                                    Image(systemName: tool.icon)
                                        .symbolRenderingMode(.hierarchical)
                                }
                            }
                            .help("⌘\(tool.shortcutNumber)")
                        }
                    } header: {
                        Text("UTILITIES")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                    }
                }
                .listStyle(.sidebar)
            }
            .frame(minWidth: 220)
        } detail: {
            if let selectedTool {
                selectedToolView(selectedTool)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .toolbar {
                        ToolbarItem(placement: .automatic) {
                            Button(action: {
                                withAnimation {
                                    isSidebarHidden.toggle()
                                    columnVisibility = isSidebarHidden ? .detailOnly : .all
                                }
                            }) {
                                Image(systemName: "sidebar.left")
                            }
                            .disabled(false)
                        }
                    }
            } else {
                ContentUnavailableView("Select a Tool", systemImage: "macwindow.badge.plus")
            }
        }
        .toolbar(removing: .sidebarToggle)
        .frame(minWidth: 850, minHeight: 600)
        .background {
            // Invisible buttons for keyboard shortcuts
            Group {
                Button("") { selectedTool = .qrCode }.keyboardShortcut("1", modifiers: .command)
                Button("") { selectedTool = .unitConverter }.keyboardShortcut("2", modifiers: .command)
                Button("") { selectedTool = .textTools }.keyboardShortcut("3", modifiers: .command)
            }
            .opacity(0)
        }
        .onChange(of: isSidebarHidden) { _, newValue in
            withAnimation {
                columnVisibility = newValue ? .detailOnly : .all
            }
        }
    }

    @ViewBuilder
    private func selectedToolView(_ tool: ToolSection) -> some View {
        switch tool {
        case .qrCode:
            QRCodeStudioView()
        case .unitConverter:
            UnitConverterView()
        case .textTools:
            TextToolView()
        }
    }
}

struct AppHeaderView: View {
    var body: some View {
        HStack(spacing: 12) {
            // Gradient Squircle Badge
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentColor, .accentColor.opacity(0.8)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                    .shadow(color: .accentColor.opacity(0.3), radius: 4, x: 0, y: 2)

                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text("PocketKit")
                    .font(.system(size: 16, weight: .bold))
                Text("Zero Dependencies • Offline")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
    }
}

extension ToolSection {
    var shortcutNumber: String {
        switch self {
        case .qrCode: return "1"
        case .unitConverter: return "2"
        case .textTools: return "3"
        }
    }
}

#Preview {
    ContentView()
}
