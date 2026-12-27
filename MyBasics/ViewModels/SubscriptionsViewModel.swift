import Foundation

@Observable
final class SubscriptionsViewModel {
    private let repository: any SubscriptionRepository
    private let expenses: any ExpenseRepository
    private let now: () -> Date

    private(set) var subscriptions: [Subscription] = []
    /// Último cobro de este mes de cada suscripción (para poder borrarlo junto con ella).
    private(set) var chargesThisMonth: [UUID: Expense] = [:]
    private(set) var hasLoaded = false
    private(set) var loadError: String?
    var alert: UserFacingError?

    init(
        repository: any SubscriptionRepository, expenses: any ExpenseRepository,
        now: @escaping () -> Date = { .now }
    ) {
        self.repository = repository
        self.expenses = expenses
        self.now = now
    }

    /// Próximo cobro primero (así las devuelve el repositorio).
    var active: [Subscription] { subscriptions.filter(\.isActive) }
    var cancelled: [Subscription] { subscriptions.filter { !$0.isActive } }
    var monthlyTotalCents: Int { active.reduce(0) { $0 + $1.amountCents } }

    /// `syncing`: registra antes los cobros vencidos (al abrir la app ya se hizo).
    func load(syncing: Bool = false) async {
        do {
            if syncing { try await repository.syncSubscriptions() }
            async let subscriptionList = repository.fetchSubscriptions()
            async let monthExpenses = expenses.fetchExpenses(in: now().monthInterval())
            let (list, month) = try await (subscriptionList, monthExpenses)
            Motion.animate {
                subscriptions = list
                chargesThisMonth = Dictionary(
                    month.compactMap { e in e.subscriptionId.map { ($0, e) } },
                    uniquingKeysWith: { $0.spentAt >= $1.spentAt ? $0 : $1 })
                hasLoaded = true
                loadError = nil
            }
        } catch is CancellationError {
            return
        } catch {
            if hasLoaded { alert = UserFacingError(error) } else { loadError = UserFacingError.describe(error) }
        }
    }

    /// Detiene los próximos cobros. Con `charge`, además borra ese cobro.
    func cancel(_ subscription: Subscription, deleting charge: Expense? = nil) async {
        do {
            try await repository.setSubscription(id: subscription.id, active: false)
            if let charge { try await expenses.delete(id: charge.id) }
        } catch {
            alert = UserFacingError(
                error, title: String(localized: "No se pudo eliminar la suscripción"),
                retry: { [weak self] in await self?.cancel(subscription, deleting: charge) })
        }
        await load()
    }

    /// Quita canceladas de la lista; los gastos ya registrados no se tocan.
    func removeCancelled(_ items: [Subscription]) async {
        do {
            try await repository.removeCancelledSubscriptions(ids: items.map(\.id))
        } catch {
            alert = UserFacingError(
                error, title: String(localized: "No se pudo limpiar la lista"),
                retry: { [weak self] in await self?.removeCancelled(items) })
        }
        await load()
    }

    func reactivate(_ subscription: Subscription) async {
        do {
            try await repository.setSubscription(id: subscription.id, active: true)
        } catch {
            alert = UserFacingError(error, retry: { [weak self] in await self?.reactivate(subscription) })
        }
        await load()
    }
}

/// Detalle: editar los próximos cobros y ver o borrar los anteriores.
@Observable
final class SubscriptionDetailViewModel {
    let subscription: Subscription
    let currency: String
    private let repository: any SubscriptionRepository
    private let expenses: any ExpenseRepository

    var name: String
    var kind: ExpenseKind
    private(set) var amountText: String
    private(set) var shares: [SubscriptionShare]
    private(set) var charges: [Expense] = []
    private(set) var hasLoaded = false
    private(set) var isSaving = false
    var alert: UserFacingError?

    init(
        subscription: Subscription, repository: any SubscriptionRepository,
        expenses: any ExpenseRepository, currency: String
    ) {
        self.subscription = subscription
        self.repository = repository
        self.expenses = expenses
        self.currency = currency
        name = subscription.name ?? ""
        kind = subscription.kind
        shares = subscription.shares
        amountText = CurrencyFormatter.inputString(fromCents: subscription.amountCents, currency: currency)
    }

    var usesDecimals: Bool { CurrencyFormatter.inputDecimals(for: currency) > 0 }

    var amountCents: Int? {
        // Sin tocar, se conserva exacto.
        amountText == CurrencyFormatter.inputString(fromCents: subscription.amountCents, currency: currency)
            ? subscription.amountCents
            : CurrencyFormatter.cents(fromInput: amountText, currency: currency)
    }

    private var edited: Subscription? {
        guard let amountCents, amountCents > 0 else { return nil }
        var copy = subscription
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.name = trimmed.isEmpty ? nil : trimmed
        copy.amountCents = amountCents
        copy.kind = kind
        copy.shares = shares
        return copy
    }

    var sharesExceedAmount: Bool { edited.map { $0.owedCents > $0.amountCents } ?? false }

    var canSave: Bool { !isSaving && edited != nil && edited != subscription && !sharesExceedAmount }

    func removeShare(_ share: SubscriptionShare) {
        if let i = shares.firstIndex(of: share) { shares.remove(at: i) }
    }

    func setAmountText(_ text: String) {
        amountText = CurrencyFormatter.sanitizeInput(text, currency: currency)
    }

    func loadCharges() async {
        do {
            charges = try await repository.fetchCharges(subscriptionId: subscription.id)
            hasLoaded = true
        } catch is CancellationError {
            return
        } catch {
            alert = UserFacingError(error, retry: { [weak self] in await self?.loadCharges() })
        }
    }

    /// true si se guardó (la vista se cierra).
    func save() async -> Bool {
        guard canSave, let edited else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            try await repository.updateSubscription(edited)
            return true
        } catch {
            alert = UserFacingError(error, title: String(localized: "No se pudo guardar la suscripción"))
            return false
        }
    }

    /// Borra un cobro y, si se pide, detiene los próximos. true si todo salió bien.
    func delete(_ charge: Expense, cancelling: Bool) async -> Bool {
        do {
            if cancelling { try await repository.setSubscription(id: subscription.id, active: false) }
            try await expenses.delete(id: charge.id)
            Motion.animate { charges.removeAll { $0.id == charge.id } }
            return true
        } catch {
            alert = UserFacingError(error, title: String(localized: "No se pudo eliminar el gasto"))
            return false
        }
    }
}
