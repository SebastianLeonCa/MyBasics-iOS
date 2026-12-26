import XCTest
@testable import MyBasics

/// Flujos de Inicio, Suscripciones y el detalle sobre el mismo repositorio.
@MainActor
final class SubscriptionScreensTests: XCTestCase {
    private typealias F = Fixtures
    private let now = Fixtures.date(2026, 12, 20)
    private let everything = DateInterval(start: .distantPast, end: .distantFuture)

    /// Netflix creada desde Inicio el 5 de octubre: 3 cobros (oct, nov, dic).
    private func makeHome() async throws -> (HomeViewModel, MockExpenseRepository, UUID) {
        let now = self.now
        let repo = MockExpenseRepository(categories: { [F.food, F.home] }, now: { now })
        let home = HomeViewModel(repository: repo, subscriptions: repo, now: { now })
        await home.load()
        var expense = F.expense(F.food, units: 15, at: F.date(2026, 10, 5), note: "Netflix")
        expense.startsSubscription = true
        await home.save(expense, isNew: true)
        let list = try await repo.fetchSubscriptions()
        return (home, repo, try XCTUnwrap(list.first?.id))
    }

    func testMarkingFromHomeAddsPendingChargesRightAway() async throws {
        let (home, repo, _) = try await makeHome()
        XCTAssertEqual(home.expenses.map(\.spentAt), [F.date(2026, 12, 5, 0)], "diciembre se ve sin reabrir la app")
        XCTAssertTrue(home.isActiveSubscriptionCharge(home.expenses[0]))
        let all = try await repo.fetchExpenses(in: everything)
        XCTAssertEqual(all.count, 3)
    }

    func testDeleteOnlyThisChargeKeepsSubscription() async throws {
        let (home, repo, _) = try await makeHome()
        await home.delete(home.expenses[0])
        await home.syncSubscriptions()
        XCTAssertTrue(home.expenses.isEmpty, "no se vuelve a crear")
        let list = try await repo.fetchSubscriptions()
        XCTAssertEqual(list.map(\.isActive), [true])
    }

    func testDeleteThisAndFutureChargesCancels() async throws {
        let (home, repo, _) = try await makeHome()
        await home.delete(home.expenses[0], cancelling: true)
        let list = try await repo.fetchSubscriptions()
        XCTAssertEqual(list.map(\.isActive), [false])
        let all = try await repo.fetchExpenses(in: everything)
        XCTAssertEqual(all.count, 2, "los anteriores se conservan")
    }

    func testEditingChargeOnlyChangesSubscriptionWhenAsked() async throws {
        let (home, repo, id) = try await makeHome()
        try await repo.updateSubscription({
            var s = Subscription(startingWith: home.expenses[0]); s.id = id; s.amountCents = 2_000; return s
        }())
        var charge = home.expenses[0]
        charge.kind = .fixed
        await home.save(charge, isNew: false)
        var list = try await repo.fetchSubscriptions()
        XCTAssertEqual(list[0].kind, .variable)

        charge.kind = .variable
        await home.save(charge, isNew: false)
        charge.kind = .fixed
        await home.save(charge, isNew: false, appliesToNextCharges: true)
        list = try await repo.fetchSubscriptions()
        XCTAssertEqual(list[0].kind, .fixed)
        XCTAssertEqual(list[0].amountCents, 2_000, "solo pasa lo que cambió")
    }

    func testSubscriptionsTabCancelWithAndWithoutThisMonthsCharge() async throws {
        let (_, repo, _) = try await makeHome()
        let now = self.now
        let vm = SubscriptionsViewModel(repository: repo, expenses: repo, now: { now })
        await vm.load()
        XCTAssertEqual(vm.monthlyTotalCents, 1_500)
        let item = try XCTUnwrap(vm.active.first)
        let charge = try XCTUnwrap(vm.chargesThisMonth[item.id])

        await vm.cancel(item)
        XCTAssertEqual(vm.cancelled.count, 1)
        XCTAssertEqual(vm.monthlyTotalCents, 0)
        XCTAssertNotNil(vm.chargesThisMonth[item.id])

        await vm.reactivate(item)
        XCTAssertEqual(vm.active.first?.nextChargeOn, F.date(2027, 1, 5, 0))
        await vm.cancel(item, deleting: charge)
        XCTAssertNil(vm.chargesThisMonth[item.id])
        XCTAssertNil(vm.alert)
    }

    func testClearCancelledKeepsExpensesAndActiveOnes() async throws {
        let (home, repo, id) = try await makeHome()
        let now = self.now
        let vm = SubscriptionsViewModel(repository: repo, expenses: repo, now: { now })
        await vm.load()
        await vm.removeCancelled(vm.active)
        XCTAssertEqual(vm.active.map(\.id), [id], "una activa no se quita")

        await vm.cancel(vm.active[0])
        await vm.removeCancelled(vm.cancelled)
        XCTAssertTrue(vm.subscriptions.isEmpty)
        XCTAssertNil(vm.alert)
        let all = try await repo.fetchExpenses(in: everything)
        XCTAssertEqual(all.count, 3)
        await home.load()
        XCTAssertFalse(home.isActiveSubscriptionCharge(home.expenses[0]))
    }

    func testDetailEditsFutureChargesAndDeletesOne() async throws {
        let (_, repo, _) = try await makeHome()
        let item = try await repo.fetchSubscriptions()[0]
        let vm = SubscriptionDetailViewModel(subscription: item, repository: repo, expenses: repo, currency: "USD")
        await vm.loadCharges()
        XCTAssertEqual(vm.charges.count, 3)
        XCTAssertFalse(vm.canSave)

        vm.setAmountText("18")
        vm.kind = .fixed
        let saved = await vm.save()
        XCTAssertTrue(saved)
        let updated = try await repo.fetchSubscriptions()[0]
        XCTAssertEqual(updated.amountCents, 1_800)
        XCTAssertEqual(updated.kind, .fixed)

        let deleted = await vm.delete(vm.charges[1], cancelling: false)
        XCTAssertTrue(deleted)
        let charges = try await repo.fetchCharges(subscriptionId: item.id)
        XCTAssertEqual(charges.map(\.amountCents), [1_500, 1_500], "los anteriores no cambian de monto")
        let after = try await repo.fetchSubscriptions()[0]
        XCTAssertTrue(after.isActive)
    }
}
