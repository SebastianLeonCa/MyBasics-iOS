import Foundation

/// Suscripción mensual. Se crea al marcar un gasto como suscripción y se cobra sola cada mes.
nonisolated struct Subscription: Identifiable, Hashable, Sendable {
    var id: UUID
    var categoryId: UUID
    var name: String?
    /// Monto de los próximos cobros, en centavos.
    var amountCents: Int
    var kind: ExpenseKind
    /// Día original (1-31). En meses más cortos se cobra el último día.
    var chargeDay: Int
    /// Inicio (hora local) del día del próximo cobro.
    var nextChargeOn: Date
    /// nil = activa. Cancelar conserva los cobros anteriores.
    var cancelledAt: Date?
    var category: Category?

    var isActive: Bool { cancelledAt == nil }

    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        return String(localized: "Suscripción")
    }

    init(
        id: UUID = UUID(), categoryId: UUID, name: String?, amountCents: Int,
        kind: ExpenseKind = .variable, chargeDay: Int, nextChargeOn: Date,
        cancelledAt: Date? = nil, category: Category? = nil
    ) {
        self.id = id
        self.categoryId = categoryId
        self.name = name
        self.amountCents = amountCents
        self.kind = kind
        self.chargeDay = chargeDay
        self.nextChargeOn = nextChargeOn
        self.cancelledAt = cancelledAt
        self.category = category
    }

    /// Suscripción cuyo primer cobro es este gasto.
    init(startingWith expense: Expense, calendar: Calendar = .app) {
        let day = calendar.component(.day, from: expense.spentAt)
        self.init(
            categoryId: expense.categoryId, name: expense.note, amountCents: expense.amountCents,
            kind: expense.kind, chargeDay: day,
            nextChargeOn: SubscriptionSchedule.nextCharge(after: expense.spentAt, day: day, calendar: calendar),
            category: expense.category)
    }
}

nonisolated extension Subscription: Decodable {
    enum CodingKeys: String, CodingKey {
        case id, name, kind, category
        case categoryId = "category_id"
        case amountCents = "amount_cents"
        case chargeDay = "charge_day"
        case nextChargeOn = "next_charge_on"
        case cancelledAt = "cancelled_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let day = try c.decode(String.self, forKey: .nextChargeOn)
        guard let next = SubscriptionSchedule.parseDay(day) else {
            throw DecodingError.dataCorruptedError(
                forKey: .nextChargeOn, in: c, debugDescription: "Fecha inválida: \(day)")
        }
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            categoryId: try c.decode(UUID.self, forKey: .categoryId),
            name: try c.decodeIfPresent(String.self, forKey: .name),
            amountCents: try c.decode(Int.self, forKey: .amountCents),
            kind: try c.decode(ExpenseKind.self, forKey: .kind),
            chargeDay: try c.decode(Int.self, forKey: .chargeDay),
            nextChargeOn: next,
            cancelledAt: try c.decodeIfPresent(Date.self, forKey: .cancelledAt),
            category: try c.decodeIfPresent(Category.self, forKey: .category))
    }
}

/// Fechas de cobro. Misma regla que `next_charge_date` en supabase/schema.sql.
nonisolated enum SubscriptionSchedule {
    /// Al convertir gastos antiguos: con un cobro en estos días, la suscripción queda activa.
    static let importActiveWindowDays = 35

    /// El día `day` del mes siguiente a `date`, o el último día si ese mes es más corto.
    static func nextCharge(after date: Date, day: Int, calendar: Calendar = .app) -> Date {
        let month = date.addingMonths(1, calendar: calendar)
        let daysInMonth = calendar.range(of: .day, in: .month, for: month)?.count ?? 28
        return calendar.date(byAdding: .day, value: min(day, daysInMonth) - 1, to: month) ?? month
    }

    /// "2026-12-31" (columna `date` de Postgres) → inicio de ese día en hora local.
    static func parseDay(_ string: String, calendar: Calendar = .app) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
