import Foundation
import MuralKit

extension LaunchConfiguration {
    /// Os contatos de exemplo do seletor falso: nos testes de interface (`-uiTesting`), "Contatos" no popover Apps… cria estes
    /// cartões em vez de abrir o painel de arquivos, e nada toca os contatos de quem roda o teste. Fora dos testes, `nil`: vale o
    /// painel de verdade.
    static func contactPickerSamples(arguments: [String] = ProcessInfo.processInfo.arguments) -> [ContactDraft]? {
        #if DEBUG
        guard arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") else { return nil }
        return [
            ContactDraft(
                snapshot: ContactSnapshot(
                    givenName: "Beatriz", familyName: "Almeida", organization: "Ateliê Almeida",
                    phones: [LabeledValue(label: "celular", value: "+55 21 99999-0000")],
                    emails: [LabeledValue(label: "trabalho", value: "beatriz@example.com")]))
        ]
        #else
        nil
        #endif
    }
}
