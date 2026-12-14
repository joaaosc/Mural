import SwiftUI

extension View {
    /// Marca a view com um identificador que só os testes de interface usam para medi-la. Fora do modo de teste não
    /// acrescenta nada: um contêiner de acessibilidade a mais na página mudaria o que o VoiceOver anuncia.
    @ViewBuilder
    func uiTestProbe(_ identifier: String) -> some View {
        #if DEBUG
        if LaunchConfiguration.isUITesting {
            accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
