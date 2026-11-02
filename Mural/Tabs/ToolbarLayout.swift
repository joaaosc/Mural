import CoreGraphics

/// A largura da faixa de abas. O sistema distribui os itens da barra (e manda o excesso ao menu de transbordo), mas o item
/// central não se estica: ele usa a largura ideal pedida. Um item `.principal` com `maxWidth: .infinity` ficou no mínimo no
/// macOS 27, e com uma largura ideal grande demais o sistema mandou todos os itens ao transbordo. Por isso a faixa pede uma
/// largura calculada aqui.
///
/// O item central fica centralizado na janela: o espaço dele é o do lado mais cheio, vezes dois. A largura dos lados é
/// reservada para todos os itens padrão juntos, estejam ou não à mostra, para um item que volta do transbordo (ou da
/// personalização) caber sem o sistema esconder a faixa.
enum ToolbarLayout {
    /// Menor largura que a faixa de abas aceita. Abaixo disso ela some em vez de virar um traço.
    static let minimumStripWidth: CGFloat = 120
    /// Teto: abas muito largas deixam de ser úteis.
    static let maximumStripWidth: CGFloat = 900
    /// Do canto da janela até o fim do último item à esquerda (semáforos, barra lateral, zoom, histórico, tema, favorito).
    static let leadingExtent: CGFloat = 400
    /// Do fim do último item à direita até a borda da janela (painel, compartilhar, info, ajuda e "+").
    static let trailingExtent: CGFloat = 330
    /// O Compartilhar do iCloud, com o espaço fixo que o separa do "+".
    static let iCloudShareExtent: CGFloat = 70
    /// Folga entre a faixa e os itens vizinhos.
    static let gap: CGFloat = 16

    static func stripWidth(windowWidth: CGFloat, hasICloudShare: Bool) -> CGFloat {
        let trailing = trailingExtent + (hasICloudShare ? iCloudShareExtent : 0)
        let side = max(leadingExtent, trailing)
        let available = windowWidth - 2 * (side + gap)
        return min(max(available, minimumStripWidth), maximumStripWidth)
    }
}
