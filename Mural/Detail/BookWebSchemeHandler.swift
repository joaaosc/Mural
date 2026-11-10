import Foundation
import MuralBook
import WebKit

/// Liga o servidor do livro (`BookSchemeHandler`, a conta pura do pacote) ao esquema próprio da `WebPage`.
///
/// A leitura do zip (descompressão e conferência do CRC) roda numa tarefa fora do ator principal; se o WebKit desistir do
/// arquivo (outro capítulo, página fechada), a tarefa é cancelada.
nonisolated struct BookWebSchemeHandler: URLSchemeHandler {
    let server: BookSchemeHandler

    func reply(for request: URLRequest) -> AsyncThrowingStream<URLSchemeTaskResult, any Error> {
        let server = server
        let method = request.httpMethod
        let url = request.url
        return AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                let answer = server.respond(method: method, url: url)
                guard !Task.isCancelled, let url,
                    let response = HTTPURLResponse(
                        url: url, statusCode: answer.statusCode, httpVersion: "HTTP/1.1", headerFields: answer.headers)
                else {
                    continuation.finish()
                    return
                }
                continuation.yield(.response(response))
                continuation.yield(.data(answer.body))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
