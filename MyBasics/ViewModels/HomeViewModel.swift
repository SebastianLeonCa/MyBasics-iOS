import SwiftUI

@Observable
final class HomeViewModel {
    private let repository: any ExpenseRepository
    private let subscriptions: (any SubscriptionRepository)?
    private let cache: (any ExpenseCache)?
    /// Usuario actual, para guardar la caché por cuenta.
    private let userId: () -> UUID?
    private let now: () -> Date

    /// Inicio del mes que se está mirando.
    private(set) var month: Date
    var filter: KindFilter = .all {
        didSet { selectedCategoryId = nil }
    }
    /// Categoría resaltada en el gráfico (nil = ninguna).
    private(set) var selectedCategoryId: UUID?
    private(set) var expenses: [Expense] = []
    /// Para saber, al borrar un cobro, si tiene sentido preguntar por los próximos.
    private(set) var activeSubscriptionIds: Set<UUID> = []
    private var hasSynced = false
    private(set) var isLoading = false
    /// true cuando ya se cargó el mes actual al menos una vez.
    private(set) var hasLoaded = false
    /// Error de la carga del mes (se muestra en lugar de la lista, con "Reintentar").
    private(set) var loadError: String?
    /// Lo que se ve viene de la caché local (aún no confirmado por el servidor).
    private(set) var isShowingCachedData = false
    /// Error de una acción (guardar, eliminar): se muestra como alerta.
    var alert: UserFacingError?

    /// Contadores que disparan la vibración (`.sensoryFeedback`) en la vista.
    private(set) var savedFeedback = 0
    private(set) var deletedFeedback = 0
    private(set) var errorFeedback = 0

    init(
        repository: any ExpenseRepository,
        subscriptions: (any SubscriptionRepository)? = nil,
        cache: (any ExpenseCache)? = nil,
        userId: @escaping () -> UUID? = { nil },
        now: @escaping () -> Date = { .now }
    ) {
        self.repository = repository
        self.subscriptions = subscriptions
        self.cache = cache
        self.userId = userId
        self.now = now
        self.month = now().startOfMonth()
    }

    // MARK: - Derivados (todo sale de funciones puras de ExpenseAnalytics)

    var filteredExpenses: [Expense] { ExpenseAnalytics.filter(expenses, by: filter) }
    var categoryTotals: [CategoryTotal] { ExpenseAnalytics.categoryTotals(filteredExpenses) }
    var totalCents: Int { ExpenseAnalytics.total(filteredExpenses) }
    var daySections: [DaySection] { ExpenseAnalytics.groupByDay(filteredExpenses) }
    var selectedTotal: CategoryTotal? {
        guard let selectedCategoryId else { return nil }
        return categoryTotals.first { $0.categoryId == selectedCategoryId }
    }

    var monthTitle: String { month.monthTitle() }
    var canGoToNextMonth: Bool { month < now().startOfMonth() }
    /// Primera carga del mes en curso: se muestra un esqueleto.
    var isShowingSkeleton: Bool { !hasLoaded && loadError == nil }

    // MARK: - Navegación

    func showPreviousMonth() { changeMonth(by: -1) }

    func showNextMonth() {
        guard canGoToNextMonth else { return }
        changeMonth(by: 1)
    }

    private func changeMonth(by months: Int) {
        month = month.addingMonths(months)
        selectedCategoryId = nil
        // No mostramos datos del mes anterior bajo el título nuevo.
        expenses = []
        hasLoaded = false
        loadError = nil
        isShowingCachedData = false
    }

    func toggleSelection(_ categoryId: UUID?) {
        Motion.animate(.snappy) {
            selectedCategoryId = (categoryId == selectedCategoryId) ? nil : categoryId
        }
    }

    // MARK: - Suscripciones

    func isActiveSubscriptionCharge(_ expense: Expense) -> Bool {
        expense.subscriptionId.map(activeSubscriptionIds.contains) ?? false
    }

    /// Registra los cobros vencidos. Se llama al abrir la app y al volver a ella.
    /// Si falla (p. ej. sin conexión) no avisa: `load` ya lo hace, y se reintenta la próxima vez.
    func syncSubscriptions() async {
        guard let subscriptions, let added = try? await subscriptions.syncSubscriptions() else { return }
        // La primera vez también pudo enlazar gastos antiguos: hay que releerlos.
        if added > 0 || !hasSynced { await load() }
        hasSynced = true
    }

    private func refreshActiveSubscriptions() async {
        guard let list = try? await subscriptions?.fetchSubscriptions() else { return }
        activeSubscriptionIds = Set(list.filter(\.isActive).map(\.id))
    }

