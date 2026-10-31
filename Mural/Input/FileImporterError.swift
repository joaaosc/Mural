import Foundation

extension Error {
    /// O painel de arquivos foi fechado sem escolher nada. Cancelar não é erro e não vira aviso.
    var isFileImporterCancellation: Bool {
        (self as? CocoaError)?.code == .userCancelled
    }
}
