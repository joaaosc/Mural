import MuralKit

/// Quais capas pedir ao `BoardCoverService`: todas quando são poucas, só as das células na tela quando são muitas.
///
/// O serviço protege do descarte tudo o que algum pedido vivo inclui; um pedido com todos os murais de uma biblioteca grande
/// mantinha uma imagem decodificada por mural na memória (mais de 200 MB com 200 murais), mesmo com a lista mostrando poucos.
enum CoverRequestPlan {
    /// Até este número de murais as capas são pedidas todas de uma vez.
    static let eagerLimit = 30

    /// - Parameters:
    ///   - shown: os murais na ordem da lista ou da galeria (a ordem é a prioridade do pedido).
    ///   - visible: os murais com a célula ou a linha na tela agora.
    static func entries(
        shown: [BoardLibraryEntry], visible: Set<BoardID>, eagerLimit: Int = CoverRequestPlan.eagerLimit
    ) -> [BoardLibraryEntry] {
        shown.count <= eagerLimit ? shown : shown.filter { visible.contains($0.manifest.id) }
    }
}
