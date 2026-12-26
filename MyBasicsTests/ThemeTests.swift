import SwiftUI
import XCTest
@testable import MyBasics

/// El texto se lee en ambos modos: contraste WCAG AA (4.5:1; 3:1 para lo secundario de apoyo).
@MainActor
final class ThemeTests: XCTestCase {
    private func luminance(_ color: Color, _ scheme: ColorScheme) -> Double {
        var env = EnvironmentValues()
        env.colorScheme = scheme
        let c = color.resolve(in: env)
        return 0.2126 * Double(c.linearRed) + 0.7152 * Double(c.linearGreen) + 0.0722 * Double(c.linearBlue)
    }

    private func contrast(_ a: Color, _ b: Color, _ scheme: ColorScheme) -> Double {
        let (x, y) = (luminance(a, scheme), luminance(b, scheme))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testTextContrastInBothModes() {
        let pairs: [(String, Color, Color, Double)] = [
            ("accent/surface", Theme.accent, Theme.surface, 4.5),
            ("accent/background", Theme.accent, Theme.background, 4.5),
            ("secondary/surface", Theme.textSecondary, Theme.surface, 4.5),
            ("secondary/background", Theme.textSecondary, Theme.background, 4.5),
            ("secondary/raised", Theme.textSecondary, Theme.surfaceRaised, 4.5),
            ("tertiary/surface", Theme.textTertiary, Theme.surface, 3),
            ("tertiary/background", Theme.textTertiary, Theme.background, 3),
            ("positive/surface", Theme.positive, Theme.surface, 4.5),
            ("negative/surface", Theme.negative, Theme.surface, 4.5),
            ("negative/background", Theme.negative, Theme.background, 4.5),
            ("onAccent/accentFill", Theme.onAccent, Theme.accentFill, 4.5),
            ("onPrimary/primaryFill", Theme.onPrimary, Theme.primaryFill, 4.5),
            ("barItem/bar", Theme.barItem, Theme.bar, 4.5),
            ("barAccent/bar", Theme.barAccent, Theme.bar, 4.5),
        ]
        for scheme in [ColorScheme.light, .dark] {
            for (name, a, b, minimum) in pairs {
                XCTAssertGreaterThanOrEqual(contrast(a, b, scheme), minimum, "\(name) en \(scheme)")
            }
        }
        XCTAssertGreaterThan(luminance(Theme.background, .light), luminance(Theme.background, .dark))
    }

    func testAppearanceMatchesChoice() {
        XCTAssertEqual(AppAppearance.allCases, [.light, .dark])
        XCTAssertEqual(AppAppearance(rawValue: "light")?.colorScheme, .light)
        XCTAssertEqual(AppAppearance(rawValue: "dark")?.colorScheme, .dark)
    }
}
