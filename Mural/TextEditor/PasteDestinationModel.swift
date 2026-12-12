import Foundation
import MuralEditorKit
import MuralKit
import Observation

/// O estado da janela "Colar no mural": os murais da galeria, qual está escolhido, os jeitos de colar o texto do editor (com o
/// sugerido marcado e os que não valem desligados) e o resultado do colar.
///
/// Sem SwiftUI, para ser testado sem desenhar nada. A lista de murais é da biblioteca; as capas, de `BoardCoverService`; a
/// entrega, de `BoardDelivery`; os jeitos de colar, de `PasteKindDetector`. Colar nunca limpa o documento: o editor continua
/// aberto com o texto.
///
/// O documento é o do editor do Buvard ou o que chegou do Editor do Buvard (`receive(_:onPasted:onFinished:)`): quem mandou é avisado
/// com o nome do mural a cada colar e, quando o texto recebido sai da galeria (a galeria fechou, outro texto chegou ou o editor
/// daqui pediu a galeria), se ele foi colado ou não. Depois disso a galeria volta ao documento do editor daqui.
@MainActor
@Observable
final class PasteDestinationModel {
    /// Os murais, na ordem da biblioteca.
    private(set) var entries: [BoardLibraryEntry] = []
    /// O índice do mural escolhido.
    private(set) var selection = 0
    /// A leitura da biblioteca terminou, com ou sem erro.
    private(set) var isLoaded = false
    /// Por que a biblioteca não pôde ser lida; `nil` enquanto não houve falha.
    private(set) var loadError: String?
    /// Os jeitos de colar o texto agora.
    private(set) var suggestion = PasteKindSuggestion(suggested: .text, options: [])
    /// O jeito escolhido; começa no sugerido.
    private(set) var selectedKind: PasteKind = .text
    private(set) var status: PasteStatus = .idle
    /// Um aviso do colar que deu certo (uma imagem perdida); `nil` sem aviso.
    private(set) var warning: String?
    /// O título que a folha da Nota está mostrando; `nil` com a folha fechada.
    private(set) var titleDraft: String?
    let covers: BoardCoverService

    /// A chave, nas preferências, do último mural a que o editor colou: o `uuidString` do `BoardID`.
    static let lastDestinationKey = "textEditorLastBoardID"
    /// A pausa, em segundos, que faz a busca por letras recomeçar.
    static let typingPause: TimeInterval = 1

    private let library: BoardLibrary
    private let delivery: BoardDelivery
    /// As preferências onde fica o último destino: por padrão as comuns do app (`AppearancePreferences.appDefaults`), que nos testes
    /// de interface são as dos testes, e não as da pessoa.
    let preferences: UserDefaults
    /// O texto a colar: o do editor do Buvard ou o que chegou do Editor do Buvard.
    private(set) var document: TextEditorDocument
    /// O documento do editor do próprio Mural, a que a galeria volta quando o texto recebido sai.
    private let editorDocument: TextEditorDocument
    private let now: () -> Date
    /// O texto recebido do Editor do Buvard que está na galeria; `nil` com o documento do editor daqui.
    @ObservationIgnored private var received: ReceivedDocument?
    /// Muda a cada troca de documento: o fim de um colar começado antes da troca não mexe no estado da galeria nova.
    @ObservationIgnored private var generation = 0

    /// A entrega em andamento. É do modelo, e não da janela: fechar a galeria não a cancela.
    @ObservationIgnored private var pasteTask: Task<Bool, Never>?
    @ObservationIgnored private var typedText = ""
    @ObservationIgnored private var lastKeystroke: Date?

    init(
        library: BoardLibrary, covers: BoardCoverService, delivery: BoardDelivery, document: TextEditorDocument,
        preferences: UserDefaults = AppearancePreferences.appDefaults, now: @escaping () -> Date = Date.init
    ) {
        self.library = library
        self.covers = covers
        self.delivery = delivery
        self.document = document
        self.editorDocument = document
        self.preferences = preferences
        self.now = now
    }

