import SwiftUI

/// A reusable segmented control backed by the native macOS 26+ Liquid Glass
/// APIs: `GlassEffectContainer`, `.glassEffect(.regular.interactive())` and
/// `@Namespace`-scoped `glassEffectID` so the active lens morphs, refracts
/// and glides across segments. Includes proximity hover highlighting and a
/// `DragGesture(minimumDistance: 0)` scrub: hold the mouse down and drag
/// left/right to glide the selection across adjacent segments in real time.
/// Falls back to a translucent capsule on < macOS 26.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    let label: (Item) -> String

    @Namespace private var glassNamespace
    @State private var hoveredItem: Item?
    @State private var segmentFrames: [Item: CGRect] = [:]

    private struct FramePreferenceKey: PreferenceKey {
        static var defaultValue: [AnyHashable: CGRect] { [:] }
        static func reduce(value: inout [AnyHashable: CGRect], nextValue: () -> [AnyHashable: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    private var springAnimation: Animation {
        .spring(response: 0.26, dampingFraction: 0.82)
    }

    var body: some View {
        content
            .animation(springAnimation, value: selection)
            .padding(3)
            .background(trackBackground)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            .coordinateSpace(name: "LiquidGlassTrack")
            .onPreferenceChange(FramePreferenceKey.self) { frames in
                var newDict: [Item: CGRect] = [:]
                for (key, frame) in frames {
                    if let item = items.first(where: { AnyHashable($0) == key }) {
                        newDict[item] = frame
                    }
                }
                segmentFrames = newDict
            }
            .gesture(dragGesture)
    }

    @ViewBuilder
    private var content: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 4) {
                segmentsRow
            }
        } else {
            segmentsRow
        }
    }

    private var segmentsRow: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                segment(for: item)
            }
        }
    }

    @ViewBuilder
    private func segment(for item: Item) -> some View {
        Button {
            withAnimation(springAnimation) { selection = item }
        } label: {
            Text(label(item))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .font(.system(size: 13, weight: selection == item ? .semibold : .regular))
                .foregroundColor(selection == item ? .primary : .secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: FramePreferenceKey.self, value: [AnyHashable(item): geo.frame(in: .named("LiquidGlassTrack"))])
                    }
                }
                .background {
                    if selection == item {
                        activeIndicator
                    }
                }
                .background {
                    if hoveredItem == item && selection != item {
                        Capsule().fill(Color.primary.opacity(0.06))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(springAnimation) {
                if hovering {
                    hoveredItem = item
                } else if hoveredItem == item {
                    hoveredItem = nil
                }
            }
        }
    }

    @ViewBuilder
    private var activeIndicator: some View {
        if #available(macOS 26.0, *) {
            Capsule()
                .glassEffect(.regular.interactive(), in: .capsule)
                .glassEffectID("activeSegment", in: glassNamespace)
        } else {
            Capsule()
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
                .matchedGeometryEffect(id: "activeSegment", in: glassNamespace)
        }
    }

    @ViewBuilder
    private var trackBackground: some View {
        if #available(macOS 26.0, *) {
            Capsule().fill(.ultraThinMaterial)
        } else {
            Capsule().fill(Color.primary.opacity(0.06))
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("LiquidGlassTrack"))
            .onChanged { value in
                guard let closest = item(at: value.location) else { return }
                if selection != closest {
                    withAnimation(springAnimation) { selection = closest }
                }
            }
            .onEnded { value in
                if let closest = item(at: value.location) {
                    withAnimation(springAnimation) { selection = closest }
                }
            }
    }

    private func item(at point: CGPoint) -> Item? {
        for (item, frame) in segmentFrames {
            if frame.contains(point) { return item }
        }
        guard !segmentFrames.isEmpty else { return nil }
        var closestItem: Item?
        var minDist = CGFloat.greatestFiniteMagnitude
        for item in items {
            guard let frame = segmentFrames[item] else { continue }
            let center = CGPoint(x: frame.midX, y: frame.midY)
            let dist = hypot(point.x - center.x, point.y - center.y)
            if dist < minDist { minDist = dist; closestItem = item }
        }
        return closestItem
    }
}
