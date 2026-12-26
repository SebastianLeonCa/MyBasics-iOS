import Foundation

/// Suscripciones mensuales. Se crean guardando un gasto con `startsSubscription`.
protocol SubscriptionRepository: AnyObject {
    /// Registra los cobros vencidos (y, la primera vez, convierte los gastos antiguos en
    /// suscripciones). Devuelve cuántos cobros agregó. Se puede llamar las veces que haga falta.
    @discardableResult
    func syncSubscriptions() async throws -> Int
    /// Todas, activas y canceladas.
    func fetchSubscriptions() async throws -> [Subscription]
    /// Cobros de una suscripción, el más reciente primero.
    func fetchCharges(subscriptionId: UUID) async throws -> [Expense]
    /// Cambia nombre, monto, tipo y categoría de los próximos cobros. Los anteriores no se tocan.
    func updateSubscription(_ subscription: Subscription) async throws
    /// Quita de la lista las canceladas indicadas. Sus cobros se conservan como gastos normales.
    func removeCancelledSubscriptions(ids: [UUID]) async throws
    /// Cancela o reactiva. Reactivar no cobra lo atrasado.
    func setSubscription(id: UUID, active: Bool) async throws
}
