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
/// One track-level `DragGesture` handles clicks and drag-scrubbing. While dragging,
/// the pill glides with the cursor (width interpolated, clamped to the track)
/// with a subtle liquid stretch effect. On release, it settles with an
/// interactive spring. Segment frames are measured with `onGeometryChange`
/// inside the named `"glassTrack"` coordinate space.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    let label: (Item) -> String

    @Namespace private var glassNamespace

    /// Measured frame of every segment, keyed by item, in `"glassTrack"` space.
    @State private var segmentFrames: [Item: CGRect] = [:]
    /// Pill frame during active drag (x-center + width); `nil` when settled.
    @State private var liveDragX: CGFloat? = nil
    @State private var dragStretchX: CGFloat = 1.0
    @State private var hoveredItem: Item?

    private var settleAnimation: Animation {
        .spring(response: 0.30, dampingFraction: 0.72)
    }

    private var pillFrame: CGRect? {
        if let liveX = liveDragX {
            return interpolatedFrame(atX: liveX)?.frame
        }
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
                        x: liveDragX != nil ? dragStretchX : 1.0,
                        y: liveDragX != nil ? 2.0 - dragStretchX : 1.0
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
        .frame(height: 30)
        .fixedSize(horizontal: true, vertical: true)
        .coordinateSpace(name: "glassTrack")
        .animation(liveDragX == nil ? settleAnimation : .interactiveSpring(response: 0.12, dampingFraction: 0.86), value: liveDragX)
        .animation(liveDragX == nil ? settleAnimation : nil, value: dragStretchX)
        .gesture(trackGesture)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Layers

    /// Subtle capsule track behind everything.
    private var trackBackground: some View {
        Capsule()
            .fill(Color.primary.opacity(0.05))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
    }

    /// The ONE persistent glass lens.
    @ViewBuilder
    private var slidingPill: some View {
        if #available(macOS 26.0, *) {
            Capsule()
                .glassEffect(.clear.interactive(), in: .capsule)
                .overlay(specularBorder)
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(specularBorder)
        }
    }

    /// Specular rim for the glass pill.
    private var specularBorder: some View {
        Capsule()
            .strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.55), .white.opacity(0.08), .white.opacity(0.24)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.85
            )
    }

    /// Foreground label for one segment. Measurement only — no button/tap,
    /// so labels never block drag gestures.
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
            .contentShape(Capsule())
            .allowsHitTesting(false)
            .onGeometryChange(for: CGRect.self, of: { proxy in
                proxy.frame(in: .named("glassTrack"))
            }, action: { newFrame in
                segmentFrames[item] = newFrame
            })
            .onHover { hovering in
                hoveredItem = hovering ? item : nil
            }
            .accessibilityLabel(label(item))
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Unified click + drag-scrub gesture

    private var trackGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("glassTrack"))
            .onChanged { value in
                liveDragX = value.location.x
                dragStretchX = 1.0 + min(abs(value.velocity.width) * 0.00022, 0.11)

                if let target = interpolatedFrame(atX: value.location.x), selection != target.item {
                    selection = target.item
                }
            }
            .onEnded { _ in
                withAnimation(settleAnimation) {
                    liveDragX = nil
                    dragStretchX = 1.0
                }
            }
    }

    /// Interpolates the pill frame/item for cursor position `x`.
    private func interpolatedFrame(atX x: CGFloat) -> (item: Item, frame: CGRect)? {
        let ordered = items.compactMap { item -> (CGRect, Item)? in
            segmentFrames[item].map { ($0, item) }
        }
        guard !ordered.isEmpty else { return nil }

        let trackMinX = ordered.first!.0.minX
        let trackMaxX = ordered.last!.0.maxX
        let clampedX = min(max(x, trackMinX), trackMaxX)

        for index in ordered.indices {
            let current = ordered[index]
            // Inside segment:
            if clampedX >= current.0.minX && clampedX <= current.0.maxX {
                return (current.1, current.0)
            }
            // Between segments: interpolate.
            if index + 1 < ordered.count {
                let next = ordered[index + 1]
                if clampedX > current.0.maxX && clampedX < next.0.minX {
                    let gap = next.0.minX - current.0.maxX
                    let t = gap > 0 ? (clampedX - current.0.maxX) / gap : 0
                    let minX = current.0.minX + (next.0.minX - current.0.minX) * t
                    let width = current.0.width + (next.0.width - current.0.width) * t
                    let frame = CGRect(x: minX, y: current.0.minY, width: width, height: current.0.height)
                    return (t < 0.5 ? current.1 : next.1, frame)
                }
            }
        }
        return (ordered.last!.1, ordered.last!.0)
    }
}
