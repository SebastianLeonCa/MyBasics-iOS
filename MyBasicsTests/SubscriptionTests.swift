import XCTest
@testable import MyBasics

final class SubscriptionTests: XCTestCase {
    private typealias F = Fixtures
    private let subs = MyBasics.Category(name: MyBasics.Category.subscriptionsName, colorHex: "#5E60CE",
                                         icon: "repeat", isDefault: true)

    private func repository(_ expenses: [Expense], now: @escaping () -> Date) -> MockExpenseRepository {
        MockExpenseRepository(expenses: expenses, categories: { [self.subs, F.food] }, now: now)
    }

    private let everything = DateInterval(start: .distantPast, end: .distantFuture)

    func testShortMonthsUseLastDayAndReturnToOriginalDay() {
        let feb = SubscriptionSchedule.nextCharge(after: F.date(2027, 1, 31), day: 31)
        XCTAssertEqual(feb, F.date(2027, 2, 28, 0))
        XCTAssertEqual(SubscriptionSchedule.nextCharge(after: feb, day: 31), F.date(2027, 3, 31, 0))
        XCTAssertEqual(SubscriptionSchedule.nextCharge(after: F.date(2026, 12, 15), day: 15), F.date(2027, 1, 15, 0))
    }

    @MainActor
    func testMarkedExpenseChargesEveryMonthWithoutDuplicates() async throws {
        var now = F.date(2026, 10, 5, 13)
        let repo = repository([], now: { now })
        var expense = F.expense(subs, units: 15, at: now, note: "Netflix")
        expense.startsSubscription = true
        let saved = try await repo.create(expense)
        XCTAssertNotNil(saved.subscriptionId)
        XCTAssertFalse(saved.startsSubscription)

        var added = try await repo.syncSubscriptions()
        XCTAssertEqual(added, 0, "aún no llega el día")
        now = F.date(2026, 12, 5, 0, 1)
        added = try await repo.syncSubscriptions()
        XCTAssertEqual(added, 2, "noviembre y diciembre")
        added = try await repo.syncSubscriptions()
        XCTAssertEqual(added, 0)

        let charges = try await repo.fetchExpenses(in: everything)
        XCTAssertEqual(charges.map(\.spentAt), [F.date(2026, 12, 5, 0), F.date(2026, 11, 5, 0), F.date(2026, 10, 5, 13)])
        XCTAssertTrue(charges.allSatisfy { $0.kind == .variable && $0.subscriptionId == saved.subscriptionId })
    }

    @MainActor
    func testCancelStopsChargesAndReactivateSkipsMissedOnes() async throws {
        var now = F.date(2026, 10, 5, 13)
        let repo = repository([], now: { now })
        var expense = F.expense(subs, units: 15, at: now, note: "Netflix")
        expense.startsSubscription = true
        let saved = try await repo.create(expense)
        let id = try XCTUnwrap(saved.subscriptionId)

        try await repo.setSubscription(id: id, active: false)
        now = F.date(2026, 12, 20)
        var added = try await repo.syncSubscriptions()
        XCTAssertEqual(added, 0)
        try await repo.setSubscription(id: id, active: true)
        added = try await repo.syncSubscriptions()
        XCTAssertEqual(added, 0)
        let list = try await repo.fetchSubscriptions()
        XCTAssertEqual(list.first?.nextChargeOn, F.date(2027, 1, 5, 0))
    }

    @MainActor
    func testImportsOldExpensesOnceKeepingThemIntact() async throws {
        let now = F.date(2026, 10, 14, 15)
        let old = [
            F.expense(subs, units: 15, kind: .fixed, at: F.date(2026, 10, 5), note: "Netflix"),
            F.expense(subs, units: 14, kind: .fixed, at: F.date(2026, 9, 5), note: "netflix "),
            F.expense(subs, units: 9, kind: .fixed, at: F.date(2026, 7, 8), note: "Disney+"),
            F.expense(F.food, units: 20, at: F.date(2026, 10, 1), note: "Netflix"),
        ]
        let repo = repository(old, now: { now })
        let added = try await repo.syncSubscriptions()
        XCTAssertEqual(added, 0)

        let list = try await repo.fetchSubscriptions()
        XCTAssertEqual(list.filter(\.isActive).map(\.name), ["Netflix"])
        XCTAssertEqual(list.filter { !$0.isActive }.map(\.name), ["Disney+"])
        XCTAssertEqual(list.first(where: \.isActive)?.amountCents, 1_500)
        XCTAssertTrue(list.allSatisfy { $0.kind == .variable })

        let after = try await repo.fetchExpenses(in: everything)
        XCTAssertEqual(after.count, 4)
        XCTAssertEqual(after.filter { $0.kind == .fixed }.count, 3, "los anteriores siguen fijos")
        XCTAssertEqual(after.filter { $0.subscriptionId == nil }.count, 1, "otra categoría no se enlaza")
    }

    func testDecodesSubscriptionAndEncodesNewFields() throws {
        let json = #"""
        {"id": "a3f1c2d4-8b7e-4c1a-9f10-2d5e6a7b8c90", "category_id": "5b2e0c11-0000-4000-8000-000000000001",
         "name": "Netflix", "amount_cents": 1500, "kind": "variable", "charge_day": 31,
         "next_charge_on": "2027-02-28", "cancelled_at": null, "category": {"name": "Suscripciones"}}
        """#
        let s = try JSONCoding.makeDecoder().decode(Subscription.self, from: Data(json.utf8))
        XCTAssertEqual(s.nextChargeOn, F.date(2027, 2, 28, 0), "sin corrimiento por zona horaria")
        XCTAssertTrue(s.isActive)

        var expense = F.expense(subs, units: 15, at: F.date(2026, 10, 5))
        expense.startsSubscription = true
        let data = try JSONCoding.makeEncoder().encode(SaveExpenseParams(expense))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let p = try XCTUnwrap(object["p_expense"] as? [String: Any])
        XCTAssertEqual(p["starts_subscription"] as? Bool, true)
        XCTAssertEqual(p["timezone"] as? String, TimeZone.current.identifier)
    }
}
