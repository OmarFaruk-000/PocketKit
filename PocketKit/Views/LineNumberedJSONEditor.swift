import SwiftUI
import AppKit

/// Editable INPUT editor with a 1..N logical-line gutter, viewport-only
/// JSON syntax highlighting (no document-size cutoff), and automatic
/// horizontal-scrolling mode for ultra-long unbroken lines.
struct LineNumberedJSONEditor: NSViewRepresentable {
    @Binding var text: String
    var isEditable: Bool = true
    /// When true, only the visible viewport slice is tokenized/colored.
    var highlightJSON: Bool = true
    /// Step 4 jump/selection: applied only when the token changes.
    var pendingSelectionToken: Int = 0
    var pendingSelectionRange: NSRange? = nil
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSView {
        let container = EditorContainerView()

        // Use AppKit's factory to get a fully-wired text system.
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalRuler = false
        scrollView.rulersVisible = false
        // autoresizingMask will be handled by container.layout()

        guard let textView = scrollView.documentView as? NSTextView else {
            preconditionFailure("NSTextView.scrollableTextView() must return an NSTextView")
        }
        textView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textColor = NSColor.labelColor
        textView.insertionPointColor = NSColor.labelColor
        textView.drawsBackground = false
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 12)
        textView.isEditable = isEditable
        textView.layoutManager?.allowsNonContiguousLayout = true
        textView.delegate = context.coordinator
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        let gutter = LineNumberGutterView(textView: textView)
        // Use autoresizing, no constraints

        container.gutterView = gutter
        container.scrollView = scrollView
        container.addSubview(gutter)
        container.addSubview(scrollView)

        // Initial layout
        container.gutterWidth = gutterWidth(forLineCount: max(1, lineCount(of: text)))
        container.needsLayout = true

        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.gutterView = gutter
        context.coordinator.containerView = container
        context.coordinator.highlightEnabled = highlightJSON
        context.coordinator.updateLineStarts(for: text)
        context.coordinator.lastAppliedText = text
        context.coordinator.currentByteCount = text.utf8.count
        context.coordinator.applyLongLineModeIfNeeded()
        context.coordinator.observeScrollAndAppearance()
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let container = nsView as? EditorContainerView,
              let scrollView = container.scrollView,
              let textView = scrollView.documentView as? NSTextView else { return }

        context.coordinator.highlightEnabled = highlightJSON
        context.coordinator.parent = self

        let needsUpdate: Bool
        if context.coordinator.lastAppliedText == text {
            needsUpdate = false
        } else if textView.string.utf8.count != text.utf8.count {
            needsUpdate = true
        } else {
            needsUpdate = textView.string != text
        }
        // Read-only when parent says so. Callers pass isEditable=false
        // for the truncated single-line preview; the editor also never
        // propagates an edit back to the binding while read-only.
        textView.isEditable = isEditable

        if needsUpdate {
            // Fix: Clear string first before geometry changes for huge payloads
            let isVeryLarge = text.utf8.count >= 500_000
            if isVeryLarge {
                textView.string = ""
            }

            context.coordinator.updateLineStarts(for: text)
            context.coordinator.lastAppliedText = text
            context.coordinator.currentByteCount = text.utf8.count
            context.coordinator.applyLongLineModeIfNeeded()
            context.coordinator.isProgrammaticUpdate = true
            textView.string = text
            context.coordinator.isProgrammaticUpdate = false
            context.coordinator.clearViewportHighlight()
        }
        // Update gutter width based on coordinator's precomputed line count (no rescan)
        let newGutterWidth = gutterWidth(forLineCount: max(1, context.coordinator.lineStarts.count))
        if abs(container.gutterWidth - newGutterWidth) > 0.5 {
            container.gutterWidth = newGutterWidth
            container.needsLayout = true
        }
        context.coordinator.scheduleViewportHighlight(isDark: colorScheme == .dark)
        container.gutterView?.needsDisplay = true

