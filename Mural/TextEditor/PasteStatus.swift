/// Em que pé está uma entrega de colar: nada em andamento, entregando, entregue (com a frase que a tela mostra) ou falho
/// (com o motivo).
enum PasteStatus: Equatable, Sendable {
    case idle
    case pasting
    case pasted(String)
    case failed(String)
}
