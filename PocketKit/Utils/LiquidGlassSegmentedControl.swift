import SwiftUI

/// A reusable segmented control with one persistent sliding glass lens.
///
/// Structure, bottom to top:
/// - `zIndex(0)`: a subtle capsule track plus a single transparent optical
///   droplet `Capsule`. No `.glassEffect` is used: a hand-built translucent
///   fill + inner sheen + specular rim renders crystal-clear on any canvas
///   (no chalky gray/white fill over dark backgrounds).
/// - `zIndex(1)`: the foreground `HStack` of labels. Text is never affected
///   by vibrancy/glass, so it stays razor-sharp, and `.allowsHitTesting(false)`
///   keeps labels from intercepting drags.
///
/// Motion is fully deterministic and zero-jitter: during a drag the lens
/// follows `value.location.x` 1:1 with linear width interpolation between the
/// two bracketing segments. There is NO velocity-based stretching anywhere
/// (trackpad velocity fluctuates and visibly trembles). On release the lens
/// settles onto the selected segment with a spring. Segment frames are
/// measured with `onGeometryChange` inside the named `"glassTrack"` space.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    let label: (Item) -> String

    @Environment(\.colorScheme) private var colorScheme

    /// Measured static frame of every segment, keyed by item, in `"glassTrack"` space.
    @State private var segmentFrames: [Item: CGRect] = [:]
    /// Live cursor x while dragging (`nil` when settled on `selection`).
    @State private var dragX: CGFloat? = nil

    private var settleAnimation: Animation {
        .spring(response: 0.28, dampingFraction: 0.84)
    }

    /// The frame the lens renders at right now:
    /// - settled (`dragX == nil`): the exact measured `CGRect` of `selection`;
    /// - dragging: `centerX` follows the cursor 1:1, width lerp'd between the
    ///   bracketing segments.
    private var pillFrame: CGRect? {
        if let x = dragX {
            return interpolatedFrame(atX: x)?.frame
        }
        return segmentFrames[selection]
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // MARK: Background — track + transparent optical droplet (zIndex 0)

            trackBackground
                .zIndex(0)

            if let frame = pillFrame {
                slidingLens
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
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
        // Animate only the settle (selection changes / drag end). While
        // dragging, `dragX` changes drive the lens directly — no animation.
        .animation(dragX == nil ? settleAnimation : nil, value: pillFrame)
        .gesture(trackGesture)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Background layers

    /// Subtle outer track: near-invisible fill + hairline border.
    private var trackBackground: some View {
        Capsule()
            .fill(Color.white.opacity(0.035))
            .overlay(
                Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            )
    }

    /// Clear tint for the droplet interior, adaptive to appearance so it
    /// reads as glass (not fog) on both dark and light canvases.
    private var lensTint: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.07)
            : Color.white.opacity(0.55)
    }

    /// The transparent optical droplet: clear tint interior, vertical inner
    /// sheen, sharp top-lit specular rim, soft depth shadow.
    private var slidingLens: some View {
        Capsule()
            .fill(lensTint)
            .overlay(innerSheen)
            .overlay(specularRim)
            .shadow(color: Color.black.opacity(0.35), radius: 4, y: 2)
    }

    /// Subtle vertical sheen across the top of the lens interior.
    private var innerSheen: some View {
        Capsule()
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.14),
                        Color.clear,
                        Color.white.opacity(0.04)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
    }

    /// Top-lit specular rim so the droplet's curved edge catches light.
    private var specularRim: some View {
        Capsule()
            .strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.60),
                        Color.white.opacity(0.12),
                        Color.white.opacity(0.28)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.9
            )
    }

    // MARK: - Foreground labels (zIndex 1, never hit-tested)

    /// One segment label. Measurement only — no button, no tap gesture, no
    /// glass — so labels stay crisp and never block or dim under the drag.
    private func segmentLabel(for item: Item) -> some View {
        let isSelected = selection == item
        return Text(label(item))
            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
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
            .accessibilityLabel(label(item))
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Unified click + drag-scrub gesture

    /// One track-level gesture for both clicks and drags. No per-segment
    /// buttons/taps, no velocity anywhere — motion is a pure function of
    /// the cursor's current x.
    private var trackGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("glassTrack"))
            .onChanged { value in
                dragX = value.location.x
                if let target = interpolatedFrame(atX: value.location.x),
                   selection != target.item {
                    selection = target.item
                }
            }
            .onEnded { _ in
                withAnimation(settleAnimation) {
                    dragX = nil
                }
            }
    }

    // MARK: - Deterministic interpolation

    /// Computes the lens frame (and owning item) for cursor position `x`.
    ///
    /// `x` is clamped between the first and last segments' `midX`. The two
    /// neighboring segments bracketing `x` define
    /// `t = (x - left.midX) / max(right.midX - left.midX, 1)`, from which the
    /// width is linearly interpolated; `centerX` is exactly `x` (1:1 cursor
    /// tracking, zero spring oscillation while dragging). The owning item
    /// flips when `x` crosses a segment midpoint, so selection updates
    /// cleanly without the lens snapping ahead of the cursor.
    private func interpolatedFrame(atX x: CGFloat) -> (item: Item, frame: CGRect)? {
        let ordered = items.compactMap { item -> (CGRect, Item)? in
            segmentFrames[item].map { ($0, item) }
        }
        guard !ordered.isEmpty else { return nil }

        let first = ordered.first!.0
        let last = ordered.last!.0
        let clampedX = min(max(x, first.midX), last.midX)

        // Inside (or beyond the ends of) a single segment: use its exact rect.
        if clampedX <= first.midX { return (ordered.first!.1, first) }
        if clampedX >= last.midX { return (ordered.last!.1, last) }

        for index in ordered.indices {
            let left = ordered[index]
            if index + 1 < ordered.count {
                let right = ordered[index + 1]
                if clampedX > left.0.midX && clampedX < right.0.midX {
                    let span = max(right.0.midX - left.0.midX, 1)
                    let t = (clampedX - left.0.midX) / span
                    let width = left.0.width + (right.0.width - left.0.width) * t
                    let height = left.0.height
                    let frame = CGRect(
                        x: clampedX - width / 2,
                        y: left.0.minY,
                        width: width,
                        height: height
                    )
                    let item = t < 0.5 ? left.1 : right.1
                    return (item, frame)
                }
            }
        }

        return (ordered.last!.1, last)
    }
}
