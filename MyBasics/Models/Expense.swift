import Foundation

nonisolated struct Expense: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var categoryId: UUID
    /// Monto en centésimos de la unidad (×100 en todas las monedas). Nunca Double.
    /// No guarda moneda: la moneda es una sola, la del perfil.
    var amountCents: Int
    var kind: ExpenseKind
    var note: String?
    var spentAt: Date
    /// Categoría embebida (viene de la consulta anidada `category:categories(...)`).
    var category: Category?
    var debts: [Debt]
    /// Suscripción a la que pertenece este cobro (nil = gasto normal).
    var subscriptionId: UUID?
    /// Al guardarlo, crea una suscripción mensual con este gasto como primer cobro.
    /// Es una orden para el repositorio: no se lee de vuelta ni va a la caché.
    var startsSubscription = false

    init(
        id: UUID = UUID(),
        categoryId: UUID,
        amountCents: Int,
        kind: ExpenseKind = .variable,
        note: String? = nil,
        spentAt: Date = .now,
        category: Category? = nil,
        debts: [Debt] = [],
        subscriptionId: UUID? = nil
    ) {
        self.id = id
        self.categoryId = categoryId
        self.amountCents = amountCents
        self.kind = kind
        self.note = note
        self.spentAt = spentAt
        self.category = category
        self.debts = debts
        self.subscriptionId = subscriptionId
    }

    enum CodingKeys: String, CodingKey {
        case id
        case categoryId = "category_id"
        case amountCents = "amount_cents"
        case kind
        case note
        case spentAt = "spent_at"
        case category
        case debts
        case subscriptionId = "subscription_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        categoryId = try c.decode(UUID.self, forKey: .categoryId)
        amountCents = try c.decode(Int.self, forKey: .amountCents)
        kind = try c.decode(ExpenseKind.self, forKey: .kind)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        spentAt = try c.decode(Date.self, forKey: .spentAt)
        category = try c.decodeIfPresent(Category.self, forKey: .category)
        debts = try c.decodeIfPresent([Debt].self, forKey: .debts) ?? []
        subscriptionId = try c.decodeIfPresent(UUID.self, forKey: .subscriptionId)
    }
}

nonisolated extension Expense {
    /// Texto a mostrar en la lista: la descripción o, si no hay, el nombre de la categoría.
    var displayTitle: String {
        if let note, !note.trimmingCharacters(in: .whitespaces).isEmpty { return note }
        return category?.displayName ?? String(localized: "Gasto")
    }

    var hasPendingDebt: Bool { debts.contains { !$0.isSettled } }

    /// Lo que ya te devolvieron: compartidos "Me debe" marcados como pagados.
    var reimbursedCents: Int {
        debts.filter { $0.direction == .theyOweMe && $0.isSettled }.reduce(0) { $0 + $1.amountCents }
    }

    /// Lo que de verdad te costó: el monto pagado menos lo que ya te devolvieron.
    /// Es lo que cuentan los totales, el gráfico y la lista. ("Le debo" no resta: ese gasto
    /// ya se registra solo por tu parte.)
    var netAmountCents: Int { max(amountCents - reimbursedCents, 0) }
}
