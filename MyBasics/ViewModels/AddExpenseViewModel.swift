import Foundation

@Observable
final class AddExpenseViewModel {
    private let categoryRepository: any CategoryRepository
    let editingExpense: Expense?
    let currency: String

    /// Texto del campo de monto. Se escribe con `setAmountText(_:)`, que lo limpia.
    private(set) var amountText = ""
    private(set) var categories: [Category] = []
    var categoryId: UUID? {
        didSet {
            // Solo la categoría Suscripciones puede ser mensual: se activa al elegirla y se quita al salir.
            guard categoryId != oldValue, !isSubscriptionCharge else { return }
            startsSubscription = canBeSubscription
        }
    }
    var kind: ExpenseKind = .variable
    var note = ""
    /// Este gasto será el primer cobro de una suscripción mensual.
    var startsSubscription = false
    /// Al editar un cobro: llevar los cambios también a los próximos.
    var appliesToNextCharges = false
    var spentAt = Date.now

    // Gasto compartido (sección plegable: abierta = alguien me debe o yo le debo una parte)
    var hasDebt = false
    var debtDirection: DebtDirection = .theyOweMe
    /// Con "Me debe": una o más personas. Con "Le debo" solo cuenta la primera (a quién le debes).
    /// Nunca está vacío.
    private(set) var shares: [ShareDraft] = [ShareDraft(.part(2))]
    /// El último monto que se tocó (nil = lo último fue el total).
    private var lastEditedShareId: UUID?

    private(set) var isLoadingCategories = false
    /// Error al cargar las categorías (se muestra en la fila de chips con "Reintentar").
    private(set) var categoriesError: String?
    var alert: UserFacingError?

    init(
        editing expense: Expense? = nil,
        categoryRepository: any CategoryRepository,
        currency: String
    ) {
        self.editingExpense = expense
        self.categoryRepository = categoryRepository
        self.currency = currency

        if let expense {
            amountText = CurrencyFormatter.inputString(fromCents: expense.amountCents, currency: self.currency)
            categoryId = expense.categoryId
            kind = expense.kind
            note = expense.note ?? ""
            spentAt = expense.spentAt
            // Corregir un cobro antiguo no debería cambiar lo que se cobra hoy.
            appliesToNextCharges = expense.subscriptionId != nil && expense.spentAt.isSameMonth(as: .now)
            if let first = expense.debts.first {
                hasDebt = true
                debtDirection = first.direction
                shares = expense.debts.map { ShareDraft($0, currency: currency) }
            }
        }
    }

    // MARK: - Derivados

    /// "Suscripción mensual" solo aplica a la categoría Suscripciones.
    var canBeSubscription: Bool { selectedCategory?.isSubscriptions == true }
    var isSubscriptionCharge: Bool { editingExpense?.subscriptionId != nil }
    var chargeDay: Int { Calendar.app.component(.day, from: spentAt) }

    /// Cobros que se agregarán de inmediato si la fecha elegida es de meses anteriores.
    func overdueCharges(now: Date = .now) -> Int {
        var count = 0
        var next = SubscriptionSchedule.nextCharge(after: spentAt, day: chargeDay)
        while next <= now {
            count += 1
            next = SubscriptionSchedule.nextCharge(after: next, day: chargeDay)
        }
        return count
    }

    var isEditing: Bool { editingExpense != nil }
    var title: String { isEditing ? String(localized: "Editar gasto") : String(localized: "Nuevo gasto") }
    var usesDecimals: Bool { CurrencyFormatter.inputDecimals(for: currency) > 0 }
    var selectedCategory: Category? { categories.first { $0.id == categoryId } }

    var amountCents: Int? {
        if let original = editingExpense, amountText == originalAmountText { return original.amountCents }
        return CurrencyFormatter.cents(fromInput: amountText, currency: currency)
    }

    /// Texto con el que se precargó el monto al editar (para saber si se tocó).
    private var originalAmountText: String? {
        editingExpense.map { CurrencyFormatter.inputString(fromCents: $0.amountCents, currency: currency) }
    }

    // MARK: - Compartido

    func cents(for share: ShareDraft) -> Int? { share.cents(total: amountCents, currency: currency) }

    /// Texto del campo de monto de una persona: lo que escribió, o el resultado de su porcentaje.
    func amountText(for share: ShareDraft) -> String {
        if case .typed(let text) = share.amount { return text }
        return cents(for: share).map { CurrencyFormatter.inputString(fromCents: $0, currency: currency) } ?? ""
    }

    /// Con "Me debe": la suma de lo que te deben todas las personas.
    var owedCents: Int { shares.reduce(0) { $0 + (cents(for: $1) ?? 0) } }

    /// Con "Me debe": tu parte, lo que te cuesta el gasto una vez que te paguen (total − lo que te deben).
    var netAfterReimbursementCents: Int? {
        guard debtDirection == .theyOweMe, let amount = amountCents else { return nil }
        return max(amount - owedCents, 0)
    }

    /// Lo máximo que puede deberte esta persona: el total menos lo que deben las demás (nil = aún no hay total).
    func availableCents(for id: UUID?) -> Int? {
        guard let amount = amountCents, amount > 0 else { return nil }
        return max(amount - shares.filter { $0.id != id }.reduce(0) { $0 + (cents(for: $1) ?? 0) }, 0)
    }

