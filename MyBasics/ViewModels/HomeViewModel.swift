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
    private(set) var month: Date {
        didSet { monthTitle = month.monthTitle() }
    }
    var filter: KindFilter = .all {
        didSet {
            selectedCategoryId = nil
            recalculate()
        }
    }
    /// Categoría resaltada en el gráfico (nil = ninguna).
    private(set) var selectedCategoryId: UUID?
    private(set) var expenses: [Expense] = [] {
        didSet { recalculate() }
    }
    /// Para saber, al borrar un cobro, si tiene sentido preguntar por los próximos.
    private(set) var activeSubscriptionIds: Set<UUID> = []
    private var hasSynced = false

    /// Meses ya vistos en esta sesión: al volver a uno se muestra al instante y se refresca detrás.
    private var loadedMonths: [Date: [Expense]] = [:]
    /// Carga en curso, para no pedir dos veces lo mismo.
    private var inFlight: (month: Date, task: Task<Void, Never>)?
    private var completedLoads = 0
    /// Cambios locales: una respuesta pedida antes de un cambio no debe pisarlo.
    private var revision = 0
    private var pendingWrites = 0
    private var needsReload = false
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
        let current = now().startOfMonth()
        self.month = current
        self.monthTitle = current.monthTitle()
    }

    // MARK: - Derivados (todo sale de funciones puras de ExpenseAnalytics)

    // Se guardan: la vista los lee varias veces por redibujo y solo cambian con los gastos o el filtro.

    private(set) var filteredExpenses: [Expense] = []
    private(set) var categoryTotals: [CategoryTotal] = []
    private(set) var totalCents = 0
    private(set) var daySections: [DaySection] = []
    private(set) var monthTitle: String

    private func recalculate() {
        filteredExpenses = ExpenseAnalytics.filter(expenses, by: filter)
        categoryTotals = ExpenseAnalytics.categoryTotals(filteredExpenses)
        totalCents = ExpenseAnalytics.total(filteredExpenses)
        daySections = ExpenseAnalytics.groupByDay(filteredExpenses)
    }

    var selectedTotal: CategoryTotal? {
        guard let selectedCategoryId else { return nil }
        return categoryTotals.first { $0.categoryId == selectedCategoryId }
    }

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
        // Lo que ya se conoce de ese mes; si no, vacío (nunca los datos de otro mes).
        let known = loadedMonths[month]
        expenses = known ?? []
        hasLoaded = known != nil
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
    /// Devuelve true si las suscripciones pudieron cambiar.
    @discardableResult
    func syncSubscriptions() async -> Bool {
        guard let subscriptions else { return false }
        let added = try? await subscriptions.syncSubscriptions()
        let isFirst = !hasSynced
        hasSynced = true
        await inFlight?.task.value
        // La primera vez también pudo enlazar gastos antiguos: hay que releerlos.
        let mayHaveLinked = isFirst && expenses.contains { $0.subscriptionId == nil && $0.category?.isSubscriptions == true }
        if let added, added > 0 || mayHaveLinked {
            loadedMonths.removeAll()
            await load()
        } else if isFirst {
            await refreshActiveSubscriptions()
        }
        return isFirst || (added ?? 0) > 0
    }

    /// Deslizar para actualizar: registra cobros vencidos y relee el mes (una sola vez).
    func refresh() async {
        let before = completedLoads
        await syncSubscriptions()
        if completedLoads == before { await load() }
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
        // Antes de la primera sincronización no hace falta: ella las lee al terminar.
        async let subscriptions: Void = hasSynced ? refreshActiveSubscriptions() : ()
        await loadExpenses()
        await subscriptions
    }

    private func loadExpenses() async {
        let requested = month
        // Abrir rápido: si hay caché de este mes, se muestra ya y luego se refresca.
        if !hasLoaded, let cached = cachedExpenses(for: requested) {
            expenses = cached
            hasLoaded = true
            isShowingCachedData = true
        }

        if let inFlight, inFlight.month == requested { return await inFlight.task.value }
        let task = Task { await fetchMonth(requested) }
        inFlight = (requested, task)
        await task.value
        if inFlight?.task == task { inFlight = nil }
    }

    private func fetchMonth(_ requested: Date) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let startRevision = revision
            let result = try await repository.fetchExpenses(in: requested.monthInterval())
            if pendingWrites > 0 {
                needsReload = true   // se relee cuando termine de guardarse
                return
            }
            if revision != startRevision { return await fetchMonth(requested) }
            completedLoads += 1
            loadedMonths[requested] = result
            guard requested == month else { return }   // el usuario ya cambió de mes
            Motion.animate {
                expenses = result
                hasLoaded = true
                loadError = nil
                isShowingCachedData = false
                if selectedTotal == nil { selectedCategoryId = nil }
            }
            storeCache()
            prefetchMonth(before: requested)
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

    /// Deja listo el mes anterior, que es a donde se suele navegar.
    private func prefetchMonth(before month: Date) {
        let previous = month.addingMonths(-1)
        guard loadedMonths[previous] == nil else { return }
        Task { [weak self, repository, revision] in
            guard let result = try? await repository.fetchExpenses(in: previous.monthInterval()),
                  let self, self.revision == revision, self.loadedMonths[previous] == nil else { return }
            self.loadedMonths[previous] = result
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
        pendingWrites += 1
        do {
            let saved = isNew ? try await repository.create(expense) : try await repository.update(expense)
            // Antes de mostrarlo como guardado: si esto falla, "Reintentar" repite todo.
            if appliesToNextCharges, let previous { try await applyChanges(from: previous, to: expense) }
            applyLocally(saved)   // versión del servidor (con la categoría embebida)
            await finishWrite()
            storeCache()
            if expense.startsSubscription {
                await syncSubscriptions()   // cobros pendientes si la fecha era de meses atrás
                await refreshActiveSubscriptions()
            }
        } catch {
            if let previous { applyLocally(previous) } else { removeLocally(expense.id) }
            await finishWrite()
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
        removeLocally(expense.id)
        deletedFeedback += 1
        pendingWrites += 1
        do {
            if cancelling, let id = expense.subscriptionId {
                try await subscriptions?.setSubscription(id: id, active: false)
                activeSubscriptionIds.remove(id)
            }
            try await repository.delete(id: expense.id)
            await finishWrite()
            storeCache()
        } catch {
            applyLocally(expense)
            await finishWrite()
            errorFeedback += 1
            alert = UserFacingError(
                error,
                title: String(localized: "No se pudo eliminar el gasto"),
                retry: { [weak self] in await self?.delete(expense, cancelling: cancelling) })
        }
    }

    /// Inserta/reemplaza el gasto en su mes (en pantalla y en los meses ya vistos).
    private func applyLocally(_ expense: Expense) { updateLocally(id: expense.id, with: expense) }

    private func removeLocally(_ id: UUID) { updateLocally(id: id, with: nil) }

    private func updateLocally(id: UUID, with expense: Expense?) {
        revision += 1
        func updated(_ list: [Expense], in month: Date) -> [Expense] {
            var list = list.filter { $0.id != id }
            if let expense, month.monthInterval().contains(expense.spentAt) { list.append(expense) }
            return list
        }
        for (month, list) in loadedMonths { loadedMonths[month] = updated(list, in: month) }
        Motion.animate {
            expenses = updated(expenses, in: month)
            if selectedTotal == nil { selectedCategoryId = nil }
        }
    }

    /// Si llegó una carga mientras se guardaba, se descartó: ahora sí se relee.
    private func finishWrite() async {
        pendingWrites -= 1
        guard pendingWrites == 0, needsReload else { return }
        needsReload = false
        await inFlight?.task.value
        await loadExpenses()
    }
}
