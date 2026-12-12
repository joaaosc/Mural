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
    /// A galeria recebeu um rascunho desde que o app abriu: o lançamento não abre a janela dos murais junto com a galeria.
    private(set) var hasReceivedDraft = false

    private var pending: [UUID] = []
    private var activeID: UUID?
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
        guard activeID != id, !pending.contains(id) else { return true }
        pending.append(id)
        deliverPending()
        return true
    }

    /// Espera a tentativa em curso, sem esperar a pessoa fechar a galeria.
    func waitUntilIdle() async {
        await work?.value
    }

    private func deliverPending() {
        guard let destination, activeID == nil, !pending.isEmpty else { return }
        activeID = pending.removeFirst()
        work = Task {
            while let id = activeID {
                let opened = await deliver(id, to: destination)
                guard !Task.isCancelled else { return }
                if opened {
                    hasReceivedDraft = true
                    return
                }
                activeID = pending.isEmpty ? nil : pending.removeFirst()
            }
        }
    }

    private func deliver(_ id: UUID, to destination: PasteDestinationModel) async -> Bool {
        guard let outbox else {
            reportFailure(
                String(
                    localized: "A pasta compartilhada com o Editor do Buvard não está disponível.",
                    comment: "Erro ao receber um texto do Editor do Buvard; «Editor do Buvard» é o nome do app auxiliar"))
            return false
        }
        let copies = copiesDirectory.appending(path: Self.copyPrefix + id.uuidString, directoryHint: .isDirectory)
        let contents: TextEditorDraft.Contents
        do {
            contents = try await TextEditorDraft.load(from: outbox.folder(for: id), copyingImagesTo: copies)
        } catch TextEditorDraft.Failure.missing {
            // Já colado e apagado, ou um endereço velho: nada a avisar, e o app não vem para a frente por isso.
            Self.logger.notice("Rascunho inexistente: \(id.uuidString, privacy: .private)")
            return false
        } catch {
            Self.logger.error("Rascunho \(id.uuidString, privacy: .private) não lido: \(String(describing: error), privacy: .private)")
            Self.removeCopies(at: copies)
            // O auxiliar para de esperar; o alerta daqui diz por quê.
            try? outbox.markCancelled(id)
            let advice = (error as? TextEditorDraft.Failure)?.advice
            reportFailure(
                advice
                    ?? String(
                        localized: "O texto do Editor do Buvard não pôde ser lido.",
                        comment: "Erro ao receber um texto do Editor do Buvard; «Editor do Buvard» é o nome do app auxiliar"))
            return false
        }
        destination.receive(
            contents.makeDocument(),
            onPasted: { boardName in
                do {
                    try outbox.markDone(id, boardName: boardName)
                } catch {
                    Self.logger.error("Recibo não gravado: \(error.localizedDescription, privacy: .private)")
                }
            },
            onFinished: { [weak self] pasted in
                if !pasted { try? outbox.markCancelled(id) }
                Self.removeCopies(at: copies)
                guard let self, activeID == id else { return }
                work?.cancel()
                activeID = nil
                deliverPending()
            })
        if await presentGallery() { return true }
        guard !Task.isCancelled else { return false }
        activeID = nil
        destination.galleryDidClose()
        return false
    }

    /// Com o app abrindo pelo endereço, a cena pode ainda não ter registrado como abrir a galeria: tenta de novo até o teto.
    /// - Returns: `false` se a galeria não abriu.
    private func presentGallery() async -> Bool {
        for attempt in 0...galleryAttempts {
            guard !Task.isCancelled else { return false }
            if openGallery() { return true }
            guard attempt < galleryAttempts else { break }
            do { try await Task.sleep(for: galleryRetryDelay) } catch { return false }
        }
        Self.logger.error("A galeria não abriu")
        return false
    }

    /// Apaga a pasta das cópias fora do ator principal.
    private static func removeCopies(at folder: URL) {
        Task(priority: .utility) { await TemporaryExports.removeInBackground([folder]) }
    }

    private static func showAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Não foi possível colar o texto", comment: "Título do alerta de erro ao colar um texto vindo do Editor do Buvard")
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK", comment: "Botão que fecha um alerta"))
        NSApp.activate()
        if let window = NSApp.mainWindow {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
