import AppKit
import MuralKit

/// Os efeitos visuais curtos que a sessão dispara no mural (desfazer em grão, ondas de luz, brilho de ligação). Eles só desenham:
/// o modelo e o desfazer mudam na hora, como sem o efeito.
extension BoardWindowSession {
    /// Se os efeitos curtos valem agora: o nível de Ajustes › Aparência e Reduzir Movimento do sistema. O SwiftUI só entrega o
    /// ambiente às views; a sessão pergunta direto ao sistema.
    static var transientEffectsAllowed: Bool {
        VisualEffectsLevel.stored().allowsTransient(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    // MARK: Apagar

    /// Os cartões soltos que vão se desfazer em grão, tirados do modelo ANTES de apagar (depois, não há mais o que desenhar).
    /// Vazio onde não há mural à vista (uma pasta aberta cobre o canvas) ou com os efeitos desligados.
    func departureSnapshots(of ids: some Collection<UUID>, allowed: Bool = BoardWindowSession.transientEffectsAllowed) -> [BoardItem] {
        guard allowed, path.isEmpty, let model else { return [] }
        return ids.compactMap { model.item(id: $0) }.filter { $0.parentID == nil }
    }

    /// Começa o grão dos que realmente saíram do modelo (`snapshots` vem de `departureSnapshots`). Se apagar foi recusado, o cartão
    /// continua no mural e não se desfaz.
    func playDeparture(of snapshots: [BoardItem]) {
        guard let model, !snapshots.isEmpty else { return }
        moments.dissolve(snapshots.filter { model.item(id: $0.id) == nil })
    }
}
