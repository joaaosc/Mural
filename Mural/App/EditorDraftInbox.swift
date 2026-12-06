import AppKit
import CoreServices
import MuralEditorKit
import OSLog

/// Recebe o texto do Editor do Buvard. O auxiliar grava o rascunho na caixa de saída do grupo e abre `mural://paste?draft=<id>`
/// neste app; o evento de Apple de abrir endereço chega aqui (`install()`), o rascunho vira documento e vai para a galeria
/// "Colar no Mural", e o colar grava o recibo que o auxiliar espera. Fechar a galeria sem colar grava o aviso de cancelamento.
///
/// A leitura do rascunho roda fora do ator principal, e as imagens dele são copiadas para uma pasta do Buvard
/// (`MuralEditorDraft-<id>` na pasta temporária do contêiner): o auxiliar apaga a caixa de saída depois do recibo, e a galeria
/// continua com as imagens até fechar. A cópia sai quando o texto deixa a galeria; a que sobrar (o app saiu antes) sai no
/// lançamento seguinte com as pastas de exportação (`TemporaryExports`).
///
/// O evento vem por `NSAppleEventManager`, e não por `onOpenURL`: sem janela aberta, a cena dos murais abriria uma janela só para
/// entregar o endereço, e com o app abrindo pelo endereço o pedido chegaria antes da galeria existir. Os arquivos `.mural`
/// continuam pela cena (evento de abrir documento, outro evento).
@MainActor
final class EditorDraftInbox: NSObject {
    static let shared = EditorDraftInbox()
    /// O prefixo das pastas com as cópias das imagens recebidas, na pasta temporária do contêiner.
    nonisolated static let copyPrefix = "MuralEditorDraft-"

    /// A galeria. Ligada por `MuralApp` ao nascer; antes disso os pedidos esperam em `pending`.
    var destination: PasteDestinationModel? {
        didSet { deliverPending() }
    }
    /// A caixa de saída; `nil` sem a pasta do grupo.
    var outbox: EditorOutbox? = .shared()
    /// Onde ficam as cópias das imagens recebidas.
    var copiesDirectory = FileManager.default.temporaryDirectory
    /// Abre a janela da galeria; `false` enquanto a cena ainda não registrou como abri-la.
    var openGallery: @MainActor () -> Bool = { PasteDestinationOpener.shared.open() }
    /// Quantas vezes, e com que intervalo, a galeria é pedida enquanto a cena não registrou como abri-la (até 10 s).
    var galleryAttempts = 50
    var galleryRetryDelay: Duration = .milliseconds(200)
    /// Avisa que o rascunho não pôde ser lido.
    var reportFailure: @MainActor (String) -> Void = { EditorDraftInbox.showAlert($0) }
    /// Algum endereço do editor chegou desde que o app abriu: o lançamento não abre a janela dos murais junto com a galeria.
    private(set) var hasReceivedDraft = false

    private var pending: [UUID] = []
    /// A entrega em andamento (leitura do rascunho e abertura da galeria), uma de cada vez, na ordem dos pedidos.
    private var work: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "EditorAuxiliar")

    /// Passa a receber os endereços. Chamado em `applicationWillFinishLaunching`, a tempo do endereço que abriu o app.
    func install() {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURL(_:withReplyEvent:)), forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue, let url = URL(string: text)
        else { return }
        receive(url)
    }

    /// Trata um endereço `mural://paste?draft=<id>`.
    /// - Returns: `false` para um endereço que não é do editor (fica sem efeito).
    @discardableResult
    func receive(_ url: URL) -> Bool {
        guard let id = EditorOutbox.draftID(from: url) else {
            Self.logger.notice("Endereço ignorado: \(url.absoluteString, privacy: .private)")
            return false
        }
        hasReceivedDraft = true
        pending.append(id)
        deliverPending()
        return true
    }

    /// Espera as entregas pedidas até agora. Para os testes.
    func waitUntilIdle() async {
        await work?.value
    }

    private func deliverPending() {
        guard let destination, !pending.isEmpty else { return }
        let ids = pending
        pending = []
        let previous = work
        work = Task {
            await previous?.value
            for id in ids { await deliver(id, to: destination) }
        }
    }

    private func deliver(_ id: UUID, to destination: PasteDestinationModel) async {
        guard let outbox else {
            reportFailure(
                String(
                    localized: "A pasta compartilhada com o Editor do Buvard não está disponível.",
                    comment: "Erro ao receber um texto do Editor do Buvard; «Editor do Buvard» é o nome do app auxiliar"))
            return
        }
        let copies = copiesDirectory.appending(path: Self.copyPrefix + id.uuidString, directoryHint: .isDirectory)
        let contents: TextEditorDraft.Contents
        do {
            contents = try await TextEditorDraft.load(from: outbox.folder(for: id), copyingImagesTo: copies)
        } catch TextEditorDraft.Failure.missing {
            // Já colado e apagado, ou um endereço velho: nada a avisar, e o app não vem para a frente por isso.
            Self.logger.notice("Rascunho inexistente: \(id.uuidString, privacy: .private)")
            return
        } catch {
            Self.logger.error("Rascunho \(id.uuidString, privacy: .public) não lido: \(String(describing: error), privacy: .public)")
            Self.removeCopies(at: copies)
            // O auxiliar para de esperar; o alerta daqui diz por quê.
            try? outbox.markCancelled(id)
            let advice = (error as? TextEditorDraft.Failure)?.advice
            reportFailure(
                advice
                    ?? String(
                        localized: "O texto do Editor do Buvard não pôde ser lido.",
                        comment: "Erro ao receber um texto do Editor do Buvard; «Editor do Buvard» é o nome do app auxiliar"))
            return
        }
        destination.receive(
            contents.makeDocument(),
            onPasted: { boardName in
                do {
                    try outbox.markDone(id, boardName: boardName)
                } catch {
                    Self.logger.error("Recibo não gravado: \(error.localizedDescription, privacy: .public)")
                }
            },
            onFinished: { pasted in
                if !pasted { try? outbox.markCancelled(id) }
                Self.removeCopies(at: copies)
            })
        if await !presentGallery() {
            // Sem galeria, o texto não tem como ser colado: sai dela, e o auxiliar para de esperar.
            destination.galleryDidClose()
        }
    }

    /// Com o app abrindo pelo endereço, a cena pode ainda não ter registrado como abrir a galeria: tenta de novo até o teto.
    /// - Returns: `false` se a galeria não abriu.
    private func presentGallery() async -> Bool {
        for attempt in 0...galleryAttempts {
            if openGallery() { return true }
            guard attempt < galleryAttempts else { break }
            try? await Task.sleep(for: galleryRetryDelay)
        }
        Self.logger.error("A galeria não abriu")
        return false
    }

    /// Apaga a pasta das cópias fora do ator principal.
    private static func removeCopies(at folder: URL) {
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: folder) }
    }

    private static func showAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Não foi possível colar o texto", comment: "Título do alerta de erro ao colar um texto vindo do Editor do Buvard")
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK", comment: "Botão que fecha um alerta"))
        NSApp.activate()
        alert.runModal()
    }
}
