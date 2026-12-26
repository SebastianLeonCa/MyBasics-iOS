import SwiftUI

/// Hoja para crear o editar un gasto. Pensada para registrar un gasto en menos de 10 segundos:
/// monto con foco automático → tocar categoría → Guardar.
struct AddExpenseView: View {
    @State private var viewModel: AddExpenseViewModel
    /// Recibe el gasto armado; quien lo presenta lo guarda (de forma optimista).
    let onSubmit: (_ expense: Expense, _ appliesToNextCharges: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var showingNewCategory = false

    private enum Field: Hashable { case amount, note, person(UUID), share(UUID) }

    init(viewModel: AddExpenseViewModel, onSubmit: @escaping (Expense, Bool) -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSubmit = onSubmit
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    amountSection

                    Section("Categoría") {
                        if let error = viewModel.categoriesError, viewModel.categories.isEmpty {
                            HStack {
                                Text(error)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Reintentar") { Task { await viewModel.loadCategories() } }
                                    .buttonStyle(.borderless)
                            }
                        } else if viewModel.isLoadingCategories && viewModel.categories.isEmpty {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel("Cargando categorías")
                        } else {
                            CategoryChipsView(
                                categories: viewModel.categories,
                                selection: $viewModel.categoryId,
                                onNew: { showingNewCategory = true }
                            )
                            .listRowInsets(EdgeInsets())
                        }
                    }

                    if viewModel.canBeSubscription || viewModel.isSubscriptionCharge { subscriptionSection }

                    Section {
                        PillPicker(options: ExpenseKind.allCases, selection: $viewModel.kind, title: \.displayName)
                            .accessibilityLabel("Tipo")
                            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

                        TextField("Descripción (opcional)", text: $viewModel.note)
                            .focused($focusedField, equals: .note)
                            .submitLabel(.done)

                        DatePicker("Fecha", selection: $viewModel.spentAt, in: ...Date.now)
                            .foregroundStyle(.secondary)
                    }

                    debtSection
                }
                .themedRows()
            }
            .navigationTitle(viewModel.title)
            .themedScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .fontWeight(.semibold)
                        .disabled(!viewModel.canSave)
                }
            }
            .task {
                await viewModel.loadCategories()
            }
            .onAppear {
                if !viewModel.isEditing { focusedField = .amount }
            }
            .sheet(isPresented: $showingNewCategory) {
                NewCategoryView { category in
                    try await viewModel.addCategory(category)
                }
            }
            .errorAlert($viewModel.alert)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
        .presentationCornerRadius(28)
    }

    private var amountSection: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(CurrencyFormatter.symbol(for: viewModel.currency))
                    .font(.system(.title, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                TextField(amountPlaceholder, text: Binding(
                    get: { viewModel.amountText },
                    set: { viewModel.setAmountText($0) }
                ))
                    .font(.system(.largeTitle, weight: .bold))
                    .keyboardType(viewModel.usesDecimals ? .decimalPad : .numberPad)
                    .focused($focusedField, equals: .amount)
                    .accessibilityLabel("Monto")
            }
            .padding(.vertical, 4)
        }
    }

    private var subscriptionSection: some View {
        Section {
            if viewModel.isSubscriptionCharge {
                Toggle(isOn: $viewModel.appliesToNextCharges) {
                    Label("Aplicar a los próximos cobros", systemImage: "repeat")
                }
            } else {
                Toggle(isOn: $viewModel.startsSubscription.animation()) {
                    Label("Suscripción mensual", systemImage: "repeat")
                }
            }
        } footer: {
            if viewModel.isSubscriptionCharge {
                Text("Este gasto es un cobro de una suscripción.")
            } else if viewModel.startsSubscription {
                let overdue = viewModel.overdueCharges()
                if overdue > 0 {
                    Text("Se cobrará sola el día \(viewModel.chargeDay) de cada mes. También se agregarán los cobros pendientes desde esa fecha: \(overdue).")
                } else {
                    Text("Se cobrará sola el día \(viewModel.chargeDay) de cada mes, hasta que la elimines.")
                }
            }
        }
        .tint(Theme.accentFill)
    }

    private var debtSection: some View {
        Section {
            DisclosureGroup(isExpanded: $viewModel.hasDebt.animation()) {
                // Primero quién le debe a quién: define si hace falta un monto aparte.
                PillPicker(options: DebtDirection.allCases, selection: $viewModel.debtDirection.animation(), title: \.displayName)
                    .accessibilityLabel("¿Quién le debe a quién?")

                // "Me debe": una o más personas, cada una con su porcentaje o monto, y tu parte.
                // "Le debo": una persona y nada más: debes el gasto completo (tu parte).
                if viewModel.debtDirection == .theyOweMe {
                    ForEach(viewModel.shares) { shareRow($0) }

                    Button {
                        var id: UUID?
                        withAnimation { id = viewModel.addPerson() }
                        if let id { focusedField = .person(id) }
                    } label: {
                        Label("Agregar persona", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!viewModel.canAddPerson)
                    .opacity(viewModel.canAddPerson ? 1 : 0.35)

                    if let share = viewModel.netAfterReimbursementCents {
                        LabeledContent("Tu parte") {
                            Text(CurrencyFormatter.string(fromCents: share, currency: viewModel.currency))
                                .font(Theme.amount(.body, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .contentTransition(.numericText())
                        }
                    }
                } else {
                    personField(viewModel.shares[0])
                }
            } label: {
                Label("Compartido con alguien", systemImage: "person.2")
            }
        } footer: {
            if let problem = viewModel.shareProblem {
                Group {
                    switch problem {
                    case .missingPerson: Text("Escribe el nombre de cada persona.")
                    case .missingAmount: Text("Cada persona debe tener un monto mayor que 0.")
                    case .exceedsTotal:
                        if let limit = viewModel.exceedingLimit {
                            Text("Lo que te deben supera el total. Lo máximo para \(limit.name) es \(CurrencyFormatter.string(fromCents: limit.cents, currency: viewModel.currency)).")
                        } else {
                            Text("Lo que te deben no puede superar el total del gasto.")
                        }
                    }
                }
                .foregroundStyle(Theme.negative)
            } else if viewModel.hasDebt {
                VStack(alignment: .leading, spacing: 4) {
                    debtExplanation
                    if viewModel.startsSubscription { Text("Se repetirá en cada cobro de la suscripción.") }
                }
            }
        }
    }

    /// Explica qué pasará al marcarlo como pagado, con los montos reales.
    @ViewBuilder
    private var debtExplanation: some View {
        switch viewModel.debtDirection {
        case .theyOweMe:
            Text("El monto de arriba es el total que pagaste. Cuando te pague, en tus gastos contará solo tu parte.")
        case .iOweThem:
            Text("Registra solo tu parte: ese monto es lo que debes. Al marcarlo como pagado, el gasto se mantiene y sale de lo que debes.")
        }
    }

    private func personField(_ share: ShareDraft) -> some View {
        TextField("Persona", text: Binding(
            get: { share.name },
            set: { viewModel.setShareName($0, for: share.id) }
        ))
        .textContentType(.name)
        .focused($focusedField, equals: .person(share.id))
    }

    /// Nombre y monto arriba; porcentajes rápidos abajo.
    private func shareRow(_ share: ShareDraft) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                personField(share)
                if share.isSettled {
                    Label("Ya te pagó", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.positive)
                }
                Text(CurrencyFormatter.symbol(for: viewModel.currency))
                    .foregroundStyle(Theme.textSecondary)
                TextField(amountPlaceholder, text: Binding(
                    get: { viewModel.amountText(for: share) },
                    set: { viewModel.setShareAmountText($0, for: share.id) }
                ))
                .keyboardType(viewModel.usesDecimals ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .fixedSize()
                .focused($focusedField, equals: .share(share.id))
                .foregroundStyle(viewModel.isExceeding(share) ? Theme.negative : .primary)
                .fontWeight(viewModel.isExceeding(share) ? .semibold : .regular)
                .accessibilityLabel("Monto que te debe")

                if viewModel.shares.count > 1 {
                    Button {
                        withAnimation { viewModel.removePerson(share.id) }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Quitar persona")
                }
            }
            HStack(spacing: 8) {
                ForEach(ShareDraft.presets, id: \.divisor) { preset in
                    let isSelected = share.amount == .part(preset.divisor)
                    let isAvailable = viewModel.canUsePart(preset.divisor, for: share.id)
                    Button {
                        withAnimation(.snappy) { viewModel.setSharePart(preset.divisor, for: share.id) }
                    } label: {
                        Text(verbatim: preset.label)
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .foregroundStyle(isSelected ? Theme.onAccent : Theme.textSecondary)
                            .background(isSelected ? Theme.accentFill : Theme.surfaceRaised, in: Capsule())
                            .contentShape(Capsule())
                            .opacity(isAvailable || isSelected ? 1 : 0.35)
                    }
                    .buttonStyle(.borderless)
                    .disabled(!isAvailable)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// "0.00" o "0,00" según el dispositivo ("0" si la moneda no usa decimales).
    private var amountPlaceholder: String {
        viewModel.usesDecimals ? "0\(CurrencyFormatter.decimalSeparator())00" : "0"
    }

    private func save() {
        guard viewModel.canSave, let expense = viewModel.makeExpense() else { return }
        onSubmit(expense, viewModel.appliesToNextCharges)
        dismiss()
    }
}
