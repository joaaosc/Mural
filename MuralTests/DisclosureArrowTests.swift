import SwiftUI
import Testing

@testable import Mural

@Suite("Setas que expandem e recolhem na barra lateral")
@MainActor
struct DisclosureArrowTests {
    @Test("→ expande só o recolhido e ← recolhe só o expandido")
    func arrowsToggleOnlyWhenTheStateChanges() {
        #expect(DisclosureArrow.right.toggles(isExpanded: false))
        #expect(!DisclosureArrow.right.toggles(isExpanded: true))
        #expect(DisclosureArrow.left.toggles(isExpanded: true))
        #expect(!DisclosureArrow.left.toggles(isExpanded: false))
    }

    @Test("A seta que age consome a tecla e alterna; a que não age passa adiante sem alternar")
    func performHandlesOnlyWhenItActs() {
        var toggles = 0
        #expect(DisclosureArrow.right.perform(isExpanded: false, isEnabled: true) { toggles += 1 } == .handled)
        #expect(toggles == 1)
        #expect(DisclosureArrow.right.perform(isExpanded: true, isEnabled: true) { toggles += 1 } == .ignored)
        #expect(DisclosureArrow.left.perform(isExpanded: true, isEnabled: false) { toggles += 1 } == .ignored)
        #expect(toggles == 1)
    }
}
