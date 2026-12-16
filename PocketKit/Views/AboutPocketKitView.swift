//
//  AboutPocketKitView.swift
//  PocketKit
//
//  Native "About PocketKit" window content and menu command.
//

import SwiftUI
import AppKit

/// Reads the marketing version and build number from the bundle's Info.plist.
struct AppVersionInfo: Equatable {
    let version: String
    let build: String

    init(bundle: Bundle = .main) {
        let info = bundle.infoDictionary
        version = info?["CFBundleShortVersionString"] as? String ?? "1.0.1"
        build = info?["CFBundleVersion"] as? String ?? "1"
    }

    var displayString: String { "Version \(version) (\(build))" }
}

/// Ultra-minimalist single-instance About window (280×200 pt).
struct AboutPocketKitView: View {
    static let windowID = "about-pocketkit"
    static let windowSize = CGSize(width: 280, height: 200)

    private let versionInfo = AppVersionInfo()

    private var appIconImage: NSImage {
        NSApp?.applicationIconImage ?? NSImage()
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: appIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            Text("PocketKit")
                .font(.title3.bold())
                .padding(.top, 8)

            Text("Everyday Mac Utilities")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Text(versionInfo.displayString)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 6)

            Text("Copyright © 2026. All rights reserved.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .background(AboutWindowConfigurator())
    }
}

/// Configures the host `NSWindow` of the About panel on `@MainActor`:
/// disables minimize/zoom buttons and places the window at AppKit's native optical center.
private struct AboutWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> AboutWindowConfiguratorView {
        AboutWindowConfiguratorView()
    }

    func updateNSView(_ nsView: AboutWindowConfiguratorView, context: Context) {}
}

private final class AboutWindowConfiguratorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        configure(window)

        Task { @MainActor [weak self] in
            guard let self, let window = self.window else { return }
            self.configure(window)
            window.center()
        }
    }

    private func configure(_ window: NSWindow) {
        window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isEnabled = false
    }
}

/// Replacement for the standard "About PocketKit" menu item. `openWindow(id:)` on a
/// `Window` scene focuses the existing window instead of spawning a duplicate.
struct AboutPocketKitCommandButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About PocketKit") {
            openWindow(id: AboutPocketKitView.windowID)
        }
    }
}

#Preview {
    AboutPocketKitView()
}