    /// Lleva a la suscripción solo los campos que cambiaron en este cobro.
    private func applyChanges(from old: Expense, to new: Expense) async throws {
        guard let subscriptions, let id = new.subscriptionId,
              var target = try await subscriptions.fetchSubscriptions().first(where: { $0.id == id }) else { return }
        let original = target
        if old.amountCents != new.amountCents { target.amountCents = new.amountCents }
        if old.kind != new.kind { target.kind = new.kind }
        if old.note != new.note { target.name = new.note }
        if old.categoryId != new.categoryId { target.categoryId = new.categoryId }
        let shares = new.debts.map(SubscriptionShare.init)
        // También si con el monto nuevo lo que te debían ya no cabe.
        if old.debts.map(SubscriptionShare.init) != shares || target.owedCents > target.amountCents {
            target.shares = shares
        }
        if target != original { try await subscriptions.updateSubscription(target) }
    }

    // MARK: - Datos

    func load() async {
        await loadExpenses()
        await refreshActiveSubscriptions()
    }

    private func loadExpenses() async {
        let requested = month
        // Abrir rápido: si hay caché de este mes, se muestra ya y luego se refresca.
        if !hasLoaded, let cached = cachedExpenses(for: requested) {
            expenses = cached
            hasLoaded = true
            isShowingCachedData = true
        }

        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await repository.fetchExpenses(in: requested.monthInterval())
            guard requested == month else { return }   // el usuario ya cambió de mes
            Motion.animate {
                expenses = result
                hasLoaded = true
                loadError = nil
                isShowingCachedData = false
                if selectedTotal == nil { selectedCategoryId = nil }
            }
            storeCache()
        } catch is CancellationError {
            return
        } catch {
            guard requested == month else { return }
            if hasLoaded {
                // Ya hay datos en pantalla (o de la caché): los dejamos y avisamos.
                alert = UserFacingError(
                    error,
                    title: isShowingCachedData
                        ? String(localized: "Mostrando datos guardados")
                        : String(localized: "Algo salió mal"),
                    retry: { [weak self] in await self?.load() })
            } else {
                loadError = UserFacingError.describe(error)
            }
        }
    }

    // MARK: - Caché (solo el mes en curso)

    private var isCurrentMonth: Bool { month == now().startOfMonth() }

    private func cachedExpenses(for month: Date) -> [Expense]? {
        guard let cache, let userId = userId(), month == now().startOfMonth() else { return nil }
        return cache.expenses(for: month, userId: userId)
    }

    private func storeCache() {
        guard let cache, let userId = userId(), isCurrentMonth, !isShowingCachedData else { return }
        cache.store(expenses, for: month, userId: userId)
    }

    /// Guardado optimista: se ve al instante; si el servidor falla, se revierte y se ofrece reintentar.
    /// `appliesToNextCharges`: los cambios de este cobro pasan también a su suscripción.
    func save(_ expense: Expense, isNew: Bool, appliesToNextCharges: Bool = false) async {
        let previous = expenses.first { $0.id == expense.id }
        applyLocally(expense)
        savedFeedback += 1
        do {
            let saved = isNew ? try await repository.create(expense) : try await repository.update(expense)
            // Antes de mostrarlo como guardado: si esto falla, "Reintentar" repite todo.
            if appliesToNextCharges, let previous { try await applyChanges(from: previous, to: expense) }
            applyLocally(saved)   // versión del servidor (con la categoría embebida)
            storeCache()
            if expense.startsSubscription {
                await syncSubscriptions()   // cobros pendientes si la fecha era de meses atrás
                await refreshActiveSubscriptions()
            }
        } catch {
            Motion.animate {
                expenses.removeAll { $0.id == expense.id }
                if let previous { expenses.append(previous) }
            }
            errorFeedback += 1
            alert = UserFacingError(
                error,
                title: String(localized: "No se pudo guardar el gasto"),
                retry: { [weak self] in 
                    await self?.save(expense, isNew: isNew, appliesToNextCharges: appliesToNextCharges)
                })
        }
    }

    /// Eliminación optimista con rollback. `cancelling`: detiene también los próximos cobros.
    func delete(_ expense: Expense, cancelling: Bool = false) async {
        Motion.animate {
            expenses.removeAll { $0.id == expense.id }
            if selectedTotal == nil { selectedCategoryId = nil }
        }
        deletedFeedback += 1
        do {
            if cancelling, let id = expense.subscriptionId {
                try await subscriptions?.setSubscription(id: id, active: false)
                activeSubscriptionIds.remove(id)
            }
            try await repository.delete(id: expense.id)
            storeCache()
        } catch {
            applyLocally(expense)
            errorFeedback += 1
            alert = UserFacingError(
                error,
                title: String(localized: "No se pudo eliminar el gasto"),
                retry: { [weak self] in await self?.delete(expense, cancelling: cancelling) })
        }
    }

    /// Inserta/reemplaza en la lista si pertenece al mes visible (si no, lo quita).
    private func applyLocally(_ expense: Expense) {
        Motion.animate {
            expenses.removeAll { $0.id == expense.id }
            if month.monthInterval().contains(expense.spentAt) {
                expenses.append(expense)
            }
            if selectedTotal == nil { selectedCategoryId = nil }
        }
    }
}
