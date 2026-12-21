import Foundation
import MuralEditorKit
import MuralKit
import Observation
import StretchText
import StretchTextUI

/// Um pedido de rolagem da página de leitura da nota até um bloco (achado da busca ou título do sumário).
struct NoteScrollRequest: Equatable {
    enum Reason: Equatable {
        /// Um achado da busca: o bloco vai para o meio da janela.
        case match
        /// Um título do sumário: o título vai para perto do alto, abaixo da barra da janela.
        case heading
    }

    /// Sobe a cada pedido: pedir o mesmo bloco duas vezes rola duas vezes.
    let serial: Int
    let block: Int
    let reason: Reason
    let row: MarkdownRowID?
}

/// O que o painel de leitura sabe da nota aberta na página: o sumário, o título em que se lê, os achados da busca e o pedido de
/// rolagem que a página atende. Vive dentro das `ReadingTools` (uma por janela), como os destaques do PDF, e fica vazio enquanto
/// nenhuma nota está na página.
///
/// A página (`NotePageContent`, `FoldedTextView`, `TextDetailView`) lê daqui o que pintar e para onde rolar; o painel escreve
/// aqui o que a pessoa pediu. O texto da nota vem inteiro de `NoteReadingIndex`, que mora no pacote e tem os testes de unidade.
@MainActor
@Observable
final class NoteReading {
    /// A nota que está na página; `nil` sem nota.
    private(set) var itemID: UUID?
    private(set) var index: NoteReadingIndex?
    @ObservationIgnored private var rows: MarkdownRows?

    /// Os achados da busca em curso, na ordem do texto, e o selecionado.
    private(set) var matches: [ReadingMatch] = []
    private(set) var current: Int?
    /// Os trechos dobrados que guardam achados: a página os abre enquanto a busca vale e os fecha depois.
    private(set) var stretchesToOpen: Set<StretchID> = []
    private(set) var scrollRequest: NoteScrollRequest?

    /// A linha do sumário em que se lê agora (a mesma que o painel marca).
    private(set) var currentHeadingID: Int?

    @ObservationIgnored private var serial = 0
    /// A linha que a pessoa clicou no sumário. O título vai para perto do alto da janela e os blocos logo acima dele ainda estão à
    /// vista, então a regra "o título do primeiro bloco à vista" marcaria a seção anterior; a linha clicada vale até a pessoa
    /// rolar por conta própria (`userDidScroll`) ou o título sair da janela.
    @ObservationIgnored private var pinnedHeading: Int?

    var hasText: Bool { index != nil }
    var headings: [NoteReadingIndex.Heading] { index?.headings ?? [] }

    // MARK: Nota

    /// A página entrega o texto dobrado. Texto novo da MESMA nota (uma tarefa marcada, por exemplo) refaz o índice e mantém o
    /// título em que se lê; outra nota começa do zero.
    func load(itemID: UUID, result: FoldResult, rows: MarkdownRows?) {
        self.rows = rows
        let isSameNote = self.itemID == itemID
        self.itemID = itemID
        let index = rows?.index ?? NoteReadingIndex(result: result)
        if self.index != index { self.index = index }
        if !isSameNote {
            clearSearch()
            // Antes de a rolagem dizer onde se lê, vale o começo da nota.
            currentHeadingID = index.blocks.first.flatMap { index.headingID(containing: $0.id) }
            pinnedHeading = nil
            scrollRequest = nil
        } else if let heading = currentHeadingID, !index.headings.indices.contains(heading) {
            currentHeadingID = nil
        }
    }

    /// A nota saiu da página (outra aberta, ou a edição começou): tudo volta a vazio.
    func unload() {
        itemID = nil
        index = nil
        rows = nil
        clearSearch()
        currentHeadingID = nil
        pinnedHeading = nil
        scrollRequest = nil
    }

    // MARK: Sumário

    /// Clicar numa linha do sumário: a página rola até o título, e a linha já fica marcada (a rolagem confirma depois).
    func goToHeading(_ id: Int) {
        guard let index, index.headings.indices.contains(id) else { return }
        currentHeadingID = id
        pinnedHeading = id
        request(block: index.headings[id].block, reason: .heading)
    }

    /// A pessoa rolou a página com o trackpad ou o mouse: a linha clicada no sumário deixa de valer sobre a posição da rolagem.
    func userDidScroll() {
        pinnedHeading = nil
    }

    /// Os blocos que a rolagem deixa à vista (os `ReadingBlockAnchor` visíveis): o título atual é o último que começou até o
    /// primeiro deles.
    func visibleBlocksChanged(_ blocks: [Int]) {
        guard let index, let top = blocks.min() else { return }
        if let pinned = pinnedHeading {
            if index.headings.indices.contains(pinned), blocks.contains(index.headings[pinned].block) { return }
            pinnedHeading = nil
        }
        let heading = index.headingID(containing: top)
        if currentHeadingID != heading { currentHeadingID = heading }
    }

    // MARK: Busca

    /// Procura `term` (já sem espaços nas pontas) no texto da nota. Devolve os achados no formato da lista do painel e se a busca
    /// parou no teto. Não rola: quem escolhe um achado é `show(_:)`.
    func search(_ term: String) -> (hits: [PDFSearchHit], isCapped: Bool) {
        guard let index else {
            clearSearch()
            return ([], false)
        }
        let outcome = index.search(term)
        matches = outcome.hits.map(\.match)
        current = nil
        if stretchesToOpen != outcome.stretchesToOpen { stretchesToOpen = outcome.stretchesToOpen }
        let hits = outcome.hits.map {
            PDFSearchHit(id: $0.id, pageIndex: $0.match.block, pageLabel: $0.sectionTitle ?? Self.startLabel, snippet: $0.snippet)
        }
        return (hits, outcome.isCapped)
    }

    /// Esvazia a busca: tira o realce e deixa os parágrafos como a pessoa os tinha.
    func clearSearch() {
        if !matches.isEmpty { matches = [] }
        if current != nil { current = nil }
        if !stretchesToOpen.isEmpty { stretchesToOpen = [] }
    }

    /// Seleciona o achado: ele ganha a cor forte e a página rola até ele.
    func show(_ position: Int) {
        guard matches.indices.contains(position) else { return }
        current = position
        request(block: matches[position].block, reason: .match, offset: matches[position].range.lowerBound)
    }

    /// Os realces a pintar na página. Um achado dentro de um parágrafo dobrado que a pessoa fechou de novo fica de fora: as
    /// posições dele contam o texto do parágrafo aberto.
    func highlights(isOpen: (StretchID) -> Bool) -> [ReadingHighlight] {
        guard let index, !matches.isEmpty else { return [] }
        return matches.enumerated().compactMap { position, match in
            if let stretch = index.stretch(ofBlock: match.block), !isOpen(stretch) { return nil }
            return ReadingHighlight(block: match.block, range: match.range, isCurrent: position == current)
        }
    }

    /// Como a lista de achados chama o que vem antes do primeiro título.
    static let startLabel = String(localized: "Início", comment: "Achado da busca na nota antes do primeiro título")

    private func request(block: Int, reason: NoteScrollRequest.Reason, offset: Int = 0) {
        serial &+= 1
        let row = rows?.anchor(block: block, offset: offset)
        scrollRequest = NoteScrollRequest(serial: serial, block: block, reason: reason, row: row)
    }
}
