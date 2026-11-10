import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// Os raios de canto dos cartões são fichas do `Theme`: cada tipo usa a do seu papel, e toda forma de cartão é contínua.
@MainActor
struct CardCornerTests {
    @Test("Cada tipo tem o raio do seu papel: post-it 3, papel 10, foto e vídeo 12")
    func cornerRadiusByKind() {
        #expect(Theme.corner(for: .sticky) == 3)
        #expect(Theme.corner(for: .image) == 12)
        #expect(Theme.corner(for: .video) == 12)
        // O PDF é papel: só foto e vídeo têm o raio de mídia.
        for kind in ItemKind.allCases where ![.sticky, .image, .video].contains(kind) {
            #expect(Theme.corner(for: kind) == 10, "\(kind)")
        }
    }

    @Test("A forma do cartão tem o raio do tipo e o canto contínuo")
    func shapeFollowsTheKind() {
        for kind in ItemKind.allCases {
            let shape = Theme.shape(for: kind)
            #expect(shape.cornerSize == CGSize(width: Theme.corner(for: kind), height: Theme.corner(for: kind)), "\(kind)")
            #expect(shape.style == .continuous, "\(kind)")
        }
        #expect(Theme.cardShape.cornerSize.width == Theme.cardCorner)
    }
}
