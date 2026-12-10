import SwiftUI

/// A reusable segmented control with one persistent sliding glass pill.
///
/// Structure, bottom to top:
/// - `zIndex(0)`: a single `Capsule` whose frame is interpolated between
///   segment rects. On macOS 26+ it carries the Liquid Glass effect; below
///   that it falls back to a translucent material capsule.
/// - `zIndex(1)`: the foreground `HStack` of labels. Text is never given a
///   glass effect, so it stays razor-sharp with zero vibrancy dimming.
///
/// There are no per-segment `Button`s or tap gestures (those would block
/// dragging). One track-level `DragGesture(minimumDistance: 0)` handles both
/// clicks and drag-scrubbing: while dragging, the pill glides with the cursor
/// (width interpolated, clamped to the track) and selection updates as the
/// cursor crosses segment bounds; on release it settles with an interactive
/// spring. Segment frames are measured with `onGeometryChange` inside the
/// named `"glassTrack"` coordinate space.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    let label: (Item) -> String

    @Namespace private var glassNamespace

    /// Measured frame of every segment, keyed by item, in `"glassTrack"` space.
    @State private var segmentFrames: [Item: CGRect] = [:]
    /// Pill frame while a drag is in flight; `nil` when settled on `selection`.
    @State private var dragFrame: CGRect?
    @State private var hoveredItem: Item?
    @State private var dragVelocity: CGFloat = 0
    @State private var lastDragX: CGFloat = 0

    private var settleAnimation: Animation {
        .spring(response: 0.28, dampingFraction: 0.72)
    }

    /// The frame the sliding pill should render at right now.
    private var pillFrame: CGRect? {
        if let dragFrame { return dragFrame }
        return segmentFrames[selection]
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // MARK: Background — track + single persistent sliding glass pill (zIndex 0)

            trackBackground
                .zIndex(0)

            if let frame = pillFrame {
                slidingPill
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .scaleEffect(
                        x: dragFrame != nil ? 1.0 + min(abs(dragVelocity) * 0.0004, 0.14) : 1.0,
                        y: dragFrame != nil ? 1.0 - min(abs(dragVelocity) * 0.0002, 0.06) : 1.0
                    )
                    .zIndex(0)
            }

            // MARK: Foreground — razor-sharp labels (zIndex 1)

            HStack(spacing: 2) {
                ForEach(items) { item in
                    segmentLabel(for: item)
                }
            }
            .zIndex(1)
        }
        .padding(3)
        .frame(height: 30) // Lock to compact pill dimensions — prevents giant oval bug
        .fixedSize(horizontal: true, vertical: true)
        .coordinateSpace(name: "glassTrack")
        .animation(dragFrame == nil ? settleAnimation : nil, value: pillFrame)
        .gesture(trackGesture)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Layers

    /// Subtle capsule track behind everything.
    @ViewBuilder
    private var trackBackground: some View {
        Capsule()
            .fill(.ultraThinMaterial)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    /// The ONE persistent glass lens. It is positioned/sized by `pillFrame`
    /// and animated by the `selection`/`dragFrame` animation above, so it
    /// glides continuously — including following the cursor mid-drag.
    @ViewBuilder
    private var slidingPill: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 4) {
                Capsule()
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("activeSegment", in: glassNamespace)
                    .overlay(specularBorder)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(specularBorder)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
    }

    /// Top-lit specular edge so the lens catches light on dark surfaces.
    private var specularBorder: some View {
        Capsule()
            .strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.45), .white.opacity(0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
    }

    /// Foreground label for one segment. Measurement only — no button, no
    /// tap gesture, and never a glass effect, so text is never dimmed.
    /// `allowsHitTesting(false)` ensures labels NEVER intercept drag gestures.
    private func segmentLabel(for item: Item) -> some View {
        let isSelected = selection == item
        return Text(label(item))
            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(
                isSelected
                    ? Color.primary
                    : (hoveredItem == item ? Color.primary.opacity(0.88) : Color.secondary)
            )
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 28)
            .contentShape(Capsule())
            .allowsHitTesting(false)
            .onGeometryChange(for: CGRect.self, of: { proxy in
                proxy.frame(in: .named("glassTrack"))
            }, action: { newFrame in
                segmentFrames[item] = newFrame
            })
            .onHover { hovering in
                if hovering {
                    hoveredItem = item
                } else if hoveredItem == item {
                    hoveredItem = nil
                }
            }
            .accessibilityLabel(label(item))
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Unified click + drag-scrub gesture (zero gesture blocking)

    private var trackGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("glassTrack"))
            .onChanged { value in
                let delta = value.location.x - lastDragX
                dragVelocity = delta
                lastDragX = value.location.x
                scrub(to: value.location.x)
            }
            .onEnded { value in
                // Covers both a plain click (translation.width < 3) and a
                // drag release: settle cleanly onto the target segment.
                scrub(to: value.location.x)
                withAnimation(settleAnimation) {
                    dragFrame = nil
                    dragVelocity = 0
                    lastDragX = 0
                }
            }
    }

    /// Glides the pill with the cursor and updates selection in real time.
    private func scrub(to x: CGFloat) {
        guard let target = interpolatedFrame(atX: x) else { return }
        dragFrame = target.frame

        if selection != target.item {
            // No explicit animation here: the pill is driven by `dragFrame`,
            // which follows the cursor directly (see `.animation` in body).
            selection = target.item
        }
    }

    /// Interpolates the pill frame for cursor position `x`: within a segment
    /// the frame is that segment's rect; between adjacent segments the
    /// origin and width lerp across the gap. Clamped to the track bounds.
    private func interpolatedFrame(atX x: CGFloat) -> (item: Item, frame: CGRect)? {
        let ordered = items.compactMap { item -> (CGRect, Item)? in
            segmentFrames[item].map { ($0, item) }
        }
        guard !ordered.isEmpty else { return nil }

        let trackMinX = ordered.first!.0.minX
        let trackMaxX = ordered.last!.0.maxX
        let clampedX = min(max(x, trackMinX), trackMaxX)

        // Inside a segment (or past either end): snap to that segment's rect.
        if clampedX <= ordered.first!.0.maxX {
            let first = ordered.first!
            return (first.1, first.0)
        }
        if clampedX >= ordered.last!.0.minX {
            let last = ordered.last!
            return (last.1, last.0)
        }

        for index in ordered.indices {
            let current = ordered[index]
            if clampedX >= current.0.minX && clampedX <= current.0.maxX {
                return (current.1, current.0)
            }
            // In the gap between `current` and the next segment: interpolate.
            if index + 1 < ordered.count {
                let next = ordered[index + 1]
                if clampedX > current.0.maxX && clampedX < next.0.minX {
                    let gap = next.0.minX - current.0.maxX
                    let t = gap > 0 ? (clampedX - current.0.maxX) / gap : 0
                    let minX = current.0.minX + (next.0.minX - current.0.minX) * t
                    let width = current.0.width + (next.0.width - current.0.width) * t
                    let frame = CGRect(
                        x: minX,
                        y: current.0.minY,
                        width: width,
                        height: current.0.height
                    )
                    let item = t < 0.5 ? current.1 : next.1
                    return (item, frame)
                }
            }
        }

        let last = ordered.last!
        return (last.1, last.0)
    }
}
