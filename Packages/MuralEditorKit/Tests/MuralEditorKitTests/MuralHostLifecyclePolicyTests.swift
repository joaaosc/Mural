import Foundation
import Testing

@testable import MuralEditorKit

struct MuralHostLifecyclePolicyTests {
    @Test("Só a cópia do Buvard que contém o Editor mantém o auxiliar aberto")
    func matchesOnlyTheContainingMuralCopy() {
        let installed = URL(fileURLWithPath: "/Applications/Buvard.app", isDirectory: true)
        let development = URL(fileURLWithPath: "/tmp/Buvard.app", isDirectory: true)

        #expect(MuralHostLifecyclePolicy.isHostRunning(installed, among: [development, installed]))
        #expect(!MuralHostLifecyclePolicy.isHostRunning(installed, among: [development]))
    }

    @Test("O caminho da cópia hospedeira é comparado após normalização lexical")
    func standardizesTheContainingMuralPath() {
        let host = URL(fileURLWithPath: "/Applications/Buvard.app", isDirectory: true)
        let running = URL(fileURLWithPath: "/Applications/temporary/../Buvard.app", isDirectory: true)

        #expect(MuralHostLifecyclePolicy.isHostRunning(host, among: [running]))
    }
}
