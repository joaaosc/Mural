import MuralKit
import QuickLookThumbnailing

/// A miniatura de um mural no Finder: o próprio mural no lugar do ícone do arquivo. Só lê o pacote que o sistema entrega.
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, (any Error)?) -> Void) {
        let (url, size, scale) = (request.fileURL, request.maximumSize, request.scale)
        // O sistema aceita a resposta mais tarde e de qualquer fila; a declaração dele só não diz isso ao compilador.
        nonisolated(unsafe) let handler = handler
        Task {
            do {
                let snapshot = try await BoardSnapshot(package: url, fitting: size, scale: scale)
                let reply = QLThumbnailReply(contextSize: snapshot.size) { context in
                    // O sistema dá a área já em pixels (2× numa tela Retina), mas não ajusta a escala do desenho.
                    context.scaleBy(x: scale, y: scale)
                    snapshot.draw(in: context)
                    return true
                }
                handler(reply, nil)
            } catch {
                // Sem miniatura, o Finder mostra o ícone do arquivo.
                handler(nil, error)
            }
        }
    }
}
