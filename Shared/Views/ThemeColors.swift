import SwiftUI

/// Colours from an outside theme (utheme on Mac). `nil` in the environment means the system's
/// own colours, exactly as without a theme.
struct ThemeColors: Equatable {
    var isDark: Bool
    var background: Color
    var foreground: Color
    var muted: Color
    var accent: Color
    var red: Color
    var green: Color
    var yellow: Color
    /// Mixes of `background` into `accent` for the stats heatmap, from "near zero" to "most".
    var ramp: [Color]
    /// Empty heatmap cells: a little foreground over the background.
    var empty: Color
}

extension EnvironmentValues {
    @Entry var themeColors: ThemeColors?
}

extension View {
    /// Draws the view in `colors`: background, text (secondary text is a lighter foreground) and
    /// control tint. With `nil` it renders exactly as without this modifier. The modifiers are
    /// the same either way, so switching a theme on or off keeps the views' state.
    func themed(_ colors: ThemeColors?) -> some View {
        foregroundStyle(colors.map { AnyShapeStyle($0.foreground) } ?? AnyShapeStyle(.foreground))
            .tint(colors?.accent)
            .scrollContentBackground(colors == nil ? .automatic : .hidden)
            .background(colors?.background ?? .clear)
            .environment(\.themeColors, colors)
    }
}
