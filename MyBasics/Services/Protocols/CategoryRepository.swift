import Foundation

protocol CategoryRepository: AnyObject {
    /// Puede responder desde memoria: casi nunca cambian y se piden en cada gasto nuevo.
    func fetchCategories() async throws -> [Category]
    /// Siempre desde el servidor.
    func refreshCategories() async throws -> [Category]
    func create(_ category: Category) async throws -> Category
}

extension CategoryRepository {
    func refreshCategories() async throws -> [Category] { try await fetchCategories() }
}
