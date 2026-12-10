//
//  ContentView.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/6/26.
//

import SwiftUI

struct ContentView: View {
    @State private var selectedTool: ToolSection? = .qrCode
    @State private var commandTarget: ToolSection?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    /// Set when the user taps the sidebar button in the compact switcher, so a
    /// width-driven sync doesn't immediately flip them back to detail-only.
    @State private var manualSidebarOverride = false

    var body: some View {
        GeometryReader { geometry in
            let windowWidth = geometry.size.width
            let isCompact = windowWidth < 680

            NavigationSplitView(columnVisibility: $columnVisibility) {
                // Sidebar
                VStack(alignment: .leading, spacing: 0) {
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
                                    .help("⌘\(tool.shortcutNumber)")
                                }
                            }
                        } header: {
                            Text("UTILITIES")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.secondary)
                        }
                    }
                    .listStyle(.sidebar)
                }
                .frame(minWidth: 190, idealWidth: 215, maxWidth: 250)
            } detail: {
                VStack(spacing: 0) {
                    // Compact tool switcher when sidebar is collapsed
                    // Shown whenever the window is compact OR the sidebar is
                    // collapsed at any width (e.g. restored .detailOnly at
                    // mid-width), so the user can always switch tools / reopen it.
                    if isCompact || columnVisibility == .detailOnly {
                        CompactToolSwitcher(
                            selectedTool: $selectedTool,
                            columnVisibility: $columnVisibility,
                            manualOverride: $manualSidebarOverride
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(nsColor: .windowBackgroundColor))
                        .overlay(Divider(), alignment: .bottom)
                    }

                    if let selectedTool {
                        selectedToolView(selectedTool)
                            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView("Select a Tool", systemImage: "macwindow.badge.plus")
                    }
                }
            }
            .frame(minWidth: 380, minHeight: 440)
            .onChange(of: commandTarget) { _, newValue in
                if let newValue {
                    selectedTool = newValue
                    commandTarget = nil
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("NavigateToTool"))) { notification in
                if let tool = notification.userInfo?["tool"] as? ToolSection {
                    commandTarget = tool
                }
            }
            .onChange(of: geometry.size.width) { _, newWidth in
                let shouldBeCompact = newWidth < 680
                // Growing back to a wide window always restores the sidebar and
                // clears any manual override.
                if !shouldBeCompact { manualSidebarOverride = false }
                // While the user has manually shown the sidebar in a compact
                // window, don't flip them back to detail-only on resize.
                guard !(shouldBeCompact && manualSidebarOverride) else { return }
                if shouldBeCompact != (columnVisibility == .detailOnly) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        columnVisibility = shouldBeCompact ? .detailOnly : .all
                    }
                }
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

// MARK: - Compact Tool Switcher
struct CompactToolSwitcher: View {
    @Binding var selectedTool: ToolSection?
    @Binding var columnVisibility: NavigationSplitViewVisibility
    @Binding var manualOverride: Bool

    var body: some View {
        HStack(spacing: 8) {
            // Show sidebar button
            Button {
                manualOverride = true
                withAnimation(.easeInOut(duration: 0.2)) {
                    columnVisibility = .all
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.primary)
            }
            .buttonStyle(.plain)
            .frame(width: 28, height: 28)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .accessibilityLabel("Show sidebar")

            // Tool picker
            Picker("", selection: Binding(
                get: { selectedTool ?? .qrCode },
                set: { newTool in
                    selectedTool = newTool
                    // Picking a tool dismisses a manually-shown sidebar so the
                    // compact detail fills the window again.
                    if manualOverride {
                        manualOverride = false
                        withAnimation(.easeInOut(duration: 0.2)) {
                            columnVisibility = .detailOnly
                        }
                    }
                }
            )) {
                ForEach(ToolSection.allCases) { tool in
                    Text(tool.rawValue).tag(tool)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 180)
            .labelsHidden()
            .accessibilityLabel("Select utility")

            Spacer()

            // Keyboard shortcut hints (same shortcuts as sidebar tooltips / menu).
            HStack(spacing: 10) {
                ForEach(ToolSection.allCases) { tool in
                    Text("⌘\(tool.shortcutNumber)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary)
                        .help(tool.rawValue)
                }
            }
            .accessibilityHidden(true)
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

#Preview {
    ContentView()
}
