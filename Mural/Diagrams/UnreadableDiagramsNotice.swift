import SwiftUI

/// O aviso do mural com diagramas que não puderam ser lidos, com a única saída: removê-los, depois de a pessoa confirmar. Até lá
/// o mural fica só leitura, para a gravação não apagar o que não foi lido.
struct UnreadableDiagramsNotice: View {
    let count: Int
    let onDiscard: () -> Bool
    @State private var isConfirming = false

    private var title: String {
        String(
            localized: "\(count) diagramas não puderam ser lidos",
            comment: "Aviso do mural; o valor é quantos diagramas não puderam ser lidos")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.callout.bold())
            Text(
                """
                O arquivo vem de uma versão mais nova do Buvard ou foi alterado fora dele. Para não perdê-los, o mural não grava \
                nada. Removê-los volta a gravar o resto do mural.
                """
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Button("Remover os diagramas ilegíveis…", role: .destructive, action: confirm)
                .accessibilityIdentifier("diagram-unreadable-discard")
                .confirmationDialog("Remover os diagramas ilegíveis?", isPresented: $isConfirming) {
                    Button("Remover", role: .destructive, action: discard)
                } message: {
                    Text("Eles saem deste mural e o resto volta a ser gravado. Não dá para desfazer.")
                }
        }
        .padding(10)
        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 8))
    }

    private func confirm() { isConfirming = true }

    private func discard() {
        // Se a gravação falhar, o modelo explica no aviso de erro da janela e o mural continua protegido.
        guard onDiscard() else { return }
        AccessibilityNotification.Announcement(
            String(localized: "Diagramas ilegíveis removidos", comment: "Aviso falado depois de remover os diagramas")
        ).post()
    }
}
