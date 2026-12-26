import SwiftUI

/// Sistema de diseño de MyBasics, en modo claro y oscuro.
/// Fondo crema (o carbón), tarjetas planas sin borde, acento durazno y barra inferior oscura.
enum Theme {
    // Superficies
    static let background = Color(light: "#F4F1EA", dark: "#151514")
    static let surface = Color(light: "#FFFFFF", dark: "#20201E")
    static let surfaceRaised = Color(light: "#EBE7DD", dark: "#2E2E2B")
    static let stroke = Color(light: "#E2DDD1", dark: "#343431")

    // Acento. `accent` es para texto e íconos; `accentFill`, para rellenos con `onAccent` encima.
    static let accent = Color(light: "#A9490F", dark: "#FFA36C")
    static let accentFill = Color(light: "#FFA36C", dark: "#FFA36C")
    static let onAccent = Color(light: "#242423", dark: "#1C1512")

    // Botón principal: carbón en claro, durazno en oscuro.
    static let primaryFill = Color(light: "#242423", dark: "#FFA36C")
    static let onPrimary = Color(light: "#FFFFFF", dark: "#1C1512")

    // Barra inferior: oscura en ambos modos.
    static let bar = Color(light: "#242423", dark: "#262624")
    static let barItem = Color(light: "#B9B6AE", dark: "#A3A19B")
    static let barAccent = Color(light: "#FFA36C", dark: "#FFA36C")

    // Texto
    static let textSecondary = Color(light: "#66635C", dark: "#A9A7A1")
    static let textTertiary = Color(light: "#827E75", dark: "#85837D")

    // Estados
    static let positive = Color(light: "#0B7A5C", dark: "#3DDC97")
    static let negative = Color(light: "#B4233C", dark: "#FF7D8A")

    static let cornerRadius: CGFloat = 22
    static let rowCornerRadius: CGFloat = 16

    /// Montos y totales: con dígitos de ancho fijo.
    static func amount(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        .system(style, weight: weight).monospacedDigit()
    }
}

/// Fondo de pantalla.
struct ThemedBackground: View {
    var body: some View {
        Theme.background
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

extension View {
    /// Para List/Form: oculta el fondo del sistema y usa el del tema.
    func themedScreen() -> some View {
        scrollContentBackground(.hidden)
            .background(ThemedBackground())
            .toolbarBackground(Theme.background.opacity(0.92), for: .navigationBar)
    }

    /// Fondo de las filas de una sección de List/Form.
    func themedRows() -> some View {
        listRowBackground(Theme.surface)
            .listRowSeparatorTint(Theme.stroke)
    }

    /// Botón relleno de acento (estados vacíos y de error).
    func accentButton() -> some View {
        buttonStyle(.borderedProminent)
            .tint(Theme.accentFill)
            .foregroundStyle(Theme.onAccent)
    }

    /// Tarjeta independiente (fuera de una List).
    func card(padding: CGFloat = 16, cornerRadius: CGFloat = Theme.cornerRadius) -> some View {
        self.padding(padding)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Selector segmentado tipo píldora, con la opción activa deslizándose (matchedGeometryEffect).
struct PillPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    Motion.animate(.snappy) { selection = option }
                } label: {
                    Text(verbatim: title(option))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(isSelected ? Theme.onAccent : Theme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Theme.accentFill)
                                    .matchedGeometryEffect(id: "pill", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.surfaceRaised, in: Capsule())
        .sensoryFeedback(.selection, trigger: selection)
    }
}
