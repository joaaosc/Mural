import AppKit
import Foundation
import MuralKit
import Observation
import SwiftUI

enum FocusedBoardActionRequest: Equatable, Sendable {
    case rename
    case promoteDraft
    case newFolder
    case tileBoard
    case addReminders
    case addLinks
    case addFromApp(AppleApp)
}

/// Comandos que pertencem à cena focada, nunca a um estado global de aplicativo.
@MainActor
@Observable
final class FocusedBoardActions {
    /// Chave do ajuste "Usar StretchText nas notas" (padrão: ligado). `nonisolated` porque o padrão do ambiente a lê
    /// fora do ator principal.
    nonisolated static let foldsNoteParagraphsKey = "foldsNoteParagraphs"

    weak var session: BoardWindowSession?
    var request: FocusedBoardActionRequest?

    func addFiles() {
        session?.beginFileImport(folderID: session?.currentFolderID)
    }

    /// Mostra o cartão de tabela como gráfico ou de volta como tabela. Chamado pelo menu de contexto do cartão.
    func showTable(asChart: Bool, _ itemID: UUID) {
        session?.showTable(asChart: asChart, for: itemID)
    }

    func editChart(_ itemID: UUID) {
        session?.editChart(of: itemID)
    }

    func exportTable(_ itemID: UUID, as format: TableExportFormat) {
        session?.exportTable(itemID, as: format)
    }

    func copyChartImage(_ itemID: UUID) {
        session?.copyChartImage(itemID)
    }

    /// Abre a escolha de formato e tamanho da figura.
    func exportFigure(_ itemID: UUID) {
        session?.requestFigureExport(itemID)
    }

    func copyFigure(_ itemID: UUID) {
        guard let session, let item = session.model?.item(id: itemID) else { return }
        Task { await session.copyFigure(of: item, options: FigureOptions()) }
    }

    func pasteAsNote() {
        session?.pasteAsNote()
    }

    func saveDraft() {
        request = .promoteDraft
    }

    func saveCopy() {
        session?.presentSaveCopyOptions()
    }

    /// Desenha o mural inteiro e abre o painel de salvar o PNG.
    func exportImage() {
        // O menu não tem o ambiente de uma view: a aparência vem do app.
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        session?.exportImage(colorScheme: isDark ? .dark : .light)
    }

    var canExportImage: Bool {
        session?.canExportImage ?? false
    }

    /// Exporta a nota `itemID` como Markdown (painel de salvar). Chamado pelo menu de contexto do cartão.
    func exportNote(_ itemID: UUID, format: NoteExportFormat = .markdown) {
        session?.exportNote(itemID, format: format)
    }

    /// Copia a nota `itemID` como texto Markdown. Chamado pelo menu de contexto do cartão.
    func copyNoteAsMarkdown(_ itemID: UUID) {
        session?.copyNoteAsMarkdown(itemID)
    }

    /// Exporta as notas como Markdown: uma vira `Nome.md`; duas ou mais, uma pasta com um `.md` por nota.
    func exportNotes(_ itemIDs: [UUID]) {
        session?.exportNotes(itemIDs)
    }

    /// As notas que o menu Arquivo exporta: a da página aberta ou os cartões de texto marcados; vazio desabilita o menu.
    var noteExportTargetIDs: [UUID] {
        session?.noteExportTargetIDs ?? []
    }

    /// A nota que o PDF e "Copiar como Markdown" aceitam: `nil` com nenhuma ou com várias.
    var noteExportTargetID: UUID? {
        session?.noteExportTargetID
    }

    /// A dobra que vale para a nota `itemID`: a escolha dela, ou o ajuste global (`byDefault`, que vem do ambiente) quando ela
    /// não tem uma.
    func foldsParagraphs(for itemID: UUID, byDefault: Bool) -> Bool {
        session?.foldOverrides[itemID] ?? byDefault
    }

