import Darwin
import Foundation

/// Resolve o nome de um servidor nos endereços numéricos em que ele atende. Existe para a `NetworkAddressPolicy` olhar o que um
/// nome "público" de fato aponta; é injetável para o teste não depender da rede.
public struct HostResolver: Sendable {
    /// O que a consulta devolveu.
    public enum Resolution: Sendable, Equatable {
        /// Os endereços numéricos do nome ("93.184.216.34", "2606:2800::1").
        case addresses([String])
        /// O nome não resolveu; a política falha fechada porque não pode conferir o endereço da conexão.
        case unresolved
        /// O prazo acabou sem resposta. Não vale como "não resolve": o sistema guarda a resposta que chegar depois e a conexão
        /// que vier em seguida usaria exatamente ela.
        case timedOut
    }

    private let lookup: @Sendable (String) async -> Resolution

    public init(_ lookup: @escaping @Sendable (String) async -> Resolution) {
        self.lookup = lookup
    }

    public func resolve(_ host: String) async -> Resolution { await lookup(host) }

    /// O resolvedor do sistema (`getaddrinfo`), com prazo curto.
    public static let system = HostResolver { host in await SystemLookup.resolve(host, deadline: .seconds(3)) }
}

/// `getaddrinfo` bloqueia a thread por segundos quando o servidor de nomes demora e não aceita cancelamento: roda numa fila
/// do GCD (nunca no ator principal nem no pool cooperativo do Swift) e quem espera é solto no prazo, sem esperar por ela.
private enum SystemLookup {
    static func resolve(_ host: String, deadline: Duration) async -> HostResolver.Resolution {
        guard !Task.isCancelled else { return .unresolved }
        let (answers, continuation) = AsyncStream<HostResolver.Resolution>.makeStream(bufferingPolicy: .bufferingOldest(1))
        defer { continuation.finish() }
        DispatchQueue.global(qos: .userInitiated).async { continuation.yield(lookup(host)) }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + deadline.timeInterval) {
            continuation.yield(.timedOut)
        }
        var iterator = answers.makeAsyncIterator()
        return await iterator.next() ?? .unresolved
    }

    private static func lookup(_ host: String) -> HostResolver.Resolution {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var head: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &head) == 0, let head else { return .unresolved }
        defer { freeaddrinfo(head) }
        var addresses: [String] = []
        var node: UnsafeMutablePointer<addrinfo>? = head
        while let current = node {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if let address = current.pointee.ai_addr,
                getnameinfo(address, current.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0
            {
                // O endereço numérico vai até o primeiro zero do buffer.
                let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                addresses.append(String(decoding: bytes, as: UTF8.self))
            }
            node = current.pointee.ai_next
        }
        return addresses.isEmpty ? .unresolved : .addresses(addresses)
    }
}

extension Duration {
    fileprivate var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
