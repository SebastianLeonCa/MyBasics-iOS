import Foundation

/// Repositorio en memoria de gastos y suscripciones. Se pierde al cerrar la app.
final class MockExpenseRepository: ExpenseRepository, SubscriptionRepository {
    private var expenses: [Expense]
    private var subscriptions: [Subscription] = []
    private var didImport = false
    private let now: () -> Date
    private let categories: () -> [Category]

    init(
        expenses: [Expense] = [],
        categories: @escaping () -> [Category] = { Category.defaults },
        now: @escaping () -> Date = { .now }
    ) {
        self.now = now
        self.expenses = expenses
        self.categories = categories
    }

    func fetchExpenses(in interval: DateInterval) async throws -> [Expense] {
        expenses
            .filter { $0.spentAt >= interval.start && $0.spentAt < interval.end }
            .map(withCategory)
            .sorted { $0.spentAt > $1.spentAt }
    }

    func fetchExpensesWithPendingDebts() async throws -> [Expense] {
        expenses
            .filter(\.hasPendingDebt)
            .map(withCategory)
            .sorted { $0.spentAt > $1.spentAt }
    }

    func create(_ expense: Expense) async throws -> Expense {
        let stored = startSubscriptionIfNeeded(withCategory(expense))
        expenses.append(stored)
        return stored
    }

    func update(_ expense: Expense) async throws -> Expense {
        guard let index = expenses.firstIndex(where: { $0.id == expense.id }) else {
            throw RepositoryError.notFound
        }
        let stored = startSubscriptionIfNeeded(withCategory(expense))
        expenses[index] = stored
        return stored
    }

    func delete(id: UUID) async throws {
        expenses.removeAll { $0.id == id }
    }

    func settleDebt(id: UUID) async throws {
        for e in expenses.indices {
            if let d = expenses[e].debts.firstIndex(where: { $0.id == id }) {
                expenses[e].debts[d].isSettled = true
                expenses[e].debts[d].settledAt = .now
                return
            }
        }
        throw RepositoryError.notFound
    }

    // MARK: - Suscripciones (misma lógica que las funciones de supabase/schema.sql)

    func syncSubscriptions() async throws -> Int {
        importOldExpensesOnce()
        var added = 0
        for i in subscriptions.indices where subscriptions[i].isActive {
            while subscriptions[i].nextChargeOn <= now() {
                let s = subscriptions[i]
                expenses.append(Expense(
                    categoryId: s.categoryId, amountCents: s.amountCents, kind: s.kind, note: s.name,
                    spentAt: s.nextChargeOn, debts: s.newDebts(), subscriptionId: s.id))
                subscriptions[i].nextChargeOn = SubscriptionSchedule.nextCharge(after: s.nextChargeOn, day: s.chargeDay)
                added += 1
            }
        }
        return added
    }

    func fetchSubscriptions() async throws -> [Subscription] {
        subscriptions
            .map { s in
                var copy = s
                copy.category = categories().first { $0.id == s.categoryId }
                return copy
            }
            .sorted { $0.nextChargeOn < $1.nextChargeOn }
    }

    func fetchCharges(subscriptionId: UUID) async throws -> [Expense] {
        expenses
            .filter { $0.subscriptionId == subscriptionId }
            .map(withCategory)
            .sorted { $0.spentAt > $1.spentAt }
    }

    func updateSubscription(_ subscription: Subscription) async throws {
        let i = try subscriptionIndex(subscription.id)
        subscriptions[i].categoryId = subscription.categoryId
        subscriptions[i].name = subscription.name
        subscriptions[i].amountCents = subscription.amountCents
        subscriptions[i].kind = subscription.kind
        subscriptions[i].shares = subscription.shares
    }

    func removeCancelledSubscriptions(ids: [UUID]) async throws {
        let removed = Set(subscriptions.filter { ids.contains($0.id) && !$0.isActive }.map(\.id))
        subscriptions.removeAll { removed.contains($0.id) }
        for i in expenses.indices where expenses[i].subscriptionId.map(removed.contains) == true {
            expenses[i].subscriptionId = nil
        }
    }

    func setSubscription(id: UUID, active: Bool) async throws {
        let i = try subscriptionIndex(id)
        guard subscriptions[i].isActive != active else { return }
        subscriptions[i].cancelledAt = active ? nil : now()
        while active, subscriptions[i].nextChargeOn <= now() {
            subscriptions[i].nextChargeOn = SubscriptionSchedule.nextCharge(
                after: subscriptions[i].nextChargeOn, day: subscriptions[i].chargeDay)
        }
    }

    private func subscriptionIndex(_ id: UUID) throws -> Int {
        guard let i = subscriptions.firstIndex(where: { $0.id == id }) else { throw RepositoryError.notFound }
        return i
    }

    private func startSubscriptionIfNeeded(_ expense: Expense) -> Expense {
        var copy = expense
        copy.startsSubscription = false
        if expense.startsSubscription, expense.subscriptionId == nil {
            let subscription = Subscription(startingWith: expense)
            subscriptions.append(subscription)
            copy.subscriptionId = subscription.id
        }
        return copy
    }

    private func importOldExpensesOnce() {
        guard !didImport else { return }
        didImport = true
        let activeSince = Calendar.app.date(
            byAdding: .day, value: -SubscriptionSchedule.importActiveWindowDays, to: now()) ?? now()
        let old = expenses.indices.filter {
            expenses[$0].subscriptionId == nil && withCategory(expenses[$0]).category?.isSubscriptions == true
        }
        let groups = Dictionary(grouping: old) {
            (expenses[$0].note ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        }
        for indices in groups.values {
            guard let last = indices.max(by: { expenses[$0].spentAt < expenses[$1].spentAt }) else { continue }
            var subscription = Subscription(startingWith: expenses[last])
            subscription.kind = .variable
            subscription.cancelledAt = expenses[last].spentAt < activeSince ? now() : nil
            subscriptions.append(subscription)
            for i in indices { expenses[i].subscriptionId = subscription.id }
        }
    }

    /// Simula el join `category:categories(...)` de Supabase.
    private func withCategory(_ expense: Expense) -> Expense {
        var copy = expense
        copy.category = categories().first { $0.id == expense.categoryId }
        return copy
    }
}
