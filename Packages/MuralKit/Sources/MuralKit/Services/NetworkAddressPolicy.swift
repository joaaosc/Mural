import Darwin
import Foundation

/// Decide se um endereço pode ser buscado automaticamente: só páginas da internet pública. Recusa a rede local
/// e o próprio Mac, para que um mural vindo de fora não use o app para sondar o que está atrás do roteador.
public enum NetworkAddressPolicy {
    public static func isPublicWebAddress(_ url: URL) -> Bool {
        guard let host = canonicalHost(of: url) else { return false }
        return isPublic(canonicalHost: host)
    }

    /// Como `isPublicWebAddress(_:)`, e além disso, para um NOME (não um número), consulta o que ele aponta: se QUALQUER endereço
    /// devolvido não for público pela mesma política (um nome público registrado para 10.0.0.5 ou 127.0.0.1), recusa. Chamar antes
    /// de cada requisição e redirecionamento.
    /// - Nome sem endereços ou sem resposta recusa. Prazo estourado também recusa (ver `HostResolver`).
    /// - Limite que resta: o sistema resolve o nome DE NOVO ao conectar, e um servidor de nomes hostil pode responder outra
    ///   coisa na segunda vez (DNS rebinding). Fechar isso exigiria conectar direto ao endereço já conferido, o que o
    ///   `URLSession` não permite sem perder o certificado do nome; a conferência aqui cobre o caso comum (nome fixo para dentro
    ///   da rede) e o mDNSResponder, que guarda a resposta e a devolve na conexão seguinte.
    public static func isPublicWebAddress(_ url: URL, resolver: HostResolver) async -> Bool {
        guard let host = canonicalHost(of: url), isPublic(canonicalHost: host) else { return false }
        // Endereço numérico já foi conferido acima; só nome tem o que consultar.
        guard parseIPv4(host) == nil, parseIPv6(host) == nil else { return true }
        switch await resolver.resolve(host) {
        case .unresolved: return false
        case .timedOut: return false
        case .addresses(let addresses): return !addresses.isEmpty && addresses.allSatisfy(isPublicAddress)
        }
    }

    /// Um endereço numérico devolvido pelo resolvedor. Texto que não é endereço nenhum não passa.
    private static func isPublicAddress(_ text: String) -> Bool {
        if let v4 = parseIPv4(text) { return isPublic(v4: v4) }
        if let v6 = parseIPv6(text) { return isPublic(v6: v6) }
        return false
    }

