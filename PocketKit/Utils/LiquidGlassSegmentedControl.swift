import SwiftUI

/// A reusable segmented control backed by SwiftUI's native `Picker`.
///
/// Uses `.tabs` picker style on macOS 27+ for the native Liquid Glass tab capsule
/// and press-and-drag optical lens, falling back to `.segmented` on macOS 14–26.
struct LiquidGlassSegmentedControl<Item: Hashable & Identifiable>: View {
    @Binding var selection: Item
    let items: [Item]
    var controlSize: ControlSize = .large
    let label: (Item) -> String

    var body: some View {
        picker
            .labelsHidden()
            .controlSize(controlSize)
    }

    @ViewBuilder
    private var picker: some View {
        let basePicker = Picker("", selection: $selection) {
            ForEach(items) { item in
                Text(label(item))
                    .tag(item)
            }
        }

        if #available(macOS 27.0, *) {
            basePicker.pickerStyle(.tabs)
        } else {
            basePicker.pickerStyle(.segmented)
        }
    }
}
