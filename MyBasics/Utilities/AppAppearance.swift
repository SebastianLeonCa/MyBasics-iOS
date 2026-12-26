import SwiftUI

/// Modo de la app, elegido en Ajustes. Se guarda en el dispositivo
/// y no depende del modo del iPhone.
enum AppAppearance: String, CaseIterable, Identifiable {
    case light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .light: String(localized: "Claro")
        case .dark: String(localized: "Oscuro")
        }
    }

    var colorScheme: ColorScheme {
        switch self {
        case .light: .light
        case .dark: .dark
        }
    }
}
