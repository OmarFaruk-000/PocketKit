import SwiftUI

/// A reusable segmented control with a crystal-clear sliding glass lens.
///
/// Structure, bottom to top:
/// - `zIndex(0)`: subtle track + ONE transparent optical-glass `Capsule`
///   positioned deterministically from the measured segment frames, with an
///   organic surface-tension stretch (sinusoidal, peaks between tabs).
/// - `zIndex(1)`: razor-sharp labels, subtly magnified by the passing lens.
///
/// Motion is pure SwiftUI spring physics — no `TimelineView`, no `@State`
/// mutation inside `body`. During a drag the lens frame is a deterministic
/// function of the cursor x (clamped between the first/last segment centers,
/// width interpolated between the bracketing pair, stretch `sin(t·π)`), so
/// it can never freeze; `onEnded` springs it onto the nearest segment.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    let label: (Item) -> String

    @Environment(\.colorScheme) private var colorScheme

    /// Measured static frame of every segment, keyed by item, in `"glassTrack"` space.
    @State private var segmentFrames: [Item: CGRect] = [:]
    /// Cursor x while dragging (`nil` when resting on `selection`).
    @State private var dragLocationX: CGFloat? = nil

    /// Segment frames sorted left-to-right by center.
    private var ordered: [(Item, CGRect)] {
        items.compactMap { item in segmentFrames[item].map { (item, $0) } }
            .sorted { $0.1.midX < $1.1.midX }
    }

    /// Deterministic lens geometry: `centerX`, `width`, `stretchProgress`.
    /// While dragging, `centerX` tracks the cursor 1:1 (clamped between the
    /// first/last segment centers), width lerps between the bracketing pair,
    /// and stretch peaks at `sin(t·π) = 1` halfway between tabs, returning
    /// to `0` at every tab center — zero jitter. At rest it is exactly the
    /// selected segment's measured frame with no stretch.
    private var lensGeometry: (centerX: CGFloat, width: CGFloat, stretchProgress: CGFloat)? {
        let ordered = ordered
        guard !ordered.isEmpty else { return nil }

        if let rawX = dragLocationX {
            let first = ordered.first!.1
            let last = ordered.last!.1
            let x = min(max(rawX, first.midX), last.midX)

            if ordered.count == 1 {
                return (x, first.width, 0)
            }

            for index in ordered.indices where index + 1 < ordered.count {
                let left = ordered[index].1
                let right = ordered[index + 1].1
                if x >= left.midX && x <= right.midX {
                    let t = min(max((x - left.midX) / max(right.midX - left.midX, 1), 0), 1)
                    let width = left.width + (right.width - left.width) * t
                    return (x, width, sin(t * .pi))
                }
            }
            return (x, last.width, 0)
        }

        let target = segmentFrames[selection] ?? ordered.first!.1
        return (target.midX, target.width, 0)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // MARK: Background — track + sliding glass lens (zIndex 0)

            trackBackground
                .zIndex(0)

            if let lens = lensGeometry {
                slidingLens(stretchProgress: lens.stretchProgress)
                    .frame(width: lens.width, height: 24)
                    .scaleEffect(
                        x: 1.0 + lens.stretchProgress * 0.14,
                        y: 1.0 - lens.stretchProgress * 0.06
                    )
                    .position(x: lens.centerX, y: 15)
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
        .contentShape(Capsule())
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

    /// Clear tint for the lens interior, adaptive to appearance so it reads
    /// as clear glass (not fog) on both dark and light canvases.
    private var lensTint: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.08)
            : Color.white.opacity(0.65)
    }

    /// The crystal-clear optical droplet: transparent tint interior, vertical
    /// inner sheen, sharp top-lit specular rim, soft depth shadow.
    private func slidingLens(stretchProgress: CGFloat) -> some View {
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

    // MARK: - Foreground labels (zIndex 1, hit-testing disabled)

    /// One segment label. Measurement only — no button, no tap gesture, no
    /// hit testing — so labels stay crisp, magnify subtly as the lens passes
    /// over them, and never block the drag.
    @ViewBuilder
    private func segmentLabel(for item: Item) -> some View {
        let isSelected = selection == item
        // Proximity of the moving lens center to this segment.
        let influence: CGFloat = {
            guard let rect = segmentFrames[item], let lens = lensGeometry else {
                return isSelected ? 1 : 0
            }
            let reach = max(rect.width * 0.72, 1.0)
            return max(0.0, min(1.0, 1.0 - abs(lens.centerX - rect.midX) / reach))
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
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named("glassTrack"))
            } action: { rect in
                segmentFrames[item] = rect
            }
            .accessibilityLabel(label(item))
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Unified click + drag gesture

    /// One track-level gesture for clicks and drags. `onChanged` only moves
    /// the deterministic lens with a fast interactive spring; `selection`
    /// commits on release to the nearest segment and the lens springs onto it.
    private var trackGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("glassTrack"))
            .onChanged { value in
                withAnimation(.interactiveSpring(response: 0.14, dampingFraction: 0.82)) {
                    dragLocationX = value.location.x
                }
            }
            .onEnded { value in
                let nearest = nearestItem(toX: value.location.x)
                withAnimation(.spring(response: 0.30, dampingFraction: 0.74)) {
                    if let nearest { selection = nearest }
                    dragLocationX = nil
                }
            }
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
}
