import XCTest
@testable import MyBasics

/// Repositorio con la demora de una red real, que además cuenta las peticiones.
final class SlowRepository: ExpenseRepository, SubscriptionRepository {
    private let inner: MockExpenseRepository
    private(set) var calls: [String] = []
    var delay: Duration = .milliseconds(100)

    init(_ inner: MockExpenseRepository) { self.inner = inner }

    private func wait(_ name: String) async throws {
        calls.append(name)
        try await Task.sleep(for: delay)
    }

    func fetchExpenses(in interval: DateInterval) async throws -> [Expense] {
        let result = try await inner.fetchExpenses(in: interval)   // foto del momento en que se pidió
        try await wait("gastos"); return result
    }
    func fetchExpensesWithPendingDebts() async throws -> [Expense] {
        try await wait("compartidos"); return try await inner.fetchExpensesWithPendingDebts()
    }
    func create(_ expense: Expense) async throws -> Expense { try await wait("crear"); return try await inner.create(expense) }
    func update(_ expense: Expense) async throws -> Expense { try await wait("editar"); return try await inner.update(expense) }
    func delete(id: UUID) async throws { try await wait("borrar"); try await inner.delete(id: id) }
    func settleDebt(id: UUID) async throws { try await wait("pagar"); try await inner.settleDebt(id: id) }
    func syncSubscriptions() async throws -> Int { try await wait("sync"); return try await inner.syncSubscriptions() }
    func fetchSubscriptions() async throws -> [Subscription] { try await wait("suscripciones"); return try await inner.fetchSubscriptions() }
    func fetchCharges(subscriptionId: UUID) async throws -> [Expense] { try await inner.fetchCharges(subscriptionId: subscriptionId) }
    func updateSubscription(_ s: Subscription) async throws { try await inner.updateSubscription(s) }
    func removeCancelledSubscriptions(ids: [UUID]) async throws { try await inner.removeCancelledSubscriptions(ids: ids) }
    func setSubscription(id: UUID, active: Bool) async throws { try await inner.setSubscription(id: id, active: active) }
}

/// Pocas peticiones, y que tener datos en memoria nunca muestre algo equivocado.
@MainActor
final class NetworkTests: XCTestCase {
    private typealias F = Fixtures
    private let now = Fixtures.date(2026, 10, 14)

    private func makeRepository() async throws -> SlowRepository {
        let now = self.now
        let mock = MockExpenseRepository(
            expenses: MockData.expenses(categories: MyBasics.Category.defaults, now: now), now: { now })
        _ = try await mock.syncSubscriptions()   // alguien que ya usaba la app
        return SlowRepository(mock)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

    func testLaunchAsksForEachThingOnce() async throws {
        let repo = try await makeRepository()
        let now = self.now
        let home = HomeViewModel(repository: repo, subscriptions: repo, now: { now })
        async let load: Void = home.load()
        async let sync = home.syncSubscriptions()
        _ = await (load, sync)
        try await settle()
        // Los dos "gastos" son el mes actual y, por adelantado, el anterior.
        XCTAssertEqual(repo.calls.sorted(), ["gastos", "gastos", "suscripciones", "sync"])

        home.showPreviousMonth()
        XCTAssertTrue(home.hasLoaded, "el mes anterior ya estaba listo")
        XCTAssertTrue(home.expenses.allSatisfy { home.month.monthInterval().contains($0.spentAt) })
        XCTAssertFalse(home.expenses.isEmpty)
    }

    func testSimultaneousLoadsShareOneRequest() async throws {
        let repo = try await makeRepository()
        let now = self.now
        let home = HomeViewModel(repository: repo, now: { now })
        async let a: Void = home.load()
        async let b: Void = home.load()
        _ = await (a, b)
        XCTAssertEqual(repo.calls.first, "gastos")
        XCTAssertLessThanOrEqual(repo.calls.count, 2, "como mucho, además, el mes anterior")
    }

    func testSavingWhileLoadingIsNotLost() async throws {
        let repo = try await makeRepository()
        let now = self.now
        let home = HomeViewModel(repository: repo, now: { now })
        await home.load()
        let expense = F.expense(MyBasics.Category.defaults[0], units: 7, at: F.date(2026, 10, 13), note: "Nuevo")

        // La recarga sale antes que el guardado: su respuesta no incluye el gasto nuevo.
        async let reload: Void = home.load()
        try await Task.sleep(for: .milliseconds(30))
        async let save: Void = home.save(expense, isNew: true)
        _ = await (reload, save)
        XCTAssertEqual(home.expenses.filter { $0.id == expense.id }.count, 1)
        try await settle()
        XCTAssertEqual(home.expenses.filter { $0.id == expense.id }.count, 1)
    }

    func testKnownMonthsFollowLocalChanges() async throws {
        let repo = try await makeRepository()
        let now = self.now
        let home = HomeViewModel(repository: repo, now: { now })
        await home.load()
        try await settle()
        var moved = try XCTUnwrap(home.expenses.first)
        moved.spentAt = F.date(2026, 9, 20)
        await home.save(moved, isNew: false)
        XCTAssertFalse(home.expenses.contains { $0.id == moved.id })
        home.showPreviousMonth()
        XCTAssertTrue(home.expenses.contains { $0.id == moved.id }, "sin esperar la red")

        await home.delete(moved)
        home.showNextMonth()
        home.showPreviousMonth()
        XCTAssertFalse(home.expenses.contains { $0.id == moved.id })
    }

    func testSubscriptionsTabDoesNotSyncAgain() async throws {
        let repo = try await makeRepository()
        let now = self.now
        let vm = SubscriptionsViewModel(repository: repo, expenses: repo, now: { now })
        await vm.load()
        XCTAssertEqual(repo.calls.sorted(), ["gastos", "suscripciones"])
        await vm.load(syncing: true)
        XCTAssertTrue(repo.calls.contains("sync"))
    }
}
