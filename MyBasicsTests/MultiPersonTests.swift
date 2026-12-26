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

    func testNewPeopleStartEmptyAndNobodyElseChanges() throws {
        let vm = makeViewModel(total: "10")
        let ana = vm.shares[0].id
        vm.setShareName("Ana", for: ana)
        vm.setSharePart(3, for: ana)
        let luis = try XCTUnwrap(vm.addPerson())
        vm.setShareName("Luis", for: luis)
        vm.setSharePart(2, for: luis)
        let eva = try XCTUnwrap(vm.addPerson())
        XCTAssertEqual(vm.shares.map(\.amount), [.part(3), .part(2), .typed("")])

        vm.setShareName("Eva", for: eva)
        XCTAssertEqual(vm.shareProblem, .missingAmount, "hay que ponerle un monto")
        XCTAssertFalse(vm.canUsePart(4, for: eva), "33% + 50% + 25% no cabe")
        vm.setShareAmountText("1", for: eva)
        XCTAssertNil(vm.shareProblem)

        let debts = try XCTUnwrap(vm.makeExpense()).debts
        XCTAssertEqual(debts.map(\.counterpartyName), ["Ana", "Luis", "Eva"])
        XCTAssertEqual(debts.map(\.amountCents), [333, 500, 100])

        vm.removePerson(eva)
        XCTAssertEqual(vm.shares.map(\.amount), [.part(3), .part(2)])
        vm.removePerson(luis)
        vm.removePerson(ana)
        XCTAssertEqual(vm.shares.count, 1, "siempre queda una persona")
    }

    func testThreeThirdsNeverExceedTheTotal() throws {
        let vm = makeViewModel(total: "0.50")
        vm.setSharePart(3, for: vm.shares[0].id)
        for _ in 0..<2 { vm.setSharePart(3, for: try XCTUnwrap(vm.addPerson())) }
        XCTAssertEqual(vm.owedCents, 48)
        XCTAssertEqual(vm.netAfterReimbursementCents, 2, "lo que sobra al redondear es tuyo")
    }

    func testHundredPercentIsAllowedButNothingMore() {
        let vm = makeViewModel(total: "20")
        vm.setShareName("Ana", for: vm.shares[0].id)
        vm.setSharePart(1, for: vm.shares[0].id)
        XCTAssertEqual(vm.owedCents, 2_000)
        XCTAssertEqual(vm.netAfterReimbursementCents, 0)
        XCTAssertTrue(vm.canSave)

        XCTAssertFalse(vm.canAddPerson)
        XCTAssertNil(vm.addPerson(), "ya no queda nada que repartir")
        XCTAssertEqual(vm.shares.count, 1)
    }

    func testPercentsThatDontFitAreDisabled() throws {
        let vm = makeViewModel(total: "20")
        let ana = vm.shares[0].id
        vm.setShareName("Ana", for: ana)
        vm.setSharePart(4, for: ana)
        let luis = try XCTUnwrap(vm.addPerson())
        vm.setShareName("Luis", for: luis)

        XCTAssertFalse(vm.canUsePart(1, for: luis), "100% no cabe con el 25% de Ana")
        XCTAssertTrue(vm.canUsePart(2, for: luis))
        vm.setSharePart(1, for: luis)
        XCTAssertEqual(vm.shares[1].amount, .typed(""), "se ignora")

        // Un monto escrito que no cabe: solo se marca ese, y se dice el máximo.
        vm.setShareAmountText("16", for: luis)
        XCTAssertFalse(vm.canSave)
        XCTAssertEqual(vm.shares.map(vm.isExceeding), [false, true])
        XCTAssertEqual(vm.exceedingLimit?.cents, 1_500)
        vm.setShareAmountText("15", for: luis)
        XCTAssertTrue(vm.canSave)

        // Si lo que cambia es el total, se marcan todos.
        vm.setAmountText("10")
        XCTAssertEqual(vm.shares.map(vm.isExceeding), [true, true])

        vm.setAmountText("")
        vm.setSharePart(2, for: luis)
        XCTAssertFalse(vm.canUsePart(1, for: ana), "también antes de escribir el total")
        XCTAssertTrue(vm.canUsePart(2, for: ana))
    }

    func testMixesPercentAndTypedAmounts() throws {
        let vm = makeViewModel(total: "40")
        vm.setShareName("Ana", for: vm.shares[0].id)
        vm.setSharePart(4, for: vm.shares[0].id)
        let luis = try XCTUnwrap(vm.addPerson())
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
