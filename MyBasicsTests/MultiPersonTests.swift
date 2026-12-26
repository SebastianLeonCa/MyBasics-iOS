import XCTest
@testable import MyBasics

@MainActor
final class MultiPersonTests: XCTestCase {
    private typealias F = Fixtures

    private func makeViewModel(total: String, editing: Expense? = nil) -> AddExpenseViewModel {
        let vm = AddExpenseViewModel(
            editing: editing, categoryRepository: MockCategoryRepository(categories: [F.food]), currency: "USD")
        vm.setAmountText(total)
        vm.categoryId = F.food.id
        vm.hasDebt = true
        return vm
    }

    func testAddingPeopleSplitsEvenlyAndNeverExceedsTotal() throws {
        let vm = makeViewModel(total: "10")
        vm.setShareName("Ana", for: vm.shares[0].id)
        vm.setShareName("Luis", for: vm.addPerson())
        XCTAssertEqual(vm.shares.map(\.amount), [.part(3), .part(3)])
        XCTAssertEqual(vm.owedCents, 666)
        XCTAssertEqual(vm.netAfterReimbursementCents, 334, "el centavo sobrante es tuyo")

        let debts = try XCTUnwrap(vm.makeExpense()).debts
        XCTAssertEqual(debts.map(\.counterpartyName), ["Ana", "Luis"])
        XCTAssertEqual(debts.map(\.amountCents), [333, 333])
        XCTAssertEqual(Set(debts.map(\.id)).count, 2)

        vm.removePerson(vm.shares[1].id)
        XCTAssertEqual(vm.owedCents, 500, "vuelve a la mitad")
        vm.removePerson(vm.shares[0].id)
        XCTAssertEqual(vm.shares.count, 1, "siempre queda una persona")
    }

    func testHundredPercentIsAllowedButNothingMore() {
        let vm = makeViewModel(total: "20")
        vm.setShareName("Ana", for: vm.shares[0].id)
        vm.setSharePart(1, for: vm.shares[0].id)
        XCTAssertEqual(vm.owedCents, 2_000)
        XCTAssertEqual(vm.netAfterReimbursementCents, 0)
        XCTAssertTrue(vm.canSave)

        let luis = vm.addPerson()
        vm.setShareName("Luis", for: luis)
        vm.setShareAmountText("0.01", for: luis)
        XCTAssertEqual(vm.shareProblem, .exceedsTotal)
        XCTAssertFalse(vm.canSave)
    }

    func testMixesPercentAndTypedAmounts() {
        let vm = makeViewModel(total: "40")
        vm.setShareName("Ana", for: vm.shares[0].id)
        vm.setSharePart(4, for: vm.shares[0].id)
        let luis = vm.addPerson()
        XCTAssertEqual(vm.shareProblem, .missingPerson)
        vm.setShareName("Luis", for: luis)
        vm.setShareAmountText("", for: luis)
        XCTAssertEqual(vm.shareProblem, .missingAmount)
        vm.setShareAmountText("15", for: luis)
        XCTAssertNil(vm.shareProblem)
        XCTAssertEqual(vm.owedCents, 2_500)

        vm.setAmountText("80")
        XCTAssertEqual(vm.owedCents, 3_500, "el porcentaje sigue al total; lo escrito no")
        vm.setAmountText("10")
        XCTAssertEqual(vm.shareProblem, .exceedsTotal)
    }

    func testEditingKeepsEveryPersonAndTheirPaidState() throws {
        var dinner = F.expense(F.food, units: 30, at: F.date(2026, 10, 6))
        dinner.debts = [Debt(counterpartyName: "Ana", amountCents: 1_000, direction: .theyOweMe, isSettled: true),
                        Debt(counterpartyName: "Luis", amountCents: 1_000, direction: .theyOweMe)]
        let vm = AddExpenseViewModel(
            editing: dinner, categoryRepository: MockCategoryRepository(categories: [F.food]), currency: "USD")
        XCTAssertEqual(try XCTUnwrap(vm.makeExpense()).debts, dinner.debts)
        vm.removePerson(dinner.debts[1].id)
        XCTAssertEqual(try XCTUnwrap(vm.makeExpense()).debts, [dinner.debts[0]])
    }

    func testSharedSubscriptionRepeatsDebtsUnpaid() async throws {
        var now = F.date(2026, 10, 5, 13)
        let repo = MockExpenseRepository(categories: { [F.food] }, now: { now })
        let home = HomeViewModel(repository: repo, subscriptions: repo, now: { now })
        var expense = F.expense(F.food, units: 15, at: now, note: "Netflix")
        expense.debts = [Debt(counterpartyName: "Ana", amountCents: 500, direction: .theyOweMe, isSettled: true),
                         Debt(counterpartyName: "Luis", amountCents: 500, direction: .theyOweMe)]
        expense.startsSubscription = true
        _ = try await repo.create(expense)

        now = F.date(2026, 11, 6)
        await home.syncSubscriptions()
        home.showNextMonth()
        await home.load()
        var november = try XCTUnwrap(home.expenses.first)
        XCTAssertEqual(november.debts.map(\.counterpartyName), ["Ana", "Luis"])
        XCTAssertTrue(november.debts.allSatisfy { !$0.isSettled && $0.amountCents == 500 })

        // Quitar a Luis y aplicarlo a los próximos cobros.
        november.debts.removeLast()
        await home.save(november, isNew: false, appliesToNextCharges: true)
        XCTAssertNil(home.alert)
        let subscription = try await repo.fetchSubscriptions()[0]
        XCTAssertEqual(subscription.shares.map(\.counterpartyName), ["Ana"])

        // En el detalle no se puede bajar el monto por debajo de lo que te deben.
        let detail = SubscriptionDetailViewModel(
            subscription: subscription, repository: repo, expenses: repo, currency: "USD")
        detail.setAmountText("4")
        XCTAssertTrue(detail.sharesExceedAmount)
        XCTAssertFalse(detail.canSave)
        detail.removeShare(detail.shares[0])
        XCTAssertTrue(detail.canSave)
    }
}
