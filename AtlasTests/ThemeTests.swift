import SwiftUI
import Testing
@testable import Atlas

/// The Field Atlas theme: readable in both appearances, on every surface text is placed on.
@MainActor
@Suite("Theme")
struct ThemeTests {
    private func luminance(_ color: Color, _ style: UIUserInterfaceStyle) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
        func linear(_ c: CGFloat) -> Double { c <= 0.03928 ? Double(c) / 12.92 : pow((Double(c) + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    private func contrast(_ a: Color, _ b: Color, _ style: UIUserInterfaceStyle) -> Double {
        let x = luminance(a, style), y = luminance(b, style)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func textIsReadable(style: UIUserInterfaceStyle) {
        let inks: [(String, Color)] = [
            ("text", Palette.text), ("secondary", Palette.textSecondary), ("tertiary", Palette.textTertiary), ("accent", Palette.accent),
            ("warning", Palette.warning), ("danger", Palette.danger), ("success", Palette.success), ("train", Palette.train), ("road", Palette.road),
            ("ferry", Palette.ferry), ("stay", Palette.stay), ("place", Palette.place), ("dining", Palette.dining), ("footprints", Palette.footprints),
        ]
        for (name, ink) in inks {
            #expect(contrast(ink, Palette.paper, style) >= 4.5, "\(name) on paper")
            #expect(contrast(ink, Palette.card, style) >= 4.5, "\(name) on a card")
        }
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func symbolsOnSolidColoursAreReadable(style: UIUserInterfaceStyle) {
        for color in [Palette.accent, Palette.train, Palette.road, Palette.ferry, Palette.stay, Palette.place, Palette.dining] {
            #expect(contrast(Palette.onColor, color, style) >= 4.5)
        }
        for color in Palette.friendColors { #expect(contrast(.white, color, style) >= 4.5) }
    }

    @Test func mapIsRedrawnWhenTheAppearanceChanges() async throws {
        let store = StreetTileStore(map: StreetMap(bundle: ResourceBundle.current))
        store.displayScale = 1
        let world = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        func isDrawn() async throws -> Bool {
            for _ in 0..<200 {
                _ = store.frame(visible: world, zoom: 1)
                if store.frameIsReady(world, zoom: 1) { return true }
                try await Task.sleep(for: .milliseconds(25))
            }
            return false
        }
        #expect(try await isDrawn())
        store.style = .dusk
        #expect(!store.frameIsReady(world, zoom: 1), "Old colours are not kept")
        #expect(try await isDrawn())
        let revision = store.revision
        store.style = .dusk
        #expect(store.revision == revision, "Setting the same style again does nothing")
    }
}
