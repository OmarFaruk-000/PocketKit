//
//  ContentView.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/6/26.
//

import SwiftUI
import AppKit

struct ContentView: View {
    @State private var selectedTool: ToolSection? = .qrCode
    @State private var commandTarget: ToolSection?
    @AppStorage("pocketkit.isSidebarHidden") private var isSidebarHidden: Bool = false
    @State private var isPeekingSidebar: Bool = false
    @State private var isFullScreen: Bool = false
    @State private var suppressPeekUntil: Date = .distantPast
    @State private var peekOpenTask: Task<Void, Never>?
    @State private var peekDismissTask: Task<Void, Never>?
    @State private var mouseMonitor: Any?

    private func monitorFullScreenState() {
        if let window = NSApplication.shared.windows.first(where: { $0.isKeyWindow }) {
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            isFullScreen = window.styleMask.contains(.fullScreen)
            NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { _ in
                isFullScreen = true
            }
            NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { _ in
                isFullScreen = false
                peekOpenTask?.cancel()
                peekDismissTask?.cancel()
                isPeekingSidebar = false
            }
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            WindowConfigurator()
            // Main Content
            HStack(spacing: 0) {
                if !isSidebarHidden {
                    SidebarContent()
                }

                // Detail container
                DetailContainer(selectedTool: $selectedTool)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .onAppear {
                mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { event in
                    let hostWindow = NSApplication.shared.windows.first
                    let liveFullScreen = isFullScreen || (hostWindow?.styleMask.contains(.fullScreen) ?? false)

                    if liveFullScreen && isSidebarHidden {
                        let mouseX = event.locationInWindow.x

                        if !isPeekingSidebar {
                            if mouseX >= 0 && mouseX <= 6 && Date() >= suppressPeekUntil {
                                if peekOpenTask == nil {
                                    peekOpenTask = Task {
                                        try? await Task.sleep(for: .milliseconds(260))
                                        guard !Task.isCancelled else { return }
                                        await MainActor.run {
                                            let currentX = hostWindow?.mouseLocationOutsideOfEventStream.x ?? 999
                                            guard currentX >= 0 && currentX <= 6, Date() >= suppressPeekUntil else { peekOpenTask = nil; return }
                                            withAnimation(.easeOut(duration: 0.20)) { isPeekingSidebar = true }
                                            peekOpenTask = nil
                                        }
                                    }
                                }
                            } else if mouseX > 6 {
                                peekOpenTask?.cancel()
                                peekOpenTask = nil
                            }
                        } else {
                            if mouseX >= 0 && mouseX <= 228 {
                                peekDismissTask?.cancel()
                                peekDismissTask = nil
                            } else if mouseX > 228 {
                                if peekDismissTask == nil {
                                    peekDismissTask = Task {
                                        try? await Task.sleep(for: .milliseconds(450))
                                        guard !Task.isCancelled else { return }
                                        await MainActor.run {
                                            let currentX = hostWindow?.mouseLocationOutsideOfEventStream.x ?? 999
                                            guard currentX > 228 else { peekDismissTask = nil; return }
                                            withAnimation(.easeIn(duration: 0.18)) { isPeekingSidebar = false }
                                            peekDismissTask = nil
                                        }
                                    }
                                }
                            }
                        }
                    } else if !liveFullScreen {
                        peekOpenTask?.cancel()
                        peekOpenTask = nil
                        peekDismissTask?.cancel()
                        peekDismissTask = nil
                        if isPeekingSidebar { isPeekingSidebar = false }
                    }
                    return event
                }
            }
            .onDisappear {
                if let monitor = mouseMonitor { NSEvent.removeMonitor(monitor) }
            }

            // Floating sidebar
            if isPeekingSidebar && isFullScreen {
                SidebarContent(isFloating: true)
                    .transition(.move(edge: .leading))
                    .zIndex(10)
                    .shadow(color: .black.opacity(0.22), radius: 14, x: 4, y: 0)
            }

        }
        .onAppear(perform: monitorFullScreenState)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    peekOpenTask?.cancel()
                    peekDismissTask?.cancel()
                    suppressPeekUntil = Date().addingTimeInterval(0.6)

                    if isPeekingSidebar {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isPeekingSidebar = false
                        }
                        isSidebarHidden = true
                    } else {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isSidebarHidden.toggle()
                        }
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .keyboardShortcut("\\", modifiers: .command)
                .help(isSidebarHidden ? "Show Sidebar (⌘\\)" : "Hide Sidebar (⌘\\)")
            }
        }
        .frame(minWidth: 380, minHeight: 440)
        .animation(.easeInOut(duration: 0.18), value: isSidebarHidden)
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
    }

    @ViewBuilder
    private func SidebarContent(isFloating: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AppHeaderView()
                .padding(.horizontal, 16)
                .padding(.top, 52)
                .padding(.bottom, 24)

            VStack(alignment: .leading, spacing: 4) {
                Text("UTILITIES")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 4)

                ForEach(ToolSection.allCases) { tool in
                    SidebarRowView(tool: tool, isSelected: selectedTool == tool) {
                        selectedTool = tool
                    }
                    .padding(.horizontal, 8)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(width: 220)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.all, edges: .top)
        .background(.ultraThinMaterial)
        if !isFloating {
            Divider()
        }
    }

    @ViewBuilder
    private func DetailContainer(selectedTool: Binding<ToolSection?>) -> some View {
        VStack(spacing: 0) {
            // Compact tool switcher
            CompactToolSwitcher(
                selectedTool: selectedTool
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(Divider(), alignment: .bottom)

            if let tool = selectedTool.wrappedValue {
                selectedToolView(tool)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("Select a Tool", systemImage: "macwindow.badge.plus")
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

struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                window.styleMask.insert(.fullSizeContentView)
                window.titlebarAppearsTransparent = true
            }
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct SidebarRowView: View {
    let tool: ToolSection
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: tool.icon)
                    .font(.system(size: 14))
                Text(tool.rawValue)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
            )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Compact Tool Switcher
struct CompactToolSwitcher: View {
    @Binding var selectedTool: ToolSection?

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: $selectedTool) {
                ForEach(ToolSection.allCases) { tool in
                    Text(tool.rawValue).tag(tool as ToolSection?)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 180)
            .labelsHidden()
            .accessibilityLabel("Select utility")

            Spacer()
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
