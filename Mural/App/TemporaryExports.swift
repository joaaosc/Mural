import Foundation
import MuralSync

/// Limpeza das pastas temporárias de exportação que ficaram para trás.
///
/// "Exportar como Imagem…" e "Enviar Imagem…/Cópia…" gravam numa pasta nova (`MuralExport-…`, `MuralShare-…`) da pasta
/// temporária do contêiner. Quem recebe o arquivo (o painel de salvar ou a folha de compartilhamento do sistema) não avisa
/// quando termina de usá-lo, então o envio deixa a pasta lá; um travamento no meio da exportação também. No lançamento,
/// as que passaram de uma hora são apagadas. As cópias das imagens de um texto do Editor do Buvard (`MuralEditorDraft-…`, de
/// `EditorDraftInbox`) que ficaram porque o app saiu com a galeria aberta saem do mesmo jeito, e também a pasta de uma busca
/// completa do iCloud (`MuralFullFetch-…`) que o app não chegou a apagar porque caiu no meio.
nonisolated enum TemporaryExports {
    /// Prefixos das pastas que o app cria para exportar ou receber.
    static let prefixes = [
        "MuralExport-", "MuralShare-", EditorDraftInbox.copyPrefix, CloudKitSyncEngine.fullFetchScratchPrefix,
    ]
    /// Idade mínima para apagar: uma exportação em andamento (ou uma folha de compartilhamento aberta) nunca tem tanto.
    static let minimumAge: TimeInterval = 60 * 60

    /// Apaga, em `directory`, as pastas com os prefixos acima criadas há mais de `minimumAge`. Nada mais é tocado.
    /// - Returns: quantas pastas foram apagadas.
    @discardableResult
    static func sweep(in directory: URL, now: Date = .now, minimumAge: TimeInterval = minimumAge) -> Int {
        let manager = FileManager.default
        guard
            let entries = try? manager.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey, .isDirectoryKey])
        else { return 0 }
        var removed = 0
        for entry in entries where prefixes.contains(where: { entry.lastPathComponent.hasPrefix($0) }) {
            let values = try? entry.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .isDirectoryKey])
            guard values?.isDirectory == true else { continue }
            // O mais recente dos dois: uma pasta mexida há pouco fica.
            let date = [values?.creationDate, values?.contentModificationDate].compactMap { $0 }.max()
            guard let date, now.timeIntervalSince(date) > minimumAge else { continue }
            if (try? manager.removeItem(at: entry)) != nil { removed += 1 }
        }
        return removed
    }

    /// A remoção termina mesmo se a tarefa de importação for cancelada.
    @concurrent
    nonisolated static func removeInBackground(_ urls: [URL]) async {
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }
}