    /// O mural escolhido, ou `nil` com a lista vazia.
    var selectedEntry: BoardLibraryEntry? {
        entries.indices.contains(selection) ? entries[selection] : nil
    }

    /// O último mural a que o editor colou.
    var lastDestination: BoardID? {
        preferences.string(forKey: Self.lastDestinationKey)
            .flatMap { UUID(uuidString: $0) }
            .map { BoardID(rawValue: $0) }
    }

    /// Há um mural, o jeito escolhido vale e nenhum colar está em andamento ou feito (um Return a mais não cola duas vezes).
    var canPaste: Bool {
        guard selectedEntry != nil, suggestion.unavailable[selectedKind] == nil, suggestion.options.contains(selectedKind) else {
            return false
        }
        switch status {
        case .idle, .failed: return true
        case .pasting, .pasted: return false
        }
    }

    /// Os jeitos que se pode escolher: os oferecidos que valem.
    var selectableKinds: [PasteKind] {
        suggestion.options.filter { suggestion.unavailable[$0] == nil }
    }

    // MARK: Documento

    /// O texto chegou do Editor do Buvard: a galeria passa a colar este documento. `onPasted` recebe o nome do mural a cada colar;
    /// `onFinished`, uma vez, quando o texto sai da galeria, com `true` se ele foi colado. Um texto recebido antes, ainda na
    /// galeria, sai agora.
    func receive(
        _ document: TextEditorDocument, onPasted: @escaping @MainActor (String) -> Void,
        onFinished: @escaping @MainActor (_ pasted: Bool) -> Void
    ) {
        finishReceived()
        self.document = document
        received = ReceivedDocument(onPasted: onPasted, onFinished: onFinished)
        generation += 1
        status = .idle
        warning = nil
        titleDraft = nil
        refreshKinds(resettingSelection: true)
    }

    /// Volta ao documento do editor do próprio Mural ("Colar no Mural…" da janela do editor), sem aviso de colar a ninguém; o texto
    /// recebido que estava na galeria sai (`onFinished`).
    func useEditorDocument(_ document: TextEditorDocument) {
        guard self.document !== document || received != nil else { return }
        finishReceived()
        self.document = document
        generation += 1
        status = .idle
    }

    /// A janela da galeria fechou. O texto recebido do Editor do Buvard sai com ela: abrir a galeria de novo (menu Janela) mostra o
    /// texto do editor daqui, e as cópias das imagens recebidas podem ser apagadas.
    func galleryDidClose() {
        guard received != nil else { return }
        finishReceived()
        document = editorDocument
        generation += 1
        status = .idle
        titleDraft = nil
    }

    /// Avisa quem mandou o texto recebido que ele saiu da galeria, depois do colar em andamento terminar (fechar a galeria não o
    /// cancela, e ele ainda usa as imagens).
    private func finishReceived() {
        guard let received else { return }
        self.received = nil
        let running = pasteTask
        Task {
            _ = await running?.value
            received.finish()
        }
    }

    // MARK: Carregar

    /// Lê os murais, escolhe o último destino (ou o mais recente) e recalcula os jeitos de colar a partir do texto de agora. Chamado
    /// a cada abertura da janela: zera o resultado do colar anterior.
    func load() async {
        status = .idle
        warning = nil
        refreshKinds(resettingSelection: true)
        let listing: BoardLibraryListing
        do {
            listing = try await library.listReport()
        } catch {
            entries = []
            selection = 0
            loadError = ErrorMessage.message(for: error)
            isLoaded = true
            return
        }
        entries = listing.entries
        loadError = nil
        selection = BoardPicker.initialIndex(in: entries, lastDestination: lastDestination, activeBoard: nil) ?? 0
        isLoaded = true
        requestCovers()
    }

    /// Recalcula os jeitos de colar a partir do texto de agora (o editor pode ter mudado com a galeria aberta). Mantém o jeito
    /// escolhido se ele ainda vale; senão, vai para o sugerido. Com `resettingSelection` (ao abrir a janela), começa sempre no
    /// sugerido.
    func refreshKinds(resettingSelection: Bool = false) {
        suggestion = PasteKindDetector.detect(text: document.text, hasEmbeds: document.hasEmbeds, hasImages: document.hasImages)
        if resettingSelection || !selectableKinds.contains(selectedKind) {
            selectedKind = suggestion.options.contains(suggestion.suggested) ? suggestion.suggested : (suggestion.options.first ?? .text)
        }
    }

