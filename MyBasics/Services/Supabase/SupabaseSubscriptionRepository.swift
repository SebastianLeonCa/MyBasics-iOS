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

    func setSubscription(id: UUID, active: Bool) async throws {
        try await client
            .rpc("set_subscription_active", params: SetSubscriptionActiveParams(p_id: id, p_active: active))
            .execute()
    }
}
