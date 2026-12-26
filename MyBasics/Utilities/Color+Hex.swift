import SwiftUI

extension Color {
    /// Crea un color desde "#RRGGBB", "RRGGBB" o "#RRGGBBAA". Devuelve nil si el formato no es válido.
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let value = UInt64(s, radix: 16) else { return nil }

        let r, g, b, a: Double
        if s.count == 6 {
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        } else {
            r = Double((value >> 24) & 0xFF) / 255
            g = Double((value >> 16) & 0xFF) / 255
            b = Double((value >> 8) & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    /// Color que cambia con el modo claro u oscuro. Los hex son constantes del código.
    init(light: String, dark: String) {
        let light = UIColor(Color(hex: light)!), dark = UIColor(Color(hex: dark)!)
        // UIKit puede resolverlo fuera del hilo principal.
        self.init(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? dark : light })
    }

    /// "#RRGGBB" del color resuelto (útil al crear categorías con un ColorPicker).
    func hexString(in environment: EnvironmentValues = EnvironmentValues()) -> String {
        let c = resolve(in: environment)
        func byte(_ v: Float) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.red), byte(c.green), byte(c.blue))
    }
}
