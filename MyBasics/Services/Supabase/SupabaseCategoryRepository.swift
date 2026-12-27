import Foundation
import Supabase

final class SupabaseCategoryRepository: CategoryRepository {
    private let client: SupabaseClient
    /// En memoria y por usuario: una cuenta nunca ve las categorías de otra.
    private var cached: (userId: UUID, categories: [Category])?

    init(client: SupabaseClient) {
        self.client = client
    }

    func fetchCategories() async throws -> [Category] {
        if let cached, cached.userId == client.auth.currentUser?.id { return cached.categories }
        return try await refreshCategories()
    }

    func refreshCategories() async throws -> [Category] {
        let userId = client.auth.currentUser?.id
        let categories: [Category] = try await client
            .from("categories")
            .select(SupabaseQuery.categoryColumns)
            .order("created_at")
            .execute()
            .value
        if let userId, userId == client.auth.currentUser?.id { cached = (userId, categories) }
        return categories
    }

    func create(_ category: Category) async throws -> Category {
        // user_id lo completa la base de datos con auth.uid().
        let saved: Category = try await client
            .from("categories")
            .insert(CategoryInsert(category))
            .select(SupabaseQuery.categoryColumns)
            .single()
            .execute()
            .value
        cached?.categories.append(saved)
        return saved
    }
}