        // Step 4: explicit jump/selection (match / line / error). Applied
        // only when the token changes so ordinary updates never steal focus.
        if pendingSelectionToken != context.coordinator.lastAppliedSelectionToken {
            context.coordinator.lastAppliedSelectionToken = pendingSelectionToken
            if let range = pendingSelectionRange, range.location != NSNotFound {
                let total = (textView.string as NSString).length
                let safeLoc = min(max(0, range.location), max(0, total))
                let safeLen = min(max(0, range.length), max(0, total - safeLoc))
                guard total > 0 else { return }
                let safe = NSRange(location: safeLoc, length: safeLen)
                textView.setSelectedRange(safe)
                textView.scrollRangeToVisible(safe)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    /// Calculate gutter width for given line count.
    private func gutterWidth(forLineCount count: Int) -> CGFloat {
        let digits = String(max(1, count)).count
        return max(44, CGFloat(digits) * 8.5 + 18)
    }

    private func lineCount(of text: String) -> Int {
        text.isEmpty ? 1 : text.utf8.count(where: { $0 == 10 }) + 1
    }

    private func lineStartsCount(from text: String) -> Int {
        text.isEmpty ? 1 : text.utf8.count(where: { $0 == 10 }) + 1
    }

    class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LineNumberedJSONEditor
        weak var textView: NSTextView?
        weak var scrollView: NSScrollView?
        weak var gutterView: LineNumberGutterView?
        weak var containerView: EditorContainerView? {
            didSet { gutterView?.coordinator = self }
        }
        var highlightEnabled: Bool = true
        nonisolated(unsafe) private var boundsObserver: NSObjectProtocol?
        nonisolated(unsafe) private var textObserver: NSObjectProtocol?

        /// Character (UTF-16) offsets where each logical line starts.
        /// `lineStarts[0] == 0`; every `\n` appends the following index.
        var lineStarts: [Int] = [0]
        var maxLineLength: Int = 0
        var lastAppliedText: String = ""
        var currentByteCount: Int = 0
        private var isLongLineMode = false
        private var lastHighlightedRange: NSRange = NSRange(location: NSNotFound, length: 0)
        private let service = DeveloperToolService.shared

        init(parent: LineNumberedJSONEditor) {
            self.parent = parent
        }

        deinit {
            if let boundsObserver = boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
            }
            if let textObserver = textObserver {
                NotificationCenter.default.removeObserver(textObserver)
            }
        }

        func observeScrollAndAppearance() {
            guard let scrollView else { return }
            boundsObserver = NotificationCenter.default.addObserver(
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

        /// Coalescing async scheduler — see `ReadOnlyCodeOutputView`.
        /// The pass always runs on the next main-queue turn, outside
        /// AppKit's layout cycle; newer requests supersede pending ones.
        private var highlightGeneration = 0

        func scheduleViewportHighlight(isDark: Bool) {
            highlightGeneration += 1
            let generation = highlightGeneration
            DispatchQueue.main.async { [weak self] in
                guard let self, self.highlightGeneration == generation else { return }
                self.applyViewportHighlight(isDark: isDark)
                self.gutterView?.needsDisplay = true
            }
        }

        /// Single O(n) scan producing `lineStarts` + max line length.
        /// Runs on text change (main), never during gutter draw.
        func updateLineStarts(for text: String) {
            var starts: [Int] = [0]
            var maxLen = 0
            var currentLineLen = 0

            for (index, char) in text.utf16.enumerated() {
                currentLineLen += 1
                if char == 10 { // \n
                    starts.append(index + 1)
                    maxLen = max(maxLen, currentLineLen)
                    currentLineLen = 0
                }
            }
            maxLen = max(maxLen, currentLineLen)
            lineStarts = starts
            maxLineLength = maxLen

            // Update gutter width in container view
            let digits = String(max(1, starts.count)).count
            let width = max(44, CGFloat(digits) * 8.5 + 18)
            if let container = containerView, abs(container.gutterWidth - width) > 0.5 {
                container.gutterWidth = width
                container.needsLayout = true
            }
            gutterView?.needsDisplay = true
        }

        /// 1-based logical line for a character index — O(log N) binary search.
        func logicalLine(forCharIndex idx: Int) -> Int {
            var low = 0
            var high = lineStarts.count - 1
            while low <= high {
                let mid = (low + high) / 2
                if lineStarts[mid] <= idx {
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }
            return max(1, low)
        }

        /// Horizontal-scroll mode when doc >= 1 MB OR any line > 10,000 chars.
        var hasLongUnbrokenLine: Bool {
            if currentByteCount >= 1_000_000 { return true }
            if maxLineLength > 10_000 { return true }
            return false
        }
        /// Highlighting is viewport-only for ALL sizes; disabled only when
        /// a line intersecting the padded visible range exceeds 10,000 chars
        /// (checked per-pass in applyViewportHighlight, not via size cutoff).
        var shouldDisableHighlighting: Bool { false }
        var documentRevision: Int = 0
        var isProgrammaticUpdate: Bool = false
        var lastAppliedSelectionToken: Int = 0
        /// True if any line intersecting `range` exceeds 10,000 UTF-16 chars.
        func rangeHasOverlongLine(_ range: NSRange) -> Bool {
            let ns = (lastAppliedText as NSString)
            let safe = NSIntersectionRange(range, NSRange(location: 0, length: ns.length))
            guard safe.location != NSNotFound, safe.length > 0 else { return maxLineLength > 10_000 }
            let lineRange = ns.lineRange(for: safe)
            var loc = lineRange.location
            let end = NSMaxRange(lineRange)
            while loc < end {
                let lr = ns.lineRange(for: NSRange(location: loc, length: 0))
                if lr.length > 10_000 { return true }
                loc = NSMaxRange(lr)
                // lineRange includes trailing newline; avoid infinite loop
                if lr.length == 0 { break }
            }
            return false
        }

        /// Switches between wrapped and horizontal-scroll container modes.
        /// Only reconfigures when the mode actually flips, so typing in a
        /// long-line document never triggers layout-invalidation storms.
        func applyLongLineModeIfNeeded() {
            guard let textView, let scrollView, let container = textView.textContainer else { return }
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
            gutterView?.needsDisplay = true
        }

        func clearViewportHighlight() {
            // Called from updateNSView / textDidChange (mid-layout risk) —
            // never touch the layout manager synchronously there. Defer
            // the clear; applyViewportHighlight re-validates lengths.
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

        /// Colors only the visible slice padded by ±2,000 characters via
        /// temporary attributes — constant cost regardless of document size.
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

            let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: textContainer)
            guard visibleGlyphRange.location != NSNotFound, visibleGlyphRange.length > 0 else { return }

            let rawCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)
            guard rawCharRange.location != NSNotFound, rawCharRange.length > 0 else { return }

            let visibleCharRange = NSIntersectionRange(rawCharRange, NSRange(location: 0, length: totalLength))
            guard visibleCharRange.location != NSNotFound, visibleCharRange.length > 0 else { return }

            let paddedLocation = max(0, visibleCharRange.location - 4_000)
            let paddedEnd = min(totalLength, visibleCharRange.location + visibleCharRange.length + 4_000)
            let rawPaddedRange = NSRange(location: paddedLocation, length: paddedEnd - paddedLocation)
            let snapped = (textView.string as NSString).lineRange(for: rawPaddedRange)
            let paddedRange = NSIntersectionRange(snapped, NSRange(location: 0, length: totalLength))
            guard paddedRange.location != NSNotFound, paddedRange.length > 0 else { return }

            // Disable highlighting only when a visible (padded) line exceeds 10k chars
            if rangeHasOverlongLine(paddedRange) {
                if lastHighlightedRange.location != NSNotFound {
                    let safe = NSIntersectionRange(lastHighlightedRange, NSRange(location: 0, length: totalLength))
                    if safe.location != NSNotFound, safe.length > 0 {
                        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: safe)
                    }
                    lastHighlightedRange = NSRange(location: NSNotFound, length: 0)
                }
                return
            }

            if paddedRange == lastHighlightedRange { return }

            // Synchronous clear is safe here (async context) and clamped.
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

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate else { return }
            if let textView = notification.object as? NSTextView {
                guard textView.isEditable else { return }
                documentRevision += 1
                let text = textView.string
                parent.text = text
                lastAppliedText = text
                currentByteCount = text.utf8.count
                updateLineStarts(for: text)
                applyLongLineModeIfNeeded()
                clearViewportHighlight()
                let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                scheduleViewportHighlight(isDark: isDark)
                gutterView?.needsDisplay = true
            }
        }
    }
}

