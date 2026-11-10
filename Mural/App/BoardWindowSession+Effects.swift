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

    // MARK: Ligações

    /// O brilho que percorre a ligação recém-criada, se o mural está à vista.
    func playGlint(of connectorID: UUID, allowed: Bool = BoardWindowSession.transientEffectsAllowed) {
        guard allowed, path.isEmpty else { return }
        connectorGlint.start(connectorID)
    }

    // MARK: Ondas de luz

    /// A ondulação de luz onde o conteúdo novo caiu: no centro do que as `itemIDs` ocupam no mural, se isso está à vista.
    func playLanding(of itemIDs: Set<UUID>, allowed: Bool = BoardWindowSession.transientEffectsAllowed) {
        guard allowed, path.isEmpty, let model else { return }
        var bounds = CGRect.null
        for item in itemIDs.compactMap({ model.item(id: $0) }) where item.parentID == nil {
            let size = BoardLayout.size(of: item)
            bounds = bounds.union(CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height))
        }
        guard !bounds.isNull,
            let center = LightWaves.center(of: bounds, in: zoom.metrics, zoom: zoom.zoom, origin: zoom.canvasOrigin)
        else { return }
        waves.start(.landing, at: center)
    }

    /// A onda da pasta que abre ou fecha, a partir do cartão dela no mural livre.
    func playFolderWave(
        from previous: [Destination], to current: [Destination], allowed: Bool = BoardWindowSession.transientEffectsAllowed
    ) {
        guard allowed, let transition = LightWaves.folderTransition(from: previous, to: current), let model,
            let folder = model.item(id: transition.folderID), folder.parentID == nil
        else { return }
        let size = BoardLayout.size(of: folder)
        let frame = CGRect(x: folder.position.x, y: folder.position.y, width: size.width, height: size.height)
        guard let center = LightWaves.center(of: frame, in: zoom.metrics, zoom: zoom.zoom, origin: zoom.canvasOrigin) else { return }
        waves.start(transition.kind, at: center)
    }
}
