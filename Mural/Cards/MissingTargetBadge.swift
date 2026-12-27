import AppKit
import SwiftUI

extension View {
    /// Esmaece e tira a cor do cartão cujo alvo (arquivo, lembrete…) não existe mais. Fica DENTRO das views de cartão que podem
    /// ficar sem alvo, sempre presente (um ramo só: trocar de ramo recriaria o cartão); os outros tipos não pagam o filtro.
    func dimmedWhenMissing(_ isMissing: Bool) -> some View {
        opacity(isMissing ? 0.55 : 1)
            .saturation(isMissing ? 0 : 1)
    }
}

/// A faixa de baixo do cartão sem alvo. Fundo sólido em vez de material: o material não desenha sob o shader de esmaecer.
/// Vai por FORA do botão do cartão (sobreposição do `CardButton`, depois do rótulo): botão dentro de botão não recebe o clique,
/// e antes do rótulo o botão de apagar herdaria o nome do cartão.
struct MissingTargetStrip: View {
    /// Altura da faixa (botão de 22 pt mais a folga de 3 pt de cada lado); o cartão de arquivo reserva esse espaço.
    static let height: CGFloat = 28

    static let deleteIdentifier = "card-missing-delete"

    static func deleteLabel(for message: String) -> String {
        String(
            localized: "Apagar cartão: \(message)",
            comment: "Rótulo falado do botão de apagar. O valor é o aviso da faixa, como Arquivo não encontrado.")
    }

    /// Só onde há seletor (mural e pasta aberta) e com ele fechado: a prévia de pasta não apaga, e com o seletor aberto o clique marca.
    static func isShown(message: String?, hasSelector: Bool, selectorIsActive: Bool) -> Bool {
        message != nil && hasSelector && !selectorIsActive
    }

    let message: String
    var onDelete: () -> Void

    @Environment(\.canvasZoom) private var canvasZoom

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption2)
                .lineLimit(1)
                .help(message)
            Spacer(minLength: 0)
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .frame(width: 22, height: 22)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // Com o mural reduzido, o alvo continua com o tamanho de um botão (como o de tocar do cartão de áudio).
            .scaleEffect(max(1, 20 / (22 * canvasZoom)), anchor: .trailing)
            .help("Apagar cartão")
            .accessibilityLabel(Self.deleteLabel(for: message))
            .accessibilityIdentifier(Self.deleteIdentifier)
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.85), in: .capsule)
        .padding(3)
    }
}

/// Sobe do desenho do cartão até o `CardButton`: o arquivo da mídia sumiu (a miniatura falhou e o arquivo não existe).
struct CardTargetMissingKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Sobe do cartão do Mapas até o `CardButton`: o nome e o endereço desenhados junto do mapa; `nil` sem o mapa à vista, e a voz volta
/// ao rótulo do cartão (o que vem do MapKit só vale com o mapa, Anexo 6 §2.4).
struct CardLiveMapLabelKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) { value = nextValue() ?? value }
}

/// Sobe do cartão de áudio até o `CardButton`: a duração lida uma vez, para o valor de acessibilidade.
struct CardAudioDurationKey: PreferenceKey {
    static let defaultValue: TimeInterval? = nil
    static func reduce(value: inout TimeInterval?, nextValue: () -> TimeInterval?) { value = nextValue() ?? value }
}