/// Container view that manually layouts gutter + scrollView in `layout()`,
/// avoiding ALL NSLayoutConstraint objects and NSInvalidArgumentException risk.
final class EditorContainerView: NSView {
    var gutterView: LineNumberGutterView?
    var scrollView: NSScrollView?
    var gutterWidth: CGFloat = 44

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let w = max(0, gutterWidth)
        gutterView?.frame = NSRect(x: 0, y: 0, width: w, height: bounds.height)
        let sw = max(0, bounds.width - w)
        scrollView?.frame = NSRect(x: w, y: 0, width: sw, height: bounds.height)
    }
}

class LineNumberGutterView: NSView {
    weak var textView: NSTextView?
    weak var coordinator: LineNumberedJSONEditor.Coordinator?
    private var borderLayer: CALayer?

    override func layout() {
        super.layout()
        borderLayer?.frame = NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height)
    }

    nonisolated(unsafe) private var boundsObserver: NSObjectProtocol?
    nonisolated(unsafe) private var textObserver: NSObjectProtocol?

    init(textView: NSTextView) {
        self.textView = textView
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.025).cgColor

        let border = CALayer()
        border.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        border.frame = NSRect(x: 39, y: 0, width: 1, height: 10000)
        self.layer?.addSublayer(border)
        self.borderLayer = border

        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: textView.enclosingScrollView?.contentView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.needsDisplay = true
            }
        }

        textObserver = NotificationCenter.default.addObserver(
            forName: NSText.didChangeNotification,
            object: textView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.needsDisplay = true
            }
        }
    }

    deinit {
        if let boundsObserver = boundsObserver {
            NotificationCenter.default.removeObserver(boundsObserver)
        }
        if let textObserver = textObserver {
            NotificationCenter.default.removeObserver(textObserver)
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }


    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard bounds.width > 1, bounds.height > 1,
              let textView = textView, textView.bounds.width > 1,
              let textStorage = textView.textStorage, textStorage.length > 0,
              let layoutManager = textView.layoutManager,
              let scrollView = textView.enclosingScrollView else { return }

        let textLength = (textView.string as NSString).length
        guard textLength > 0, textStorage.length == textLength else { return }

        NSColor.labelColor.withAlphaComponent(0.025).setFill()
        bounds.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor.usingColorSpace(.sRGB) ?? NSColor.secondaryLabelColor
        ]

        let text = textView.string
        if text.isEmpty || layoutManager.numberOfGlyphs == 0 {
            let label = "1" as NSString
            let size = label.size(withAttributes: attrs)
            let y = textView.textContainerInset.height
            label.draw(at: NSPoint(x: bounds.width - size.width - 8, y: y), withAttributes: attrs)
            return
        }

        // Visible glyphs only — never force full-document layout.
        let visibleRect = textView.visibleRect
        let textContainerOrigin = textView.textContainerOrigin
        let contentMinY = scrollView.contentView.bounds.minY

        guard let textContainer = textView.textContainer else { return }
        let visibleRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        guard visibleRange.location != NSNotFound, visibleRange.length > 0 else { return }

        var lastDrawnLogicalLine = -1

        layoutManager.enumerateLineFragments(forGlyphRange: visibleRange) { [self] rect, _, _, glyphRange, _ in
            guard glyphRange.location != NSNotFound else { return }
            let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            guard charRange.location != NSNotFound else { return }
            let logicalLine = self.coordinator?.logicalLine(forCharIndex: charRange.location) ?? 1

            // Draw once per logical line; wrapped continuations stay blank.
            guard logicalLine != lastDrawnLogicalLine else { return }
            lastDrawnLogicalLine = logicalLine

            let y = rect.minY + textContainerOrigin.y - contentMinY
            let lineNumString = "\(logicalLine)" as NSString
            let size = lineNumString.size(withAttributes: attrs)
            let drawY = y + (rect.height - size.height) / 2
            lineNumString.draw(
                at: NSPoint(x: bounds.width - size.width - 8, y: drawY),
                withAttributes: attrs
            )
        }
    }
}
