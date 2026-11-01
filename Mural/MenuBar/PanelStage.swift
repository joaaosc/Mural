/// Onde está o teclado do painel da barra de menus.
///
/// O painel abre na vitrine: ali Return abre o mural do centro. Tab realça a linha "Abrir editor de texto…" (Return abre o
/// editor). ⇧Tab e Esc voltam à vitrine. ← → trocam de mural em qualquer etapa, porque a vitrine continua à vista.
enum PanelStage: Equatable, Sendable {
    /// A vitrine: escolher qual mural abrir.
    case boards
    /// A linha "Abrir editor de texto…" realçada.
    case editor
}
