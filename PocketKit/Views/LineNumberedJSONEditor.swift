import SwiftUI
import AppKit

/// Editable INPUT editor with a 1..N logical-line gutter, viewport-only
/// JSON syntax highlighting (no document-size cutoff), and automatic
/// horizontal-scrolling mode for ultra-long unbroken lines.
struct LineNumberedJSONEditor: NSViewRepresentable {
    @Binding var text: String
    /// When true, only the visible viewport slice is tokenized/colored.
    var highlightJSON: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSView {
        let container = LineNumberedCodeEditorContainerView()

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalRuler = false
        scrollView.rulersVisible = false

        let textView = NSTextView()
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textColor = NSColor.labelColor
        textView.insertionPointColor = NSColor.labelColor
        textView.drawsBackground = false
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 12)
        textView.isEditable = true
        textView.delegate = context.coordinator

        scrollView.documentView = textView

        let gutter = LineNumberGutterView(textView: textView)
        gutter.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(gutter)
        container.addSubview(scrollView)

        let gutterWidth = gutterWidthConstraint(forLineCount: max(1, lineCount(of: text)))
        gutterWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: container.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            gutterWidth,

            scrollView.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.gutterView = gutter
        context.coordinator.gutterWidthConstraint = gutterWidth
        context.coordinator.highlightEnabled = highlightJSON
        context.coordinator.updateLineStarts(for: text)
        context.coordinator.applyLongLineModeIfNeeded()
        context.coordinator.observeScrollAndAppearance()
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let container = nsView as? LineNumberedCodeEditorContainerView,
              let scrollView = container.subviews.first(where: { $0 is NSScrollView }) as? NSScrollView,
              let textView = scrollView.documentView as? NSTextView else { return }

        context.coordinator.highlightEnabled = highlightJSON

        if textView.string != text {
            textView.string = text
            context.coordinator.updateLineStarts(for: text)
            context.coordinator.applyLongLineModeIfNeeded()
            context.coordinator.clearViewportHighlight()
        }
        context.coordinator.applyViewportHighlight(isDark: colorScheme == .dark)
        container.subviews.first(where: { $0 is LineNumberGutterView })?.needsDisplay = true
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    /// `max(44, digits * 8.5 + 18)` so 5–6 digit numbers never clip.
    private func gutterWidthConstraint(forLineCount count: Int) -> NSLayoutConstraint {
        let digits = String(max(1, count)).count
        let width = max(44, CGFloat(digits) * 8.5 + 18)
        return NSLayoutConstraint(
            item: NSLayoutConstraint.self, // placeholder replaced below in makeNSView via identity
            attribute: .width,
            relatedBy: .equal,
            toItem: nil,
            attribute: .notAnAttribute,
            multiplier: 1,
            constant: width
        )
    }

    private func lineCount(of text: String) -> Int {
        text.isEmpty ? 1 : text.utf8.count(where: { $0 == 10 }) + 1
    }

    class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LineNumberedJSONEditor
        weak var textView: NSTextView?
        weak var scrollView: NSScrollView?
        weak var gutterView: LineNumberGutterView? {
            didSet { gutterView?.coordinator = self }
        }
        var gutterWidthConstraint: NSLayoutConstraint?
        var highlightEnabled: Bool = true

        /// Character (UTF-16) offsets where each logical line starts.
        /// `lineStarts[0] == 0`; every `\n` appends the following index.
        var lineStarts: [Int] = [0]
        var maxLineLength: Int = 0
        private var isLongLineMode = false
        private var lastHighlightedRange: NSRange = NSRange(location: NSNotFound, length: 0)
        private var highlightScheduled = false
        private let service = DeveloperToolService.shared

        init(parent: LineNumberedJSONEditor) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func observeScrollAndAppearance() {
            guard let scrollView else { return }
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleBoundsChange),
                name: NSView.boundsDidChangeNotification,
                object: scrollView.contentView
            )
        }

        @objc private func handleBoundsChange() {
            // Coalesce rapid scroll notifications to ~once per runloop turn;
            // highlighting only ever touches the visible slice.
            guard !highlightScheduled else { return }
            highlightScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.textView else { return }
                self.highlightScheduled = false
                let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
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

            // Keep the gutter wide enough for the largest line number.
            let digits = String(max(1, starts.count)).count
            let width = max(44, CGFloat(digits) * 8.5 + 18)
            if let constraint = gutterWidthConstraint, abs(constraint.constant - width) > 0.5 {
                constraint.constant = width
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

        /// `hasLongUnbrokenLine` per spec: any single line > 8,000 chars,
        /// or >40,000 chars with no newline in the first 8,000.
        var hasLongUnbrokenLine: Bool {
            guard let textView else { return false }
            if maxLineLength > 8_000 { return true }
            let text = textView.string
            return text.count > 40_000 && !text.prefix(8_000).contains("\n")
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

        /// Colors only the visible slice padded by ±2,000 characters via
        /// temporary attributes — constant cost regardless of document size.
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

        func textDidChange(_ notification: Notification) {
            if let textView = notification.object as? NSTextView {
                let text = textView.string
                parent.text = text
                updateLineStarts(for: text)
                applyLongLineModeIfNeeded()
                clearViewportHighlight()
                let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                applyViewportHighlight(isDark: isDark)
                gutterView?.needsDisplay = true
            }
        }
    }
}

class LineNumberedCodeEditorContainerView: NSView {
    override var isFlipped: Bool { true }
}

class LineNumberGutterView: NSView {
    weak var textView: NSTextView?
    weak var coordinator: LineNumberedJSONEditor.Coordinator?
    private var borderLayer: CALayer?

    override func layout() {
        super.layout()
        borderLayer?.frame = NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height)
    }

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

        NotificationCenter.default.addObserver(self, selector: #selector(needsDisplayUpdate), name: NSView.boundsDidChangeNotification, object: textView.enclosingScrollView?.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(needsDisplayUpdate), name: NSText.didChangeNotification, object: textView)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc func needsDisplayUpdate() {
        self.needsDisplay = true
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let textView = textView,
              let layoutManager = textView.layoutManager,
              let scrollView = textView.enclosingScrollView else { return }

        NSColor.labelColor.withAlphaComponent(0.025).setFill()
        bounds.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]

        let text = textView.string
        if text.isEmpty {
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

        var lastDrawnLogicalLine = -1

        layoutManager.enumerateLineFragments(forGlyphRange: visibleRange) { [self] rect, _, _, glyphRange, _ in
            let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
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
