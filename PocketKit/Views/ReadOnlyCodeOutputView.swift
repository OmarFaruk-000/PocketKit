import SwiftUI
import AppKit

/// Read-only OUTPUT editor. Holds a plain `String` only — JSON syntax is
/// colored over the visible viewport slice (padded ±2,000 chars) with
/// `NSLayoutManager.addTemporaryAttributes`, so payloads of any size
/// highlight with constant, screen-sized cost and no freeze. Ultra-long
/// unbroken lines switch the container to horizontal scrolling.
struct ReadOnlyCodeOutputView: NSViewRepresentable {
    var plainText: String
    var isHighlightEnabled: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autoresizingMask = [.width, .height]
        scrollView.drawsBackground = false

        let textView = NSTextView()
        textView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.isRichText = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 12)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)

        scrollView.documentView = textView

        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        context.coordinator.highlightEnabled = isHighlightEnabled
        context.coordinator.observeScroll()

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        context.coordinator.highlightEnabled = isHighlightEnabled

        if textView.string != plainText {
            let savedOrigin = nsView.contentView.bounds.origin
            textView.string = plainText
            context.coordinator.clearViewportHighlight()
            context.coordinator.applyLongLineModeIfNeeded()
            if plainText.isEmpty {
                nsView.contentView.scroll(to: .zero)
            } else {
                nsView.contentView.scroll(to: savedOrigin)
            }
        }

        if isHighlightEnabled {
            context.coordinator.applyViewportHighlight(isDark: colorScheme == .dark)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator: NSObject {
        weak var scrollView: NSScrollView?
        weak var textView: NSTextView?
        var highlightEnabled: Bool = true

        private var lastHighlightedRange: NSRange = NSRange(location: NSNotFound, length: 0)
        private var isLongLineMode = false
        private var highlightScheduled = false
        private let service = DeveloperToolService.shared

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func observeScroll() {
            guard let scrollView else { return }
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleBoundsChange),
                name: NSView.boundsDidChangeNotification,
                object: scrollView.contentView
            )
        }

        @objc func handleBoundsChange() {
            // Coalesce rapid scroll notifications to ~once per runloop turn.
            guard !highlightScheduled else { return }
            highlightScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.textView else { return }
                self.highlightScheduled = false
                let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                self.applyViewportHighlight(isDark: isDark)
            }
        }

        /// Spec detection: any line > 8,000 chars, or >40,000 total chars
        /// with no newline in the first 8,000 (e.g. 1 MB+ minified JSON).
        /// Single forward scan with an early exit — cheap even at 10 MB.
        var hasLongUnbrokenLine: Bool {
            guard let text = textView?.string, text.count > 40_000 || text.count > 8_000 else { return false }
            if text.count > 40_000 && !text.prefix(8_000).contains("\n") {
                return true
            }
            var currentLineLength = 0
            for character in text {
                if character == "\n" {
                    currentLineLength = 0
                } else {
                    currentLineLength += 1
                    if currentLineLength > 8_000 { return true }
                }
            }
            return false
        }

        /// Only reconfigures when the mode flips, avoiding repeated
        /// layout invalidation while scrolling/typing.
        func applyLongLineModeIfNeeded() {
            guard let scrollView, let textView, let container = textView.textContainer else { return }
            let wantsLongLine = hasLongUnbrokenLine
            guard wantsLongLine != isLongLineMode else { return }
            isLongLineMode = wantsLongLine

            if wantsLongLine {
                scrollView.hasHorizontalScroller = true
                textView.isHorizontallyResizable = true
                textView.autoresizingMask = []
                container.widthTracksTextView = false
                container.containerSize = NSSize(
                    width: CGFloat.greatestFiniteMagnitude,
                    height: CGFloat.greatestFiniteMagnitude
                )
            } else {
                scrollView.hasHorizontalScroller = false
                textView.isHorizontallyResizable = false
                textView.autoresizingMask = [.width]
                container.widthTracksTextView = true
                container.containerSize = NSSize(
                    width: scrollView.contentSize.width,
                    height: CGFloat.greatestFiniteMagnitude
                )
            }
            textView.needsDisplay = true
        }

        func clearViewportHighlight() {
            guard let textView, let layoutManager = textView.layoutManager else { return }
            if lastHighlightedRange.location != NSNotFound {
                let docRange = NSRange(location: 0, length: (textView.string as NSString).length)
                let safe = NSIntersectionRange(lastHighlightedRange, docRange)
                if safe.length > 0 {
                    layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: safe)
                }
            }
            lastHighlightedRange = NSRange(location: NSNotFound, length: 0)
        }

        func applyViewportHighlight(isDark: Bool) {
            guard highlightEnabled,
                  let textView,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else { return }

            let nsString = textView.string as NSString
            guard nsString.length > 0 else {
                clearViewportHighlight()
                return
            }

            let visibleCharRange = layoutManager.characterRange(forGlyphRange: layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: textContainer), actualGlyphRange: nil)
            let paddedLocation = max(0, visibleCharRange.location - 2_000)
            let paddedEnd = min(nsString.length, visibleCharRange.location + visibleCharRange.length + 2_000)
            let paddedRange = NSRange(location: paddedLocation, length: paddedEnd - paddedLocation)

            if paddedRange == lastHighlightedRange { return }
            clearViewportHighlight()

            let highlights = service.highlightAttributes(
                for: textView.string,
                range: paddedRange,
                isDark: isDark
            )
            for highlight in highlights {
                layoutManager.addTemporaryAttributes(highlight.attributes, forCharacterRange: highlight.range)
            }
            lastHighlightedRange = paddedRange
        }
    }
}
