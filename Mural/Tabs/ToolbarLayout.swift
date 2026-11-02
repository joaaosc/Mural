import CoreGraphics

/// A largura da faixa de abas. O sistema distribui os itens da barra (e manda o excesso ao menu de transbordo), mas o item
/// central não se estica: ele usa a largura ideal pedida. Um item `.principal` com `maxWidth: .infinity` ficou no mínimo no
/// macOS 27, e com uma largura ideal grande demais o sistema mandou todos os itens ao transbordo. Por isso a faixa pede uma
/// largura calculada aqui.
///
/// Medido numa janela de 1240 pt: os itens à esquerda da faixa (zoom, histórico, tema e favorito) ficam colados nela, e a
/// faixa termina logo antes do grupo da direita. Com isso, o espaço da faixa é a janela menos o que fica antes do grupo
/// da esquerda, o grupo da esquerda e o grupo da direita. A largura dos grupos é reservada para todos os itens padrão
/// juntos, estejam ou não à mostra, para um item que volta do transbordo (ou da personalização) caber sem o sistema
/// esconder a faixa.
enum ToolbarLayout {
    /// Menor largura que a faixa de abas aceita. Abaixo disso ela some em vez de virar um traço.
    static let minimumStripWidth: CGFloat = 120
    /// Do canto da janela até o fim do botão da barra lateral (semáforos e botão), com a barra lateral fechada.
    static let leadingEdgeClosed: CGFloat = 140
    /// Com a barra lateral aberta, os itens começam depois dela (largura e linha divisória) e de uma folga.
    static func leadingEdgeOpen(sidebarWidth: CGFloat) -> CGFloat { sidebarWidth + 1 + 8 }
    /// Zoom, histórico, tema e favorito, com os espaços entre os grupos.
    static let leadingGroupsWidth: CGFloat = 245
    /// Painel, compartilhar, info e ajuda | grade e lista da galeria | pasta de murais e "+": da borda da janela ao começo do
    /// primeiro grupo.
    static let trailingGroupsWidth: CGFloat = 320
    /// O Compartilhar do iCloud, com o espaço fixo que o separa do "+".
    static let iCloudShareWidth: CGFloat = 45
    /// Folga entre a faixa e cada grupo vizinho, mais a margem de segurança contra arredondamentos do sistema.
    static let gap: CGFloat = 20

    static func stripWidth(
        windowWidth: CGFloat, sidebarWidth: CGFloat?, hasICloudShare: Bool
    ) -> CGFloat {
        let leadingEdge = sidebarWidth.map(leadingEdgeOpen(sidebarWidth:)) ?? leadingEdgeClosed
        let trailing = trailingGroupsWidth + (hasICloudShare ? iCloudShareWidth : 0)
        let available = windowWidth - leadingEdge - leadingGroupsWidth - trailing - 2 * gap
        return max(available, minimumStripWidth)
    }
}
