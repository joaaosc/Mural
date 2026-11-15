import SwiftUI

/// O app só existe para levar a extensão até o Mac: instalado o app, o Mural encontra a extensão que vai dentro dele.
@main
struct TextStatsApp: App {
    var body: some Scene {
        WindowGroup {
            Text(
                """
                Este app fornece a extensão “Estatísticas do Texto” para o Mural. Para ativá-la, abra o Mural › \
                Extensões › Gerenciar Extensões… e ligue-a na lista de extensões instaladas.
                """
            )
            .padding()
            .frame(minWidth: 360, idealWidth: 420, minHeight: 120)
        }
    }
}
