import SwiftUI

/// Editar los próximos cobros de una suscripción y ver o borrar los anteriores.
struct SubscriptionDetailView: View {
    @State var viewModel: SubscriptionDetailViewModel
    let onDelete: () -> Void
    let onReactivate: () -> Void

    @State private var pendingDelete: Expense?
    @Environment(\.dismiss) private var dismiss

    private var subscription: Subscription { viewModel.subscription }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if subscription.isActive {
                        editSection
                        if !viewModel.shares.isEmpty { sharesSection }
                    }
                    chargesSection
                    Section {
                        if subscription.isActive {
                            Button("Eliminar suscripción", role: .destructive, action: onDelete)
                                .foregroundStyle(.red)
                        } else {
                            Button("Reactivar suscripción", action: onReactivate)
                        }
                    } footer: {
                        if !subscription.isActive {
                            Text("Volverá a cobrarse el próximo día \(subscription.chargeDay). No se cobran los meses que pasaron.")
                        }
                    }
                }
                .themedRows()
            }
            .navigationTitle(subscription.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .themedScreen()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
                if subscription.isActive {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Guardar") {
                            Task { if await viewModel.save() { dismiss() } }
                        }
                        .fontWeight(.semibold)
                        .disabled(!viewModel.canSave)
                    }
                }
            }
            .task { await viewModel.loadCharges() }
            .errorAlert($viewModel.alert)
            .deleteChargeAlert($pendingDelete, isSubscriptionActive: { _ in subscription.isActive }) { charge, cancelling in
                Task {
                    if await viewModel.delete(charge, cancelling: cancelling), cancelling { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Theme.background)
        .presentationCornerRadius(28)
    }

    private var editSection: some View {
        Section {
            TextField("Nombre", text: $viewModel.name)
                .submitLabel(.done)
            HStack(spacing: 4) {
                Text("Monto")
                Spacer()
                Text(CurrencyFormatter.symbol(for: viewModel.currency))
                    .foregroundStyle(Theme.textSecondary)
                TextField("0", text: Binding(
                    get: { viewModel.amountText }, set: { viewModel.setAmountText($0) }))
                    .keyboardType(viewModel.usesDecimals ? .decimalPad : .numberPad)
                    .multilineTextAlignment(.trailing)
                    .fixedSize()
                    .accessibilityLabel("Monto")
            }
            PillPicker(options: ExpenseKind.allCases, selection: $viewModel.kind, title: \.displayName)
                .accessibilityLabel("Tipo")
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            LabeledContent("Próximo cobro") {
                Text(subscription.nextChargeOn.formatted(date: .abbreviated, time: .omitted))
            }
        } footer: {
            Text("Los cambios se aplican desde el próximo cobro.")
        }
    }

    private var sharesSection: some View {
        Section {
            ForEach(viewModel.shares, id: \.self) { share in
                LabeledContent {
                    // "Le debo" es siempre el cobro completo.
                    let cents = share.direction == .iOweThem ? (viewModel.amountCents ?? 0) : share.amountCents
                    Text(CurrencyFormatter.string(fromCents: cents, currency: viewModel.currency))
                        .font(Theme.amount(.body, weight: .semibold))
                        .foregroundStyle(share.direction == .theyOweMe ? Theme.positive : Theme.negative)
                } label: {
                    Text(verbatim: share.counterpartyName)
                    Text(verbatim: share.direction.displayName)
                }
                .swipeActions(edge: .trailing) {
                    Button { withAnimation { viewModel.removeShare(share) } } label: {
                        Label("Quitar", systemImage: "trash")
                    }
                    .tint(.red)
                }
            }
        } header: {
            Text("Compartido en cada cobro")
        } footer: {
            if viewModel.sharesExceedAmount {
                Text("Lo que te deben no puede superar el total del gasto.")
                    .foregroundStyle(Theme.negative)
            } else {
                Text("Para cambiar los montos, edita el último cobro en Inicio y activa \"Aplicar a los próximos cobros\".")
            }
        }
    }

    private var chargesSection: some View {
        Section {
            if !viewModel.hasLoaded {
                ProgressView().frame(maxWidth: .infinity)
            } else if viewModel.charges.isEmpty {
                Text("Sin cobros").foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.charges) { charge in
                    LabeledContent(charge.spentAt.formatted(date: .abbreviated, time: .omitted)) {
                        Text(CurrencyFormatter.string(fromCents: charge.netAmountCents, currency: viewModel.currency))
                            .font(Theme.amount(.body, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button { pendingDelete = charge } label: { Label("Eliminar", systemImage: "trash") }
                            .tint(.red)
                    }
                }
            }
        } header: {
            Text("Cobros")
        } footer: {
            if !viewModel.charges.isEmpty { Text("Desliza un cobro para eliminarlo.") }
        }
    }
}

extension View {
    /// Confirmación para borrar un gasto. Si es un cobro de una suscripción activa, pregunta si
    /// también se detienen los próximos (como los eventos repetidos del Calendario).
    func deleteChargeAlert(
        _ expense: Binding<Expense?>,
        isSubscriptionActive: @escaping (Expense) -> Bool,
        onDelete: @escaping (_ expense: Expense, _ cancelling: Bool) -> Void
    ) -> some View {
        modifier(DeleteChargeAlert(expense: expense, isSubscriptionActive: isSubscriptionActive, onDelete: onDelete))
    }
}

private struct DeleteChargeAlert: ViewModifier {
    @Binding var expense: Expense?
    let isSubscriptionActive: (Expense) -> Bool
    let onDelete: (Expense, Bool) -> Void
    @Environment(\.currency) private var currency

    func body(content: Content) -> some View {
        content.alert(
            "¿Eliminar este gasto?",
            isPresented: Binding(get: { expense != nil }, set: { if !$0 { expense = nil } }),
            presenting: expense
        ) { expense in
            if isSubscriptionActive(expense) {
                Button("Solo este cobro", role: .destructive) { onDelete(expense, false) }
                Button("Este cobro y los próximos", role: .destructive) { onDelete(expense, true) }
            } else {
                Button("Eliminar", role: .destructive) { onDelete(expense, false) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { expense in
            Text("\(expense.displayTitle) · \(CurrencyFormatter.string(fromCents: expense.netAmountCents, currency: currency))")
        }
    }
}
