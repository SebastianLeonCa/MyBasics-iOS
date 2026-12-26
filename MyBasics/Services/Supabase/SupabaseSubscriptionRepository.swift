import Foundation
import Supabase

final class SupabaseSubscriptionRepository: SubscriptionRepository {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func syncSubscriptions() async throws -> Int {
        try await client
            .rpc("sync_subscriptions", params: SyncSubscriptionsParams())
            .execute()
            .value
    }

    func fetchSubscriptions() async throws -> [Subscription] {
        try await client
            .from("subscriptions")
            .select(SupabaseQuery.subscriptionColumns)
            .order("next_charge_on")
            .execute()
            .value
    }

    func fetchCharges(subscriptionId: UUID) async throws -> [Expense] {
        try await client
            .from("expenses")
            .select(SupabaseQuery.expenseColumns)
            .eq("subscription_id", value: subscriptionId)
            .order("spent_at", ascending: false)
            .execute()
            .value
    }

    func updateSubscription(_ subscription: Subscription) async throws {
        let updated: [IDRow] = try await client
            .from("subscriptions")
            .update(SubscriptionUpdatePayload(subscription))
            .eq("id", value: subscription.id)
            .select("id")
            .execute()
            .value
        if updated.isEmpty { throw RepositoryError.notFound }
    }

    func removeCancelledSubscriptions(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        let deleted: [IDRow] = try await client
            .from("subscriptions")
            .delete()
            .in("id", values: ids)
            .not("cancelled_at", operator: .is, value: "null")
            .select("id")
            .execute()
            .value
        if deleted.isEmpty { throw RepositoryError.notFound }
    }

    func setSubscription(id: UUID, active: Bool) async throws {
        try await client
            .rpc("set_subscription_active", params: SetSubscriptionActiveParams(p_id: id, p_active: active))
            .execute()
    }
}
