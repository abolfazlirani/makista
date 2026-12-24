import SwiftUI

extension View {
    /// Liquid Glass where macOS has it, frosted glass before.
    @ViewBuilder func glass(_ radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape).overlay(shape.strokeBorder(.white.opacity(0.15)))
        }
    }
}
