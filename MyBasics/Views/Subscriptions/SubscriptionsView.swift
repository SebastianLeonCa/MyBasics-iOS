import SwiftUI

/// Suscripciones mensuales. Se crean al marcar un gasto como suscripción y se cobran solas.
struct SubscriptionsView: View {
    @State private var viewModel: SubscriptionsViewModel
    @State private var selected: Subscription?
    @State private var pendingDelete: Subscription?
    @State private var showsCancelled = false
    @State private var confirmingClear = false
    @Environment(\.currency) private var currency
    private let repository: any SubscriptionRepository
    private let expenses: any ExpenseRepository

    init(repository: any SubscriptionRepository, expenses: any ExpenseRepository) {
        self.repository = repository
        self.expenses = expenses
        _viewModel = State(initialValue: SubscriptionsViewModel(repository: repository, expenses: expenses))
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    summarySection

                    if let loadError = viewModel.loadError {
                        LoadErrorView(message: loadError) { await viewModel.load() }
                    } else if !viewModel.hasLoaded {
                        Section { SkeletonRows(count: 3) }
                    } else if viewModel.subscriptions.isEmpty {
                        IllustratedMessage(
                            kind: .calendar,
                            title: Text("Sin suscripciones"),
                            message: Text("Al agregar un gasto, activa \"Suscripción mensual\" y aparecerá aquí.")
                        )
                    } else {
                        if !viewModel.active.isEmpty {
                            Section("Activas") {
                                ForEach(viewModel.active) { row($0) }
                            }
                        }
                        if !viewModel.cancelled.isEmpty {
                            Section {
                                DisclosureGroup(isExpanded: $showsCancelled) {
                                    ForEach(viewModel.cancelled) { row($0) }
                                    Button("Limpiar canceladas", role: .destructive) { confirmingClear = true }
                                        .foregroundStyle(.red)
                                } label: {
                                    Text("Canceladas")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .themedRows()
            }
            .navigationTitle("Suscripciones")
            .themedScreen()
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
            .errorAlert($viewModel.alert)
            .alert(
                "¿Eliminar esta suscripción?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                presenting: pendingDelete
            ) { item in
                Button("Eliminar suscripción", role: .destructive) {
                    Task { await viewModel.cancel(item) }
                }
                if let charge = viewModel.chargesThisMonth[item.id] {
                    Button("Eliminar también el cobro de este mes", role: .destructive) {
                        Task { await viewModel.cancel(item, deleting: charge) }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: { item in
                Text("\(item.displayName) no se cobrará más. Los cobros anteriores se conservan.")
            }
            .alert("¿Limpiar las canceladas?", isPresented: $confirmingClear) {
                Button("Limpiar", role: .destructive) {
                    Task { await viewModel.removeCancelled(viewModel.cancelled) }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se quitarán de esta lista. Los gastos que ya registraste se conservan.")
            }
            .sheet(item: $selected, onDismiss: { Task { await viewModel.load() } }) { item in
                SubscriptionDetailView(
                    viewModel: SubscriptionDetailViewModel(
                        subscription: item, repository: repository, expenses: expenses, currency: currency),
                    onDelete: {
                        selected = nil
                        // La alerta espera a que la hoja termine de cerrarse.
                        Task {
                            try? await Task.sleep(for: .milliseconds(500))
                            pendingDelete = item
                        }
                    },
                    onReactivate: {
                        selected = nil
                        Task { await viewModel.reactivate(item) }
                    })
            }
        }
    }

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Gasto mensual en suscripciones")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(CurrencyFormatter.string(fromCents: viewModel.monthlyTotalCents, currency: currency))
                    .font(Theme.amount(.largeTitle))
                    .contentTransition(.numericText())
                Text("\(viewModel.active.count) activas")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private func row(_ item: Subscription) -> some View {
        Button { selected = item } label: {
            HStack(spacing: 12) {
                CategoryIcon(
                    icon: item.category?.icon ?? "repeat", colorHex: item.category?.colorHex ?? "#5E60CE", size: 40)
                    .opacity(item.isActive ? 1 : 0.4)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.displayName)
                        .lineLimit(1)
                    if item.isActive {
                        Text("Próximo cobro: \(item.nextChargeOn.formatted(.dateTime.day().month(.abbreviated)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(CurrencyFormatter.string(fromCents: item.amountCents, currency: currency))
                        .font(Theme.amount(.body, weight: .semibold))
                        .foregroundStyle(item.isActive ? .primary : .secondary)
                    if item.isActive { KindBadge(kind: item.kind) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if item.isActive {
                Button { pendingDelete = item } label: { Label("Eliminar", systemImage: "trash") }
                    .tint(.red)
            } else {
                Button { Task { await viewModel.removeCancelled([item]) } } label: {
                    Label("Quitar", systemImage: "trash")
                }
                .tint(.red)
                Button { Task { await viewModel.reactivate(item) } } label: {
                    Label("Reactivar", systemImage: "arrow.clockwise")
                }
                .tint(.blue)
            }
        }
    }
}
