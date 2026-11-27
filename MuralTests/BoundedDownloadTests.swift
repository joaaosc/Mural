import Foundation
import MuralKit
import Synchronization
import Testing

@testable import Mural

struct BoundedDownloadTests {
    @Test("Pedido inicial HTTP é recusado antes de iniciar a sessão")
    func initialHTTPRequestIsRefused() async {
        let server = StubServer()
        server.respond("/arquivo", html: "<head></head>")
        await assertRequestRefused(
            server.url("/arquivo", scheme: "http"), server: server,
            resolution: .addresses(["93.184.216.34"]))
    }

    @Test("Nome sem resposta DNS é recusado antes de iniciar a sessão")
    func unresolvedInitialHostIsRefused() async {
        let server = StubServer()
        server.respond("/arquivo", html: "<head></head>")
        await assertRequestRefused(server.url("/arquivo"), server: server, resolution: .unresolved)
    }

    @Test("Lista DNS vazia é recusada antes de iniciar a sessão")
    func emptyInitialAddressListIsRefused() async {
        let server = StubServer()
        server.respond("/arquivo", html: "<head></head>")
        await assertRequestRefused(server.url("/arquivo"), server: server, resolution: .addresses([]))
    }

    @Test("Credenciais embutidas na URL são recusadas antes de iniciar a sessão")
    func userInfoIsRefusedBeforeStartingTheSession() async throws {
        let server = StubServer()
        server.respond("/arquivo", html: "<head></head>")
        var components = try #require(URLComponents(url: server.url("/arquivo"), resolvingAgainstBaseURL: false))
        components.user = "user"
        components.password = "secret"
        let url = try #require(components.url)
        await assertRequestRefused(url, server: server, resolution: .addresses(["93.184.216.34"]))
    }

    @Test("Validação TLS padrão continua habilitada sem fornecer credencial")
    func serverTrustUsesDefaultHandling() {
        let result = challengeResult(for: NSURLAuthenticationMethodServerTrust)
        #expect(result.disposition == .performDefaultHandling)
        #expect(!result.providedCredential)
    }

    @Test(
        "Desafios que poderiam pedir credenciais ou certificado de cliente são recusados sem credencial",
        arguments: [
            NSURLAuthenticationMethodHTTPBasic,
            NSURLAuthenticationMethodHTTPDigest,
            NSURLAuthenticationMethodNTLM,
            NSURLAuthenticationMethodNegotiate,
            NSURLAuthenticationMethodClientCertificate,
        ])
    func nonServerTrustChallengesAreRejectedWithoutCredential(_ method: String) {
        let proposedCredential = URLCredential(user: "user", password: "secret", persistence: .forSession)
        let result = challengeResult(for: method, proposedCredential: proposedCredential)
        #expect(result.disposition == .rejectProtectionSpace)
        #expect(!result.providedCredential)
    }

    private func challengeResult(
        for method: String, proposedCredential: URLCredential? = nil
    ) -> (disposition: URLSession.AuthChallengeDisposition?, providedCredential: Bool) {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: URL(string: "https://example.com/")!)
        let task = session.dataTask(with: request)
        let download = BoundedDownload(resolver: .init { _ in .addresses(["93.184.216.34"]) }) { _ in nil }
        let sender = ChallengeSender()
        let space = URLProtectionSpace(
            host: "example.com", port: 443, protocol: "https", realm: nil, authenticationMethod: method)
        let challenge = URLAuthenticationChallenge(
            protectionSpace: space,
            proposedCredential: proposedCredential,
            previousFailureCount: 0,
            failureResponse: nil,
            error: nil,
            sender: sender)
        let result = Mutex<(URLSession.AuthChallengeDisposition?, Bool)>((nil, false))

        download.urlSession(session, task: task, didReceive: challenge) { disposition, credential in
            result.withLock { $0 = (disposition, credential != nil) }
        }

        return result.withLock { (disposition: $0.0, providedCredential: $0.1) }
    }

    private func assertRequestRefused(
        _ url: URL, server: StubServer, resolution: HostResolver.Resolution
    ) async {
        let session = StubURLProtocol.session()
        defer { session.invalidateAndCancel() }
        let resolver = HostResolver { _ in resolution }
        let error = await #expect(throws: URLError.self) {
            try await BoundedDownload.load(URLRequest(url: url), using: session, resolver: resolver) { _ in
                BoundedDownload.Plan(maximumBytes: 128, failsAboveMaximum: true)
            }
        }
        #expect(error?.code == .unsupportedURL)
        #expect(server.requests.isEmpty)
    }
}

private final class ChallengeSender: NSObject, URLAuthenticationChallengeSender, @unchecked Sendable {
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}
}
