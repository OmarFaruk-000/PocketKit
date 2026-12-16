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
        // Use AppKit's factory to get a fully-wired text system.
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autoresizingMask = [.width, .height]
        scrollView.drawsBackground = false

        guard let textView = scrollView.documentView as? NSTextView else {
            preconditionFailure("NSTextView.scrollableTextView() must return an NSTextView")
        }
        textView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.isRichText = false
        textView.isEditable = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.layoutManager?.allowsNonContiguousLayout = true
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 12)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]

        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        context.coordinator.highlightEnabled = isHighlightEnabled
        context.coordinator.observeScroll()

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }

        // 1. Enable Non-Contiguous Layout
        textView.layoutManager?.allowsNonContiguousLayout = true

        context.coordinator.highlightEnabled = isHighlightEnabled

        let needsUpdate: Bool
        if context.coordinator.lastAppliedText == plainText {
            needsUpdate = false
        } else {
            // Quick length check before full compare
            if textView.string.utf8.count != plainText.utf8.count {
                needsUpdate = true
            } else {
                needsUpdate = textView.string != plainText
            }
        }

        if needsUpdate {
            // 2. Fix: Clear string first before geometry changes for huge payloads
            let isVeryLarge = plainText.utf8.count >= 500_000
            if isVeryLarge {
                textView.string = ""
            }

            let savedOrigin = nsView.contentView.bounds.origin
            // Set long-line mode BEFORE assigning huge string to avoid wrap layout of 5-10MB single line
            context.coordinator.computeStats(for: plainText)
            context.coordinator.lastAppliedText = plainText

            // Force horizontal-scroll container first if needed
            context.coordinator.applyLongLineModeIfNeeded(forText: plainText)

            textView.string = plainText
            context.coordinator.clearViewportHighlight()
            context.coordinator.applyLongLineModeIfNeeded(forText: plainText)

            if plainText.isEmpty {
                nsView.contentView.scroll(to: .zero)
            } else {
                nsView.contentView.scroll(to: savedOrigin)
            }
        }

        if isHighlightEnabled && !context.coordinator.shouldDisableHighlighting {
            // Never mutate layout-manager state synchronously inside
            // updateNSView: AppKit may be mid-layout, and touching
            // temporary attributes then can abort (EXC_BREAKPOINT).
            context.coordinator.scheduleViewportHighlight(isDark: colorScheme == .dark)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator: NSObject {
        weak var scrollView: NSScrollView?
        weak var textView: NSTextView?
        var highlightEnabled: Bool = true
        nonisolated(unsafe) private var scrollObserver: NSObjectProtocol?

        private var lastHighlightedRange: NSRange = NSRange(location: NSNotFound, length: 0)
        private var isLongLineMode = false
        private let service = DeveloperToolService.shared
        var lastAppliedText: String = ""
        var lastAppliedHash: Int = 0
        var currentByteCount: Int = 0
        var currentMaxLineLength: Int = 0

        deinit {
            if let scrollObserver = scrollObserver {
                NotificationCenter.default.removeObserver(scrollObserver)
            }
        }

        func observeScroll() {
            guard let scrollView else { return }
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleBoundsChange()
                }
            }
        }

        private func handleBoundsChange() {
            guard let textView else { return }
            let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            scheduleViewportHighlight(isDark: isDark)
        }

        /// Coalescing async scheduler: collapses a burst of scroll /
        /// updateNSView triggers into one highlight pass that runs on
        /// the next main-queue turn — safely outside AppKit's layout
        /// cycle. A generation counter drops passes superseded by a
        /// newer request while one is already pending.
        private var highlightGeneration = 0

        func scheduleViewportHighlight(isDark: Bool) {
            highlightGeneration += 1
            let generation = highlightGeneration
            DispatchQueue.main.async { [weak self] in
                guard let self, self.highlightGeneration == generation else { return }
                self.applyViewportHighlight(isDark: isDark)
            }
        }

        /// Spec detection: any line > 8,000 chars, or >40,000 total chars
        /// with no newline in the first 8,000 (e.g. 1 MB+ minified JSON).
        /// Single forward scan with an early exit — cheap even at 10 MB.
        var hasLongUnbrokenLine: Bool {
            if currentByteCount >= 1_000_000 { return true }
            if currentMaxLineLength > 10_000 { return true }
            return false
        }
        var shouldDisableHighlighting: Bool { false }
        func rangeHasOverlongLine(_ range: NSRange, in text: String) -> Bool {
            let ns = text as NSString
            let safe = NSIntersectionRange(range, NSRange(location: 0, length: ns.length))
            guard safe.location != NSNotFound, safe.length > 0 else { return currentMaxLineLength > 10_000 }
            let lineRange = ns.lineRange(for: safe)
            var loc = lineRange.location
            let end = NSMaxRange(lineRange)
            while loc < end {
                let lr = ns.lineRange(for: NSRange(location: loc, length: 0))
                if lr.length > 10_000 { return true }
                if lr.length == 0 { break }
                loc = NSMaxRange(lr)
            }
            return false
        }
        func computeStats(for text: String) {
            var maxLen = 0
            var cur = 0
            var bytes = 0
            for b in text.utf8 {
                bytes += 1
                if b == 10 { maxLen = max(maxLen, cur); cur = 0 } else { cur += 1 }
            }
            maxLen = max(maxLen, cur)
            currentMaxLineLength = maxLen
            currentByteCount = bytes
        }

        /// Only reconfigures when the mode flips, avoiding repeated
        /// layout invalidation while scrolling/typing.
        func applyLongLineModeIfNeeded(forText text: String? = nil) {
            guard let scrollView, let textView, let container = textView.textContainer else { return }
            if let text { computeStats(for: text) }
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
            // Called from updateNSView (mid-layout risk) — never touch the
            // layout manager synchronously there. Defer the clear to the
            // next main-queue turn; applyViewportHighlight re-validates
            // against the then-current text length, so a stale clear is
            // clamped to a no-op if the document already changed.
            let staleRange = lastHighlightedRange
            lastHighlightedRange = NSRange(location: NSNotFound, length: 0)
            guard staleRange.location != NSNotFound else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.textView,
                      let layoutManager = textView.layoutManager,
                      let textStorage = textView.textStorage else { return }
                let totalLength = textStorage.length
                guard totalLength > 0 else { return }
                let safeRange = NSIntersectionRange(staleRange, NSRange(location: 0, length: totalLength))
                guard safeRange.location != NSNotFound, safeRange.length > 0 else { return }
                layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: safeRange)
            }
        }

        func applyViewportHighlight(isDark: Bool) {
            if shouldDisableHighlighting { return }
            guard highlightEnabled,
                  let textView,
                  let textStorage = textView.textStorage,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else { return }

            let totalLength = textStorage.length
            guard totalLength > 0 else { return }

            // Extra guard: window must be non-nil and bounds positive.
            guard textView.window != nil, textView.bounds.width > 1 else { return }

            // Visible glyphs → characters. On empty/unlaid-out text the
            // glyph range is NSNotFound/empty — bail instead of feeding
            // it to characterRange(forGlyphRange:) (NSRangeException).
            let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: textContainer)
            guard visibleGlyphRange.location != NSNotFound, visibleGlyphRange.length > 0 else { return }

            let rawCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)
            guard rawCharRange.location != NSNotFound, rawCharRange.length > 0 else { return }

            let visibleCharRange = NSIntersectionRange(rawCharRange, NSRange(location: 0, length: totalLength))
            guard visibleCharRange.location != NSNotFound, visibleCharRange.length > 0 else { return }

            let paddedLocation = max(0, visibleCharRange.location - 4_000)
            let paddedEnd = min(totalLength, visibleCharRange.location + visibleCharRange.length + 4_000)
            let rawPaddedRange = NSRange(location: paddedLocation, length: paddedEnd - paddedLocation)
            let paddedRange = NSIntersectionRange(rawPaddedRange, NSRange(location: 0, length: totalLength))
            guard paddedRange.location != NSNotFound, paddedRange.length > 0 else { return }

            if paddedRange == lastHighlightedRange { return }

            // Remove previous pass synchronously: safe here because this
            // method only runs from the coalesced async scheduler (never
            // mid-layout), and the range is clamped to the live length.
            if lastHighlightedRange.location != NSNotFound {
                let safe = NSIntersectionRange(lastHighlightedRange, NSRange(location: 0, length: totalLength))
                if safe.location != NSNotFound, safe.length > 0 {
                    layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: safe)
                }
                lastHighlightedRange = NSRange(location: NSNotFound, length: 0)
            }

            layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: paddedRange)
            textView.textColor = NSColor.labelColor

            let nsString = textView.string as NSString
            let slice = nsString.substring(with: paddedRange)
            let localRange = NSRange(location: 0, length: (slice as NSString).length)
            let highlights = service.highlightAttributes(
                for: slice,
                range: localRange,
                isDark: isDark
            )
            for highlight in highlights {
                let shiftedRange = NSRange(
                    location: highlight.range.location + paddedRange.location,
                    length: highlight.range.length
                )
                guard shiftedRange.location != NSNotFound,
                      shiftedRange.length > 0,
                      NSMaxRange(shiftedRange) <= totalLength else { continue }
                layoutManager.addTemporaryAttributes(highlight.attributes, forCharacterRange: shiftedRange)
            }
            lastHighlightedRange = paddedRange
        }
    }
}