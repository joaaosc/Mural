import MuralKit
import QuickLookUI

/// A prévia da barra de espaço no Finder. O desenho é vetorial: o texto continua nítido quando a janela cresce.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let snapshot = try await BoardSnapshot(package: request.fileURL, fitting: CGSize(width: 1_600, height: 1_200), scale: 2)
        return QLPreviewReply(contextSize: snapshot.size, isBitmap: false) { context, _ in snapshot.draw(in: context) }
    }
}
