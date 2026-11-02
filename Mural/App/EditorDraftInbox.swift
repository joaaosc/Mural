import AppKit
import CoreServices
import MuralEditorKit
import OSLog

/// Recebe o texto do Editor do Mural. O auxiliar grava o rascunho na caixa de saída do grupo e abre `mural://paste?draft=<id>`
/// neste app; o evento de Apple de abrir endereço chega aqui (`install()`), o rascunho vira documento e vai para a galeria
/// "Colar no Mural", e o colar grava o recibo que o auxiliar espera.
///
/// O evento vem por `NSAppleEventManager`, e não por `onOpenURL`: sem janela aberta, a cena dos murais abriria uma janela só para
/// entregar o endereço, e com o app abrindo pelo endereço o pedido chegaria antes da galeria existir. Os arquivos `.mural`
/// continuam pela cena (evento de abrir documento, outro evento).
@MainActor
final class EditorDraftInbox: NSObject {
    static let shared = EditorDraftInbox()

    /// A galeria. Ligada por `MuralApp` ao nascer; antes disso os pedidos esperam em `pending`.
    var destination: PasteDestinationModel? {
        didSet { deliverPending() }
    }
    /// A caixa de saída; `nil` sem a pasta do grupo.
    var outbox: EditorOutbox? = .shared()
    /// Abre a janela da galeria; `false` enquanto a cena ainda não registrou como abri-la.
    var openGallery: @MainActor () -> Bool = { PasteDestinationOpener.shared.open() }
    /// Avisa que o rascunho não pôde ser lido.
    var reportFailure: @MainActor (String) -> Void = { EditorDraftInbox.showAlert($0) }

    private var pending: [UUID] = []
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
            Self.logger.notice("Endereço ignorado: \(url.absoluteString, privacy: .public)")
            return false
        }
        pending.append(id)
        deliverPending()
        return true
    }

    private func deliverPending() {
        guard let destination, !pending.isEmpty else { return }
        let ids = pending
        pending = []
        for id in ids { deliver(id, to: destination) }
    }

    private func deliver(_ id: UUID, to destination: PasteDestinationModel) {
        guard let outbox else {
            reportFailure("A pasta compartilhada com o Editor do Mural não está disponível.")
            return
        }
        let folder = outbox.folder(for: id)
        let document: TextEditorDocument
        do {
            document = try TextEditorDraft.read(from: folder).makeDocument(in: folder)
        } catch {
            Self.logger.error("Rascunho \(id.uuidString, privacy: .public) não lido: \(String(describing: error), privacy: .public)")
            reportFailure("O texto do Editor do Mural não pôde ser lido.")
            return
        }
        destination.receive(document) { boardName in
            do {
                try outbox.markDone(id, boardName: boardName)
            } catch {
                Self.logger.error("Recibo não gravado: \(error.localizedDescription, privacy: .public)")
            }
        }
        presentGallery(attempt: 0)
    }

    /// Com o app abrindo pelo endereço, a cena pode ainda não ter registrado como abrir a galeria: tenta de novo por até 10 s.
    private func presentGallery(attempt: Int) {
        if openGallery() { return }
        guard attempt < 50 else {
            Self.logger.error("A galeria não abriu")
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            presentGallery(attempt: attempt + 1)
        }
    }

    private static func showAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Não foi possível colar o texto"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }
}