    // MARK: Murais

    /// Escolhe o mural do índice, preso à lista.
    func select(_ index: Int) {
        guard !entries.isEmpty else { return }
        let target = min(max(index, 0), entries.count - 1)
        guard target != selection else { return }
        selection = target
        requestCovers()
    }

    /// Anda `offset` murais, parando nas pontas.
    func move(by offset: Int) {
        select(selection + offset)
    }

    /// Vai ao primeiro mural.
    func selectFirst() {
        select(0)
    }

    /// Vai ao último mural.
    func selectLast() {
        select(entries.count - 1)
    }

    /// Letras digitadas: leva ao mural cujo nome começa com o que se digitou (a busca recomeça depois de uma pausa).
    func type(_ characters: String) {
        let moment = now()
        if let last = lastKeystroke, moment.timeIntervalSince(last) > Self.typingPause { typedText = "" }
        lastKeystroke = moment
        typedText += characters
        guard let match = BoardPicker.index(matching: typedText, in: entries, startingAt: selection) else { return }
        select(match)
    }

    // MARK: Jeitos de colar

    /// Escolhe o jeito, se ele vale.
    func selectKind(_ kind: PasteKind) {
        guard selectableKinds.contains(kind) else { return }
        selectedKind = kind
    }

    /// Anda `offset` jeitos que valem, parando nas pontas.
    func moveKind(by offset: Int) {
        let kinds = selectableKinds
        guard let index = kinds.firstIndex(of: selectedKind) else {
            if let first = kinds.first { selectedKind = first }
            return
        }
        selectedKind = kinds[min(max(index + offset, 0), kinds.count - 1)]
    }

    // MARK: Colar

    /// O conteúdo a entregar e o tipo de cartão do texto, para o jeito dado.
    ///
    /// - Links: um cartão de link por endereço do texto.
    /// - Post-it e lista: o texto no tipo escolhido.
    /// - Nota sem cartões, imagens nem título: o texto como nota. Com algum deles, a nota inteira (`PastedNote`), que os leva.
    ///
    /// O título só vale para a Nota; vazio, o cartão fica com o título tirado do texto.
    static func content(
        for kind: PasteKind, text: String, embeds: [UUID: EmbeddedCard], images: [UUID: NoteImagePaste.Source], title: String? = nil
    ) -> (content: ClipboardContent, textKind: ItemKind?) {
        switch kind {
        case .links:
            return (.pasted(.links(WebLink.urls(inText: text).map { LinkDraft(url: $0) })), nil)
        case .sticky, .checklist:
            return (.pasted(.text(text)), kind.itemKind)
        case .text:
            let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let hasParts = !NoteImageMarkup.references(in: text).cardIDs.isEmpty || !images.isEmpty
            if hasParts || !name.isEmpty {
                return (.note(PastedNote(text: text, embeds: embeds, images: images, title: name.isEmpty ? nil : name)), nil)
            }
            return (.pasted(.text(text)), .text)
        }
    }

    /// Pede o colar: a Nota antes pergunta o título (`titleDraft`, que começa com o tirado do texto); os outros jeitos colam
    /// direto, e a entrega roda numa tarefa do modelo, que continua mesmo se a galeria fechar. Não faz nada se já há um colar em
    /// andamento ou feito.
    func requestPaste() {
        refreshKinds()
        guard canPaste else { return }
        if selectedKind == .text {
            titleDraft = ContentClassifier.title(forText: document.deliverableText)
        } else {
            startPaste(title: nil, kind: selectedKind)
        }
    }

    /// O campo do título mudou. Só vale com a pergunta aberta: ao fechar a folha, o campo entrega o texto mais uma vez, e isso a
    /// reabriria.
    func editTitle(_ text: String) {
        guard titleDraft != nil else { return }
        titleDraft = text
    }

