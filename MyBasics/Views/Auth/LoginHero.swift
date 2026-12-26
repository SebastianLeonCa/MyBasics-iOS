import SwiftUI

/// Ilustración del inicio de sesión: cosas del día a día con su precio flotando encima.
struct LoginHero: View {
    /// Posición y tamaño en fracciones del ancho disponible (alto = 0.72 del ancho).
    private struct Item: Identifiable {
        let id: Int
        let kind: Illustration.Kind
        let x, y, size: CGFloat
    }

    private struct PriceTag: Identifiable {
        let id: Int
        let price: String
        /// Punto del dibujo que señala, y largo de la línea.
        let x, y, stem: CGFloat
    }

    private let items = [
        Item(id: 0, kind: .house, x: 0.21, y: 0.30, size: 0.34),
        Item(id: 1, kind: .popcorn, x: 0.80, y: 0.33, size: 0.31),
        Item(id: 2, kind: .groceries, x: 0.51, y: 0.33, size: 0.44),
        Item(id: 3, kind: .car, x: 0.75, y: 0.56, size: 0.36),
        Item(id: 4, kind: .bowl, x: 0.30, y: 0.54, size: 0.38),
    ]

    private let tags = [
        PriceTag(id: 0, price: "$1,200", x: 0.19, y: 0.21, stem: 0.07),
        PriceTag(id: 1, price: "$86.40", x: 0.46, y: 0.20, stem: 0.09),
        PriceTag(id: 2, price: "$24.00", x: 0.82, y: 0.24, stem: 0.07),
    ]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                Circle()
                    .fill(Theme.accentFill.opacity(0.28))
                    .frame(width: w * 0.70)
                    .position(x: w * 0.5, y: w * 0.37)
                ForEach(items) { item in
                    Illustration(kind: item.kind)
                        .frame(width: w * item.size)
                        .position(x: w * item.x, y: w * item.y)
                }
                ForEach(tags) { tag in
                    priceTag(tag, width: w)
                        // El borde inferior de la etiqueta queda en el punto señalado.
                        .frame(width: 120, height: 120, alignment: .bottom)
                        .position(x: w * tag.x, y: w * tag.y - 56)
                }
            }
        }
        .aspectRatio(1 / 0.72, contentMode: .fit)
        .dynamicTypeSize(.large)   // es parte del dibujo
        .accessibilityHidden(true)
    }

    private func priceTag(_ tag: PriceTag, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: tag.price)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.surface, in: Capsule())
            Rectangle().fill(Theme.surface).frame(width: 1.5, height: width * tag.stem)
            Circle().fill(Theme.surface).frame(width: 8, height: 8)
                .overlay(Circle().fill(Theme.accentFill).frame(width: 4, height: 4))
        }
    }
}
