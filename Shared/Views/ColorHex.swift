import SwiftUI

#if canImport(AppKit)
import AppKit
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformColor = UIColor
#endif

extension PlatformColor {
    /// Parses `#RRGGBB` or `#RRGGBBAA`.
    convenience init?(hex: String) {
        guard hex.first == "#", let value = UInt64(hex.dropFirst(), radix: 16) else { return nil }
        let digits = hex.count - 1
        guard digits == 6 || digits == 8 else { return nil }
        let rgba = digits == 6 ? value << 8 | 0xFF : value
        self.init(
            red: CGFloat((rgba >> 24) & 0xFF) / 255,
            green: CGFloat((rgba >> 16) & 0xFF) / 255,
            blue: CGFloat((rgba >> 8) & 0xFF) / 255,
            alpha: CGFloat(rgba & 0xFF) / 255
        )
    }

    /// `#RRGGBB`, plus alpha when not opaque.
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #if canImport(AppKit)
        (usingColorSpace(.sRGB) ?? self).getRed(&r, green: &g, blue: &b, alpha: &a)
        #else
        getRed(&r, green: &g, blue: &b, alpha: &a)
        #endif
        func byte(_ c: CGFloat) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        let rgb = String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
        return a < 1 ? rgb + String(format: "%02X", byte(a)) : rgb
    }
}

extension Color {
    init?(hex: String) {
        guard let color = PlatformColor(hex: hex) else { return nil }
        #if canImport(AppKit)
        self.init(nsColor: color)
        #else
        self.init(uiColor: color)
        #endif
    }

    var hexString: String {
        PlatformColor(self).hexString
    }
}

extension Binding where Value == String {
    /// Bridges a hex string setting to a `ColorPicker`.
    func asColor(fallback: Color = .yellow) -> Binding<Color> {
        Binding<Color>(
            get: { Color(hex: wrappedValue) ?? fallback },
            set: { wrappedValue = $0.hexString }
        )
    }
}
