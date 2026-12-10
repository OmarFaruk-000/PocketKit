import SwiftUI

/// A reusable segmented control with 120fps physics-based sliding glass lens.
///
/// Structure, bottom to top:
/// - `zIndex(0)`: track + a single transparent optical droplet `Capsule` lens.
///   No `.glassEffect` fill; uses tint + sheen + rim to look like clear glass.
/// - `zIndex(1)`: the foreground `HStack` of labels. Text is never given a
///   glass effect, stays razor-sharp, and magnifies based on proximity to the lens.
///
/// Motion uses a 120fps spring simulation for organic liquid movement.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    let label: (Item) -> String

    @Environment(\.colorScheme) private var colorScheme

    /// Measured static frame of every segment, keyed by item, in `"glassTrack"` space.
    @State private var segmentFrames: [Item: CGRect] = [:]
    /// Cursor x while dragging (`nil` when settled).
    @State private var dragX: CGFloat? = nil

    /// Physics state for 120fps spring animation.
    @State private var visualX: CGFloat = 0
    @State private var velocityX: CGFloat = 0
    @State private var visualWidth: CGFloat = 0
    @State private var isAnimating = false
    @State private var lastDate: Date? = nil

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: !isAnimating)) { context in
            let _ = stepPhysics(now: context.date)
            ZStack(alignment: .leading) {
                trackBackground.zIndex(0)

                slidingLens
                    .frame(width: visualWidth, height: 30)
                    .offset(x: visualX - visualWidth / 2, y: 0)
                    .scaleEffect(
                        x: 1.0 + min(abs(velocityX) / 950.0, 1.0) * 0.16,
                        y: 1.0 - min(abs(velocityX) / 950.0, 1.0) * 0.07
                    )
                    .zIndex(0)

                HStack(spacing: 2) {
                    ForEach(items) { item in
                        segmentLabel(for: item)
                    }
                }
                .zIndex(1)
            }
        }
        .padding(3)
        .frame(height: 30)
        .fixedSize(horizontal: true, vertical: true)
        .coordinateSpace(name: "glassTrack")
        .gesture(trackGesture)
        .accessibilityElement(children: .contain)
        .onChange(of: selection) { _, _ in isAnimating = true }
    }

    // MARK: - Physics Integration (120fps Spring)

    /// Advances the spring simulation. Called from the `TimelineView` tick.
    private func stepPhysics(now: Date) -> Date {
        guard let dt = physicsDelta(now: now) else { return now }
        guard !items.isEmpty,
              let first = segmentFrames[items.first!] ?? segmentFrames[selection],
              let last = segmentFrames[items.last!] ?? segmentFrames[selection]
        else { return now }

        // If not seeded yet, snap to selection
        if visualWidth == 0, let sel = segmentFrames[selection] {
            visualX = sel.midX
            visualWidth = sel.width
            return now
        }

        // Determine targets
        let desiredX: CGFloat
        let desiredWidth: CGFloat
        let stiffness: CGFloat
        let damping: CGFloat

        if let dx = dragX {
            let clampedX = min(max(dx, first.midX), last.midX)
            desiredX = clampedX
            desiredWidth = interpolatedWidth(atX: visualX)
            stiffness = 420
            damping = 29
        } else {
            let selFrame = segmentFrames[selection] ?? first
            desiredX = selFrame.midX
            desiredWidth = selFrame.width
            stiffness = 310
            damping = 23
        }

        // Spring integration (semi-implicit Euler)
        let accel = (desiredX - visualX) * stiffness - velocityX * damping
        velocityX += accel * dt
        visualX += velocityX * dt
        visualWidth += (desiredWidth - visualWidth) * min(dt * 24, 1.0)

        // Settle check (only when not dragging)
        if dragX == nil && abs(desiredX - visualX) < 0.15 && abs(velocityX) < 1.0 {
            visualX = desiredX
            visualWidth = desiredWidth
            velocityX = 0
            isAnimating = false
        }

        return now
    }

    private func physicsDelta(now: Date) -> CGFloat? {
        defer { lastDate = now }
        guard let last = lastDate else { return 1.0 / 120.0 }
        let raw = now.timeIntervalSince(last)
        guard raw > 0 else { return nil }
        return min(raw, 1.0 / 30.0)
    }

    private func interpolatedWidth(atX x: CGFloat) -> CGFloat {
        let ordered = items.compactMap { segmentFrames[$0] }
        guard let l = ordered.first, let r = ordered.last else { return visualWidth }
        let clampedX = min(max(x, l.midX), r.midX)
        for i in 0..<ordered.count - 1 {
            let left = ordered[i], right = ordered[i+1]
            if clampedX >= left.midX && clampedX <= right.midX {
                let t = (clampedX - left.midX) / max(right.midX - left.midX, 1)
                return left.width + (right.width - left.width) * t
            }
        }
        return ordered.last!.width
    }

    // MARK: - Background Layers

    private var trackBackground: some View {
        Capsule()
            .fill(Color.white.opacity(0.035))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
    }

    private var slidingLens: some View {
        Capsule()
            .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.55))
            .overlay(
                Capsule().fill(LinearGradient(
                    colors: [Color.white.opacity(0.14), Color.clear, Color.white.opacity(0.04)],
                    startPoint: .top, endPoint: .bottom
                ))
            )
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.60), Color.white.opacity(0.12), Color.white.opacity(0.28)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 0.9
                )
            )
            .shadow(color: Color.black.opacity(0.35), radius: 4, y: 2)
    }

    // MARK: - Foreground Labels

    private func segmentLabel(for item: Item) -> some View {
        let isSelected = selection == item
        let frame = segmentFrames[item]
        let influence = frame.map { f in
            max(0.0, min(1.0, 1.0 - abs(visualX - f.midX) / max(f.width * 0.72, 1.0)))
        } ?? 0

        return Text(label(item))
            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(Color.primary.opacity(0.55 + influence * 0.45))
            .scaleEffect(1.0 + influence * 0.035)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Capsule())
            .allowsHitTesting(false)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("glassTrack")) }, action: { newFrame in
                segmentFrames[item] = newFrame
                if visualWidth == 0 && item == selection {
                    visualX = newFrame.midX
                    visualWidth = newFrame.width
                }
            })
            .accessibilityLabel(label(item))
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Gesture Handling

    private var trackGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("glassTrack"))
            .onChanged { value in
                dragX = value.location.x
                if !isAnimating { isAnimating = true }
                // During drag, selection is only committed on release to
                // keep the 120fps physics uninterrupted. However, if the
                // user taps (minimal movement), we still commit onChanged
                // via onEnded below. We do NOT mutate selection here.
            }
            .onEnded { value in
                if let target = nearestItem(atX: value.location.x) {
                    selection = target
                }
                dragX = nil
                isAnimating = true
            }
    }

    private func nearestItem(atX x: CGFloat) -> Item? {
        items.min(by: { a, b in
            let da = abs((segmentFrames[a]?.midX ?? 0) - x)
            let db = abs((segmentFrames[b]?.midX ?? 0) - x)
            return da < db
        })
    }
}
