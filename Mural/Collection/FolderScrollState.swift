import CoreGraphics

/// A última geometria de rolagem da página da pasta, guardada fora da Observação de propósito.
///
/// Antes ela morava num `@State`: cada quadro de rolagem gravava um valor novo e a página inteira era refeita a cada quadro. Quem
/// precisa da posição (restauração, foco de luz, posição de leitura, lugar do post-it novo) a lê aqui na hora em que age; a
/// página só é refeita quando a FAIXA montada muda (`FolderVisibleBand`).
final class FolderScrollState {
    var metrics = CanvasScrollMetrics(contentOffset: .zero, containerSize: .zero, contentSize: .zero)
}
