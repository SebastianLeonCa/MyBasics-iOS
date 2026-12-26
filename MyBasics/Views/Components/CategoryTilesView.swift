import SwiftUI

/// Categorías del mes en tarjetas horizontales: ilustración, monto y %. Tocar una la resalta en el gráfico.
struct CategoryTilesView: View {
    let totals: [CategoryTotal]
    let selectedCategoryId: UUID?
    let onSelect: (UUID?) -> Void
    @Environment(\.currency) private var currency

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(totals) { tile($0).id($0.categoryId) }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
            .onChange(of: selectedCategoryId) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func tile(_ item: CategoryTotal) -> some View {
        let isSelected = item.categoryId == selectedCategoryId
        return Button {
            onSelect(item.categoryId)
        } label: {
            VStack(spacing: 6) {
                CategoryIcon(icon: item.icon, colorHex: item.colorHex, size: 52)
                Text(verbatim: item.name)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Text(CurrencyFormatter.string(fromCents: item.amountCents, currency: currency))
                    .font(Theme.amount(.subheadline, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    // Une la tarjeta con su sector del gráfico.
                    Circle().fill(Color(hex: item.colorHex) ?? .gray).frame(width: 7, height: 7)
                    Text(item.share.formatted(.percent.precision(.fractionLength(0))))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(width: 108)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.accentFill, lineWidth: 2)
                }
            }
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
