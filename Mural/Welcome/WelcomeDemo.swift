import SwiftUI

/// A demonstração de uma página. Só a página à mostra existe na árvore: ao trocar de página a anterior sai inteira, com o estado
/// que a pessoa mexeu.
struct WelcomeDemo: View {
    let page: WelcomePage

    var body: some View {
        // Um contêiner de verdade (e não um `Group`): o identificador e a acessibilidade valem para a demonstração toda.
        ZStack {
            switch page {
            case .workspace: WelcomeBoardDemo()
            case .data: WelcomeDataDemo()
            case .read: WelcomeReadingDemo()
            case .local: WelcomePrivacyDemo()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome-demo-\(page.number)")
    }
}