    /// A folha do título respondeu: cola com ele.
    func confirmTitle() {
        guard let title = titleDraft else { return }
        titleDraft = nil
        refreshKinds()
        guard selectableKinds.contains(.text) else { return }
        selectedKind = .text
        guard canPaste else { return }
        startPaste(title: title, kind: .text)
    }

    /// A folha do título foi cancelada: volta à galeria sem colar.
    func cancelTitle() {
        titleDraft = nil
    }

    private func startPaste(title: String?, kind: PasteKind) {
        status = .pasting
        warning = nil
        let request = makeRequest(title: title, kind: kind)
        pasteTask = Task { await perform(request) }
    }

    /// Entrega o texto do editor no mural escolhido, do jeito escolhido, e lembra o mural. O documento não é limpo.
    /// - Returns: `true` se o cartão entrou no mural.
    func paste(title: String? = nil) async -> Bool {
        refreshKinds()
        guard canPaste else { return false }
        status = .pasting
        warning = nil
        return await perform(makeRequest(title: title, kind: selectedKind))
    }

    /// Um colar pedido: o que entregar, onde, quem mandou o texto e a galeria de então, tirados no instante do pedido. Outro texto
    /// pode chegar enquanto a entrega roda, e ela não pode colar o texto novo nem mexer na galeria dele.
    private struct PasteRequest {
        let entry: BoardLibraryEntry?
        let content: ClipboardContent
        let textKind: ItemKind?
        let sender: ReceivedDocument?
        let generation: Int
    }

    private func makeRequest(title: String?, kind: PasteKind) -> PasteRequest {
        // O tipo foi congelado quando o pedido começou, inclusive enquanto a folha do título estava aberta.
        let built = Self.content(
            for: kind, text: document.deliverableText, embeds: document.embeds, images: document.images, title: title)
        return PasteRequest(
            entry: selectedEntry, content: built.content, textKind: built.textKind, sender: received, generation: generation)
    }

    private func perform(_ request: PasteRequest) async -> Bool {
        guard let entry = request.entry else {
            if generation == request.generation {
                status = .failed(String(localized: "Não há um mural para receber o texto."))
            }
            return false
        }
        switch await delivery.deliver(request.content, textKind: request.textKind, to: entry) {
        case .delivered:
            preferences.set(entry.manifest.id.rawValue.uuidString, forKey: Self.lastDestinationKey)
            covers.request([entry], from: .pasteGallery)
            request.sender?.didPaste(into: entry.manifest.name)
            // A galeria já mostra outro texto: o resultado deste colar não é dela.
            guard generation == request.generation else { return true }
            warning = delivery.lastWarning
            status = .pasted(
                String(localized: "Colado em \(entry.manifest.name)", comment: "Confirmação de colagem; valor: nome do mural de destino"))
            return true
        case .failed(let message):
            guard generation == request.generation else { return false }
            status = .failed(message)
            return false
        }
    }

    /// Um texto recebido do Editor do Buvard e os avisos a quem o mandou.
    @MainActor
    private final class ReceivedDocument {
        private let onPasted: @MainActor (String) -> Void
        private let onFinished: @MainActor (Bool) -> Void
        private var pasted = false
        private var finished = false

        init(onPasted: @escaping @MainActor (String) -> Void, onFinished: @escaping @MainActor (Bool) -> Void) {
            self.onPasted = onPasted
            self.onFinished = onFinished
        }

        func didPaste(into board: String) {
            pasted = true
            onPasted(board)
        }

        /// Só a primeira vez conta.
        func finish() {
            guard !finished else { return }
            finished = true
            onFinished(pasted)
        }
    }

    // MARK: Capas

    /// Pede só a janela do coverflow a partir do mural escolhido (ele, o seguinte, o anterior, para fora), como o painel,
    /// em vez da biblioteca inteira.
    private func requestCovers() {
        let order = CoverflowGeometry().priorityOrder(selection: selection, count: entries.count)
        covers.request(order.map { entries[$0] }, from: .pasteGallery)
    }
}
