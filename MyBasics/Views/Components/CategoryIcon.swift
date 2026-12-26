import SwiftUI

/// Ilustración de la categoría sobre un fondo suave de su color. Los íconos sin ilustración
/// se muestran como símbolo blanco sobre el color pleno. Escala con Dynamic Type.
struct CategoryIcon: View {
    let icon: String
    let colorHex: String
    @ScaledMetric private var size: CGFloat

    init(icon: String, colorHex: String, size: CGFloat = 40) {
        self.icon = icon
        self.colorHex = colorHex
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    init(category: Category, size: CGFloat = 40) {
        self.init(icon: category.icon, colorHex: category.colorHex, size: size)
    }

    var body: some View {
        let color = Color(hex: colorHex) ?? .gray
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Group {
            if let kind = Illustration.Kind(categoryIcon: icon) {
                Illustration(kind: kind)
                    .padding(size * 0.12)
                    .frame(width: size, height: size)
                    // Pastel también en modo oscuro: un tono oscuro parecería un marco negro.
                    .background(color.opacity(0.22), in: shape)
                    .background(.white, in: shape)
            } else {
                Image(systemName: icon)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(color, in: shape)
            }
        }
        .accessibilityHidden(true)
    }
}
