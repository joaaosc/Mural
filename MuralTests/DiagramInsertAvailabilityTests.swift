import Testing

@testable import Mural

@Suite("Motivo de o painel de diagramas não inserir")
struct DiagramInsertAvailabilityTests {
    private func make(
        tab: Bool = true, gallery: Bool = false, draw: Bool = true, nodes: Bool = true, valid: Bool = true
    ) -> DiagramInsertAvailability {
        DiagramInsertAvailability(hasSelectedTab: tab, showsGallery: gallery, canDraw: draw, hasNodes: nodes, isValid: valid)
    }

    @Test("Cada impedimento tem a sua mensagem e só o caso livre fica sem")
    func eachBlockerHasAMessage() {
        #expect(make().message == nil)
        #expect(make(tab: false) == .noBoard && make(gallery: true) == .noBoard)
        #expect(make(draw: false) == .unavailable)
        #expect(make(nodes: false) == .empty)
        #expect(make(valid: false) == .invalid)
        #expect([make(tab: false), make(draw: false), make(nodes: false), make(valid: false)].allSatisfy { $0.message != nil })
    }
}
