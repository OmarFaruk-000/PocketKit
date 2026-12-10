import SwiftUI

/// A reusable segmented control with one persistent sliding glass lens.
///
/// Structure, bottom to top:
/// - `zIndex(0)`: a subtle capsule track plus a single transparent optical
///   droplet `Capsule`. No `.glassEffect` is used: a hand-built translucent
///   fill + inner sheen + specular rim renders crystal-clear on any canvas
///   (no chalky gray/white fill over dark backgrounds).
/// - `zIndex(1)`: the foreground `HStack` of labels, optically magnified and
///   brightened as the droplet glides over them.
///
/// Motion is true Liquid Glass droplet physics: a simulation state
/// (`visualX`, `velocityX`, `visualWidth`, `isAnimating`) runs at 120fps via
/// `TimelineView`, integrating an under-damped spring toward the target. The
/// droplet organically stretches along its velocity (spring-filtered — never
/// raw trackpad velocity, which trembles) and rebounds on release. It pauses
/// when settled (`|Δ| < 0.15pt` and `|v| < 1.0`) so idle CPU is 0%.
/// `selection` is committed only on drag end, so the parent view never
/// rebuilds mid-scrub and the glide stays uninterrupted.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    let label: (Item) -> String

    @Environment(\.colorScheme) private var colorScheme

    /// Measured static frame of every segment, keyed by item, in `"glassTrack"` space.
    @State private var segmentFrames: [Item: CGRect] = [:]
    /// Live cursor x while dragging (`nil` once released; `selection` commits then).
    @State private var dragX: CGFloat? = nil
    /// Spring simulation state (120fps, see `simulationStep`).
    @State private var visualX: CGFloat = 0
    @State private var velocityX: CGFloat = 0
    @State private var visualWidth: CGFloat = 0
    @State private var isAnimating: Bool = false
    /// Previous simulation tick, for `dt` computation.
    @State private var lastTick: Date? = nil
    /// Whether the lens has been seeded from a measured selection frame yet.
    @State private var hasSeeded: Bool = false

    private var isDragging: Bool { dragX != nil }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: !isAnimating)) { context in
            controlBody(timelineDate: context.date)
        }
    }

    @ViewBuilder
    private func controlBody(timelineDate: Date) -> some View {
        // Step the simulation for this tick (no-op while paused/settled).
        let _ = simulationStep(now: timelineDate)

        ZStack(alignment: .leading) {
            // MARK: Background — track + transparent optical droplet (zIndex 0)

            trackBackground
                .zIndex(0)

            if let frame = segmentFrames[selection] {
                let targetHeight = frame.height
                // Organic stretch from the spring-filtered velocity only.
                let stretch = min(abs(velocityX) / 950.0, 1.0)
                slidingLens
                    .frame(width: visualWidth, height: targetHeight)
                    .offset(x: visualX - visualWidth / 2, y: frame.minY)
                    .scaleEffect(x: 1.0 + stretch * 0.16, y: 1.0 - stretch * 0.07)
                    .zIndex(0)
            }

            // MARK: Foreground — optically magnified labels (zIndex 1)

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
        .gesture(trackGesture)
        .accessibilityElement(children: .contain)
        .onChange(of: selection) { _, _ in
            // External/keyboard-driven selection change: glide the droplet.
            isAnimating = true
        }
    }

    // MARK: - Spring simulation (120fps)

    /// Advances the under-damped droplet spring by one tick and returns the
    /// (ignored) date, so it can run inline during body evaluation.
    private func simulationStep(now: Date) -> Date {
        guard isAnimating, let selectionFrame = segmentFrames[selection] else {
            lastTick = now
            return now
        }

        // Seed once measurements exist so the first frame is already placed.
        if !hasSeeded {
            hasSeeded = true
            visualX = selectionFrame.midX
            visualWidth = selectionFrame.width
            velocityX = 0
            lastTick = now
            return now
        }

        let dt: CGFloat
        if let lastTick {
            dt = min(now.timeIntervalSince(lastTick), 1.0 / 30.0)
        } else {
            dt = 1.0 / 120.0
        }
        lastTick = now
        guard dt > 0 else { return now }

        let desiredX: CGFloat
        let desiredWidth: CGFloat
        if isDragging, let x = dragX {
            desiredX = clampedToSegmentCenters(x)
            desiredWidth = interpolatedWidth(atX: visualX)
        } else {
            desiredX = selectionFrame.midX
            desiredWidth = selectionFrame.width
        }

        let stiffness: CGFloat = isDragging ? 420 : 310
        let damping: CGFloat = isDragging ? 29 : 23
        let accel = (desiredX - visualX) * stiffness - velocityX * damping
        velocityX += accel * dt
        visualX += velocityX * dt
        visualWidth += (desiredWidth - visualWidth) * min(dt * 24, 1.0)

        // Settled within tolerance and crawling: park the clock (0% idle CPU).
        if !isDragging,
           abs(desiredX - visualX) < 0.15,
           abs(velocityX) < 1.0 {
            visualX = desiredX
            visualWidth = desiredWidth
            velocityX = 0
            isAnimating = false
        }

        return now
    }

    /// Clamps `x` between the first and last segments' centers.
    private func clampedToSegmentCenters(_ x: CGFloat) -> CGFloat {
        guard let first = segmentFrames[items.first!],
              let last = segmentFrames[items.last!] else { return x }
        return min(max(x, first.midX), last.midX)
    }

    /// Width linearly interpolated between neighboring segments whose centers
    /// bracket `x` (exact segment width outside the end centers).
    private func interpolatedWidth(atX x: CGFloat) -> CGFloat {
        let ordered = items.compactMap { item -> CGRect? in segmentFrames[item] }
        guard !ordered.isEmpty else { return visualWidth }
        if x <= ordered.first!.midX { return ordered.first!.width }
        if x >= ordered.last!.midX { return ordered.last!.width }
        for index in ordered.indices where index + 1 < ordered.count {
            let left = ordered[index]
            let right = ordered[index + 1]
            if x > left.midX && x < right.midX {
                let span = max(right.midX - left.midX, 1)
                let t = (x - left.midX) / span
                return left.width + (right.width - left.width) * t
            }
        }
        return ordered.last!.width
    }

    /// Nearest segment to `x` by center distance (commit target on release).
    private func nearestItem(toX x: CGFloat) -> Item? {
        var best: Item?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for item in items {
            guard let frame = segmentFrames[item] else { continue }
            let distance = abs(frame.midX - x)
            if distance < bestDistance {
                bestDistance = distance
                best = item
            }
        }
        return best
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

    // MARK: - Foreground labels (zIndex 1, optically magnified)

    /// One segment label. Measurement only — no button, no tap gesture, no
    /// hit testing — so labels stay crisp, magnify gently as the droplet
    /// refracts over them, and never block the drag.
    @ViewBuilder
    private func segmentLabel(for item: Item) -> some View {
        let isSelected = selection == item
        let rect = segmentFrames[item]
        // Smooth proximity influence of the moving lens over this segment.
        let influence: CGFloat = {
            guard let rect else { return isSelected ? 1 : 0 }
            let reach = max(rect.width * 0.72, 1.0)
            return max(0.0, min(1.0, 1.0 - abs(visualX - rect.midX) / reach))
        }()

        Text(label(item))
            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(Color.primary.opacity(0.55 + influence * 0.45))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Capsule())
            .allowsHitTesting(false)
            .scaleEffect(1.0 + influence * 0.035)
            .onGeometryChange(for: CGRect.self, of: { proxy in
                proxy.frame(in: .named("glassTrack"))
            }, action: { newFrame in
                segmentFrames[item] = newFrame
            })
            .accessibilityLabel(label(item))
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Unified click + drag-scrub gesture

    /// One track-level gesture for both clicks and drags. During the drag
    /// only `dragX` is updated (the external `selection` binding is NOT
    /// mutated, so the parent never rebuilds mid-scrub and stalls the 120fps
    /// glide). On release, the nearest segment is committed and the spring
    /// keeps running until settled.
    private var trackGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("glassTrack"))
            .onChanged { value in
                dragX = value.location.x
                isAnimating = true
            }
            .onEnded { value in
                if let target = nearestItem(toX: value.location.x) {
                    selection = target
                }
                dragX = nil
                isAnimating = true
            }
    }
}