    /// Liga ou desliga a dobra só na nota `itemID`. Chamado pelo menu de contexto do cartão e pela página da nota.
    func setFoldsParagraphs(_ folds: Bool, for itemID: UUID) {
        session?.setFoldsParagraphs(folds, for: itemID)
    }

    func rename() {
        request = .rename
    }

    func newNote() {
        session?.createCard(.text)
    }

    func newSticky() {
        session?.createCard(.sticky)
    }

    func newTable() {
        session?.createCard(.table)
    }

    func newPlot() {
        session?.createCard(.plot)
    }

    /// Pede o nome antes de criar: a folha é da cena focada.
    func newFolder() {
        request = .newFolder
    }

    /// A cena focada organiza: ela conhece o formato da janela e a pilha de desfazer.
    func tileBoard() {
        request = .tileBoard
    }

    /// A cena focada abre a folha de escolha de lembretes.
    func addReminders() {
        request = .addReminders
    }

    /// A cena focada abre a folha para colar vários links de uma vez.
    func addLinks() {
        request = .addLinks
    }

    /// A cena focada abre a folha de entrada do app da Apple escolhido.
    func addFromApp(_ app: AppleApp) {
        request = .addFromApp(app)
    }

    func retryFlush() {
        session?.retryFlush()
    }

    /// Há uma gravação que falhou ou a limpeza de uma cópia salva ainda por repetir.
    var canRetryFlush: Bool {
        guard let session else { return false }
        return session.autosaveFailed || session.hasPendingSaveCopyCleanup
    }

    var canSaveDraft: Bool {
        guard let session else { return false }
        switch session.route {
        case .welcomeDraft(_):
            return session.model != nil && !session.isPromoting
        case .library, .saved(_):
            return false
        }
    }

    var canSaveCopy: Bool {
        guard let session else { return false }
        return session.model != nil && !session.isPreparingExport
            && !session.isFinishingExport
            && session.exportTransfer == nil && !session.isExporterPresented
    }

    var canAddFiles: Bool {
        session?.model != nil
    }

    /// Criar card ou sticker só no mural e dentro de pasta, não na página de um item.
    var canCreateContent: Bool {
        session?.acceptsNewContent ?? false
    }

    /// Nova pasta no mural ou dentro de uma pasta, até o último nível permitido.
    var canCreateFolder: Bool {
        session?.acceptsNewFolder ?? false
    }

    var canTileBoard: Bool {
        session?.canTileBoard ?? false
    }

    /// O modo de marcar do menu Cartão está ligado.
    var isMarking: Bool {
        session?.isMarkingMode ?? false
    }

    /// Marcar cartões vale no mural e dentro de pasta, não na página de um item.
    var canMark: Bool {
        guard let session, session.restorationPhase == .ready else { return false }
        if case .item? = session.path.last { return false }
        return session.model != nil
    }

    var hasMarkedCards: Bool {
        !(session?.currentSelection.isEmpty ?? true)
    }

    func toggleMarking() {
        session?.toggleMarkingMode()
    }

    /// Pinta (ou, com `nil`, tira a cor) dos cartões marcados.
    func colorMarked(_ color: TagColor?) {
        session?.colorSelection(color)
    }

    var canRename: Bool {
        session?.model != nil
    }

    // MARK: Destacar

    /// Os filtros de tipo do nível aberto, os mesmos botões da barra flutuante (nenhum na página de um item).
    var availableFilters: [BoardFilter] {
        guard let session else { return [] }
        return BoardFilter.available(at: NavigationLevel(path: session.path))
    }

    var filter: BoardFilter? {
        session?.filter
    }

    var colorFilter: TagColor? {
        session?.colorFilter
    }

    /// Destacar vale com o mural pronto e algum filtro no nível, como a barra flutuante.
    var canFilter: Bool {
        guard let session, session.restorationPhase == .ready else { return false }
        return !availableFilters.isEmpty
    }

