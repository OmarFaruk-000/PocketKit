//
//  ClickOutsideFocusDismissal.swift
//  PocketKit
//
//  Memory-safe macOS local mouse-down monitor that dismisses active text-field
//  focus rings when clicking non-text areas of the window while returning
//  every NSEvent unmodified so interactive controls respond on the first click.
//

import SwiftUI
import AppKit

/// Lifecycle-managed local event monitor that resigns first responder when the
/// user clicks outside text-editing controls inside a macOS window.
@MainActor
final class ClickOutsideFocusDismissalController {
    nonisolated(unsafe) private var eventMonitor: Any?

    func start() {
        guard eventMonitor == nil else { return }

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard Thread.isMainThread else { return event }
            MainActor.assumeIsolated {
                Self.handleLeftMouseDown(event)
            }
            return event
        }
    }

    func stop() {
        guard let monitor = eventMonitor else { return }
        NSEvent.removeMonitor(monitor)
        eventMonitor = nil
    }

    deinit {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private static func handleLeftMouseDown(_ event: NSEvent) {
        guard let window = event.window else { return }

        // Keep popover-internal clicks (e.g., Country/Region search bar padding
        // or search icon) from prematurely blurring the popover's search field.
        let windowClassName = NSStringFromClass(type(of: window))
        if windowClassName.contains("Popover") {
            return
        }

        guard isTextInputResponder(window.firstResponder) else { return }

        let hitView: NSView?
        if let contentView = window.contentView {
            let pointInSuperview: NSPoint
            if let superview = contentView.superview {
                pointInSuperview = superview.convert(event.locationInWindow, from: nil)
            } else {
                pointInSuperview = event.locationInWindow
            }
            hitView = contentView.hitTest(pointInSuperview)
        } else {
            hitView = nil
        }

        guard !isInsideTextEditingControl(hitView) else { return }

        window.makeFirstResponder(nil)
    }

    private static func isTextInputResponder(_ responder: NSResponder?) -> Bool {
        responder is NSTextView || responder is NSTextField || responder is NSText
    }

    private static func isInsideTextEditingControl(_ view: NSView?) -> Bool {
        var current = view
        while let candidate = current {
            if candidate is NSTextView || candidate is NSText {
                return true
            }
            if candidate is NSSearchField || candidate is NSSecureTextField {
                return true
            }
            if let textField = candidate as? NSTextField,
               textField.isEditable || textField.isSelectable {
                return true
            }
            if let control = candidate as? NSControl,
               control.currentEditor() != nil {
                return true
            }
            if let scrollView = candidate as? NSScrollView,
               scrollView.documentView is NSTextView {
                return true
            }
            current = candidate.superview
        }
        return false
    }
}

private struct ClickOutsideFocusDismissalModifier: ViewModifier {
    @State private var controller = ClickOutsideFocusDismissalController()

    func body(content: Content) -> some View {
        content
            .onAppear {
                controller.start()
            }
            .onDisappear {
                controller.stop()
            }
    }
}

extension View {
    /// Installs a lightweight macOS local mouse-down monitor that clears text
    /// input focus rings when clicking outside text-editing controls.
    func dismissTextFocusOnOutsideClick() -> some View {
        modifier(ClickOutsideFocusDismissalModifier())
    }
}