    /// O nome do servidor como o resolvedor (IDNA) o vê, ou `nil` se o endereço nem é de web.
    private static func canonicalHost(of url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
            components.percentEncodedUser == nil, components.percentEncodedPassword == nil,
            var host = url.host(percentEncoded: false), !host.isEmpty
        else { return nil }
        // Como o resolvedor (IDNA) vê o nome: letras e dígitos de largura total viram ASCII e o ponto ideográfico vira ponto,
        // senão "nas。ｌｏｃａｌ" escaparia da lista de sufixos.
        host = host.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: "\u{3002}", with: ".").lowercased()
        // O IDNA apaga os invisíveis (hífen suave, espaço de largura zero, junções): "127\u{AD}.0.0.1" chegaria ao resolvedor
        // como 127.0.0.1 depois de passar pelas regras abaixo com outra cara. Nenhum nome público os tem.
        let isInvisible = { (scalar: Unicode.Scalar) in
            scalar.properties.isDefaultIgnorableCodePoint || [.control, .format].contains(scalar.properties.generalCategory)
        }
        guard !host.unicodeScalars.contains(where: isInvisible) else { return nil }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        // Ponto final de nome absoluto ("localhost.").
        while host.hasSuffix(".") { host.removeLast() }
        return host.isEmpty ? nil : host
    }

    private static func isPublic(canonicalHost host: String) -> Bool {
        if let v4 = parseIPv4(host) {
            // O `inet_pton` lê "0177.0.0.1" como 177.0.0.1, mas o resolvedor lê o zero à esquerda como octal (127.0.0.1):
            // só a forma canônica vale.
            guard v4.map(String.init).joined(separator: ".") == host else { return false }
            return isPublic(v4: v4)
        }
        if let v6 = parseIPv6(host) { return isPublic(v6: v6) }
        // Forma numérica que o resolvedor aceitaria (0x7f.1, 2130706433): não é nome público de verdade.
        if host.allSatisfy({ $0.isHexDigit || $0 == "." || $0 == "x" }), host.first?.isNumber == true { return false }

        guard host.contains(".") else { return false }
        for suffix in blockedSuffixes where host == suffix || host.hasSuffix("." + suffix) { return false }
        return true
    }

    /// Nomes que só existem dentro de uma rede (mDNS, roteadores, empresas) ou que são reservados e nunca são públicos.
    private static let blockedSuffixes = [
        "localhost", "local", "localdomain", "internal", "intranet", "lan", "home", "corp", "private", "home.arpa", "test",
        "invalid",
    ]

    private static func parseIPv4(_ text: String) -> [UInt8]? {
        var address = in_addr()
        guard inet_pton(AF_INET, text, &address) == 1 else { return nil }
        return withUnsafeBytes(of: &address) { Array($0) }
    }

    private static func parseIPv6(_ text: String) -> [UInt8]? {
        // Escopo ("fe80::1%en0") não faz parte do endereço.
        let bare = text.split(separator: "%", maxSplits: 1).first.map(String.init) ?? text
        var address = in6_addr()
        guard inet_pton(AF_INET6, bare, &address) == 1 else { return nil }
        return withUnsafeBytes(of: &address) { Array($0) }
    }

    private static func isPublic(v4 b: [UInt8]) -> Bool {
        switch (b[0], b[1], b[2]) {
        case (0, _, _), (10, _, _), (127, _, _): return false
        case (100, 64...127, _): return false
        case (169, 254, _): return false
        case (172, 16...31, _): return false
        case (192, 168, _): return false
        // Protocolos da IETF, documentação, retransmissão 6to4 e testes de desempenho: nunca um site.
        case (192, 0, 0), (192, 0, 2), (192, 88, 99), (198, 18...19, _), (198, 51, 100), (203, 0, 113): return false
        case (224..., _, _): return false
        default: return true
        }
    }

    private static func isPublic(v6 b: [UInt8]) -> Bool {
        // :: e ::1
        if b[0..<15].allSatisfy({ $0 == 0 }), b[15] <= 1 { return false }
        // fc00::/7, fe80::/10 e o antigo fec0::/10, ff00::/8
        if b[0] & 0xFE == 0xFC || b[0] == 0xFF { return false }
        if b[0] == 0xFE, b[1] >= 0x80 { return false }
        // Teredo (2001::/32), documentação (2001:db8::/32), descarte (100::/64) e NAT64 de uso local (64:ff9b:1::/48).
        if b[0] == 0x20, b[1] == 0x01, (b[2], b[3]) == (0, 0) || (b[2], b[3]) == (0x0D, 0xB8) { return false }
        if b[0] == 0x01, b[1..<8].allSatisfy({ $0 == 0 }) { return false }
        if b[0..<6] == [0x00, 0x64, 0xFF, 0x9B, 0x00, 0x01] { return false }
        // IPv4 mapeado (::ffff:a.b.c.d), traduzido (::ffff:0:a.b.c.d), compatível (::a.b.c.d) e NAT64 (64:ff9b::a.b.c.d):
        // vale a regra do IPv4 embutido.
        if b[0..<10].allSatisfy({ $0 == 0 }), b[10] == 0xFF, b[11] == 0xFF { return isPublic(v4: Array(b[12..<16])) }
        if b[0..<8].allSatisfy({ $0 == 0 }), b[8] == 0xFF, b[9] == 0xFF, b[10] == 0, b[11] == 0 {
            return isPublic(v4: Array(b[12..<16]))
        }
        if b[0..<12].allSatisfy({ $0 == 0 }) { return isPublic(v4: Array(b[12..<16])) }
        if b[0..<12] == [0x00, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0] { return isPublic(v4: Array(b[12..<16])) }
        // 6to4 (2002:a.b.c.d::/48): o IPv4 vem logo depois do prefixo.
        if b[0] == 0x20, b[1] == 0x02 { return isPublic(v4: Array(b[2..<6])) }
        return true
    }
}