    /// Escolher o filtro já marcado o desmarca, como o botão da barra. Passa pelo mesmo caminho dela.
    func toggleFilter(_ option: BoardFilter) {
        guard let session, canFilter else { return }
        session.setNavigation(path: session.path, filter: session.filter == option ? nil : option)
    }

    /// Tira o destaque de tipo e de cor do mural da frente (Visualizar › Ocultar Filtros), para o grupo sumir na hora.
    func clearFilters() {
        guard let session else { return }
        if session.filter != nil { session.setNavigation(path: session.path, filter: nil) }
        session.colorFilter = nil
    }

    /// Escolher a cor já marcada a desmarca; `nil` mostra todas as cores.
    func toggleColorFilter(_ color: TagColor?) {
        guard let session, canFilter else { return }
        session.colorFilter = session.colorFilter == color ? nil : color
    }

    // MARK: Desenhar

    /// As ferramentas de desenho da janela, para o menu mostrar a escolhida, a cor e a espessura.
    var ink: InkToolbox? {
        session?.ink
    }

    /// Desenhar vale no mural, fora das pastas e das páginas, com permissão de edição.
    var canDraw: Bool {
        session?.canDraw ?? false
    }

    var canClearInk: Bool {
        session?.canClearInk ?? false
    }

    func selectInkTool(_ tool: InkTool) {
        session?.selectInkTool(tool)
    }

    func selectInkShape(_ shape: InkShapes.Kind) {
        session?.selectInkShape(shape)
    }

    func selectEraser() {
        session?.selectEraser()
    }

    func selectConnectTool() {
        session?.selectConnectTool()
    }

    /// Cartão › Ligar Marcados vale com exatamente dois cartões marcados no mural.
    var canConnectMarked: Bool {
        session?.markedPairToConnect != nil
    }

    func connectMarked() {
        session?.connectMarked()
    }

    /// As pastas que aceitam todos os cartões marcados (Cartão › Mover Marcados para a Pasta); vazio desabilita o item.
    var markedFolderDestinations: [FolderDestination] {
        session?.markedFolderDestinations ?? []
    }

    /// Guarda os marcados na pasta e diz o resultado em voz alta: quem usa o menu pelo VoiceOver não vê o cartão sumir do mural.
    func moveMarked(to destination: FolderDestination) {
        let moved = session?.moveMarkedIntoFolder(destination.id) ?? 0
        let message =
            moved == 0
            ? String(
                localized: "Não foi possível mover os cartões marcados para \(destination.title).",
                comment: "Aviso falado: o valor é o nome da pasta de destino")
            : String(
                localized: "\(moved) cartões movidos para \(destination.title).",
                comment:
                    "Aviso falado depois de mover cartões marcados: o primeiro valor é a quantidade de cartões, o segundo o nome da pasta de destino"
            )
        AccessibilityNotification.Announcement(message).post()
    }

    func deactivateInk() {
        session?.ink.deactivate()
    }

    func chooseInkColor(_ color: InkColor) {
        session?.ink.choose(color)
    }

    func setInkWidth(_ level: InkWidthLevel) {
        session?.ink.setWidthLevel(level)
    }

    /// O painel de cores do sistema mira a caixa de ferramentas da janela focada.
    func requestCustomInkColor() {
        guard let ink = session?.ink else { return }
        InkColorPanel.shared.show(for: ink)
    }

    /// A confirmação de "Limpar Desenhos…" é da janela focada.
    func requestClearInk() {
        guard canClearInk else { return }
        session?.ink.isConfirmingClear = true
    }
}

extension EnvironmentValues {
    /// A raiz do mural repassa a preferência aos cartões e às páginas de leitura.
    @Entry var foldsNoteParagraphs: Bool =
        AppearancePreferences.appDefaults.object(forKey: FocusedBoardActions.foldsNoteParagraphsKey) as? Bool ?? true
}
