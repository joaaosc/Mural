import SwiftUI

extension View {
    /// Cartão cujo alvo (arquivo, lembrete…) não existe mais: esmaecido, sem cor, com uma faixa de aviso e o botão de apagar.
    /// Com `message == nil` nada muda. Um ramo só (sem `if` em volta de efeitos): trocar de ramo recriaria o cartão.
    ///
    /// Vai por FORA do botão do cartão, como a bolinha do lembrete: botão dentro de botão não recebe o clique. A faixa fica
    /// depois do esmaecimento para não esmaecer junto.
    func missingTarget(_ message: String?, onDelete: @escaping () -> Void) -> some View {
        self
            .opacity(message == nil ? 1 : 0.55)
            .saturation(message == nil ? 1 : 0)
            .overlay(alignment: .bottom) {
                if let message { MissingTargetStrip(message: message, onDelete: onDelete) }
            }
    }
}

/// A faixa de baixo do cartão sem alvo. Fundo sólido em vez de material: o material não desenha sob o shader de esmaecer.
struct MissingTargetStrip: View {
    let message: String
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption2)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .frame(width: 22, height: 22)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Apagar cartão")
            .accessibilityLabel("Apagar cartão: \(message)")
            .accessibilityIdentifier("card-missing-delete")
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.85), in: .capsule)
        .padding(4)
    }
}

/// Sobe do desenho do cartão até o `CardButton`: o arquivo da mídia sumiu (a miniatura falhou e o arquivo não existe).
struct CardTargetMissingKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
