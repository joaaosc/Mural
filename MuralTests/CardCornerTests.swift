import MuralEditorKit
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

    @Test("A forma de cada tipo: post-it 3, papel e PDF 10, foto e vídeo 12, todas contínuas")
    func shapeRadiusPerKind() {
        let expected: [(ItemKind, CGFloat)] = [
            (.sticky, 3), (.text, 10), (.pdf, 10), (.folder, 10), (.link, 10), (.music, 10), (.image, 12), (.video, 12),
        ]
        for (kind, radius) in expected {
            let shape = Theme.shape(for: kind)
            #expect(shape.cornerSize.width == radius, "\(kind)")
            #expect(shape.style == .continuous, "\(kind)")
        }
    }

    @Test("A faixa do evento tem raio fixo de 5, contínuo, e fica reta embaixo quando o evento continua")
    func eventBlockShape() {
        let whole = CalendarEventBlock.shape(continues: false).cornerRadii
        #expect([whole.topLeading, whole.topTrailing, whole.bottomLeading, whole.bottomTrailing] == Array(repeating: 5, count: 4))
        let cut = CalendarEventBlock.shape(continues: true).cornerRadii
        #expect([cut.topLeading, cut.topTrailing, cut.bottomLeading, cut.bottomTrailing] == [5, 5, 0, 0])
        #expect(CalendarEventBlock.shape(continues: false).style == .continuous)
        #expect(Theme.eventBlockCorner == 5)
    }

    @Test("O Editor do Buvard e o Buvard usam o mesmo raio de cartão")
    func helperEditorUsesTheAppCorner() {
        #expect(BasicEditorServices.shared.cardCornerRadius == Theme.cardCorner)
    }
}
