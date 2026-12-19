import SwiftUI

struct AdaptiveBorderColor: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
    }
}

struct AdaptiveCardBackground: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
    }
}
