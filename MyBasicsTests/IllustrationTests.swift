import SwiftUI
import XCTest
@testable import MyBasics

@MainActor
final class IllustrationTests: XCTestCase {
    func testEveryDefaultCategoryHasItsOwnIllustration() {
        let kinds = MyBasics.Category.defaults.compactMap { Illustration.Kind(categoryIcon: $0.icon) }
        XCTAssertEqual(kinds.count, MyBasics.Category.defaults.count)
        XCTAssertEqual(Set(kinds).count, kinds.count)
        XCTAssertNil(Illustration.Kind(categoryIcon: "pawprint"), "las demás usan su símbolo")
    }
}