    /// false = ese porcentaje, sumado a lo de las demás personas, supera el total.
    func canUsePart(_ divisor: Int, for id: UUID) -> Bool {
        let part = ShareDraft(.part(divisor))
        if let available = availableCents(for: id) { return (cents(for: part) ?? 0) <= available }
        // Sin total todavía: se comparan solo los porcentajes, sobre un total imaginario.
        let total = 1_200_000
        let others = shares.reduce(0) { sum, share in
            guard share.id != id, case .part = share.amount else { return sum }
            return sum + (share.cents(total: total, currency: currency) ?? 0)
        }
        return total / divisor <= total - others
    }

    /// El monto de esta persona no cabe en el total.
    func isExceeding(_ share: ShareDraft) -> Bool {
        guard shareProblem == .exceedsTotal else { return false }
        // Se señala el último que se cambió; si fue el total, todos.
        return lastEditedShareId == nil || lastEditedShareId == share.id
    }

    /// Persona cuyo monto no cabe, y cuánto es lo máximo para ella (para explicarlo).
    var exceedingLimit: (name: String, cents: Int)? {
        guard shareProblem == .exceedsTotal, let share = shares.first(where: { $0.id == lastEditedShareId }),
              !share.trimmedName.isEmpty, let cents = availableCents(for: share.id) else { return nil }
        return (share.trimmedName, cents)
    }

    /// Si lo que ya te deben cubre todo el gasto, no queda nada para otra persona.
    var canAddPerson: Bool {
        guard let amount = amountCents, amount > 0 else { return true }
        return owedCents < amount
    }

    enum ShareProblem { case missingPerson, missingAmount, exceedsTotal }

    /// Lo primero que falta corregir en "Compartido" (nil = todo bien).
    var shareProblem: ShareProblem? {
        guard hasDebt else { return nil }
        if debtDirection == .iOweThem { return shares[0].trimmedName.isEmpty ? .missingPerson : nil }
        // Primero el exceso: es lo que más sorprende si no se explica.
        if let amount = amountCents, owedCents > amount { return .exceedsTotal }
        if shares.contains(where: \.trimmedName.isEmpty) { return .missingPerson }
        return shares.allSatisfy { (cents(for: $0) ?? 0) > 0 } ? nil : .missingAmount
    }

    var canSave: Bool {
        (amountCents ?? 0) > 0 && categoryId != nil && shareProblem == nil
    }

    // MARK: - Acciones

    func setAmountText(_ text: String) {
        let clean = CurrencyFormatter.sanitizeInput(text, currency: currency)
        if clean != amountText { lastEditedShareId = nil }
        amountText = clean
    }

    func setShareName(_ name: String, for id: UUID) {
        updateShare(id) { $0.name = name }
    }

    func setShareAmountText(_ text: String, for id: UUID) {
        // El campo reescribe su valor al enfocarse: eso no cuenta como escribir un monto.
        guard let share = shares.first(where: { $0.id == id }), text != amountText(for: share) else { return }
        updateShare(id) {
            $0.amount = .typed(CurrencyFormatter.sanitizeInput(text, currency: currency))
        }
        lastEditedShareId = id
    }

    func setSharePart(_ divisor: Int, for id: UUID) {
        guard canUsePart(divisor, for: id) else { return }
        updateShare(id) {
            $0.amount = .part(divisor)
        }
        lastEditedShareId = id
    }

    /// La persona nueva empieza sin monto, y las demás conservan el suyo.
    @discardableResult
    func addPerson() -> UUID? {
        guard canAddPerson else { return nil }
        let share = ShareDraft(.typed(""))
        shares.append(share)
        return share.id
    }

    func removePerson(_ id: UUID) {
        guard shares.count > 1 else { return }
        shares.removeAll { $0.id == id }
    }

    private func updateShare(_ id: UUID, _ change: (inout ShareDraft) -> Void) {
        guard let i = shares.firstIndex(where: { $0.id == id }) else { return }
        change(&shares[i])
    }

    func loadCategories() async {
        isLoadingCategories = true
        defer { isLoadingCategories = false }
        do {
            categories = try await categoryRepository.fetchCategories()
            categoriesError = nil
        } catch is CancellationError {
            return
        } catch {
            categoriesError = UserFacingError.describe(error)
        }
    }

    func addCategory(_ category: Category) async throws {
        let saved = try await categoryRepository.create(category)
        categories.append(saved)
        categoryId = saved.id
    }

    func makeExpense() -> Expense? {
        guard let amount = amountCents, amount > 0, let categoryId else { return nil }

        var debts: [Debt] = []
        if hasDebt {
            switch debtDirection {
            case .theyOweMe:
                debts = shares.map { $0.debt(cents: cents(for: $0) ?? 0, direction: .theyOweMe) }
            case .iOweThem:
                // Registras solo tu parte: debes el gasto completo.
                debts = [shares[0].debt(cents: amount, direction: .iOweThem)]
            }
        }

        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var expense = Expense(
            id: editingExpense?.id ?? UUID(),
            categoryId: categoryId,
            amountCents: amount,
            kind: kind,
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            spentAt: spentAt,
            category: categories.first { $0.id == categoryId } ?? editingExpense?.category,
            debts: debts,
            subscriptionId: editingExpense?.subscriptionId
        )
        expense.startsSubscription = startsSubscription && canBeSubscription && !isSubscriptionCharge
        return expense
    }
}
