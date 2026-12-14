import Foundation

/// Quais endereços vindos de conteúdo importado (lembrete, música, link dentro de PDF, cartão de app) podem ser entregues ao sistema.
///
/// Um `.mural` de outra pessoa não é confiável: um clique não pode abrir `file:`, `smb:` nem esquemas de apps quaisquer. Do cartão de
/// app só abrem os links que `AppLinkClassifier` reconhece, e `shortcuts://run-shortcut`, que roda um atalho sem perguntar, só num
/// mural próprio: num mural recebido, o atalho só abre no app Atalhos.
public enum ExternalURLPolicy {
    /// Esquemas de fora da web que o sistema pode abrir: e-mail, ligação, mensagem e FaceTime.
    public static let systemSchemes: Set<String> = ["mailto", "tel", "sms", "facetime", "facetime-audio"]

    private static let appleMusicHosts: Set<String> = ["music.apple.com", "itunes.apple.com", "geo.music.apple.com"]

    /// Indica se o endereço pode ser aberto: `http`/`https` com host e sem credenciais, ou um dos `systemSchemes`.
    public static func allowsOpening(_ url: URL) -> Bool {
        if WebLink.isCredentialFreeWebAddress(url) { return true }
        guard let scheme = url.scheme?.lowercased() else { return false }
        return systemSchemes.contains(scheme)
    }

    /// Indica se o link de um cartão de app pode ser aberto: só os que `AppLinkClassifier` reconhece, e rodar um atalho
    /// (`shortcuts://run-shortcut`) só num mural próprio (`ownBoard`).
    public static func allowsOpeningAppLink(_ url: URL, ownBoard: Bool) -> Bool {
        guard AppLinkClassifier.classify(url) != nil,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return false }
        let runsShortcut = components.scheme?.lowercased() == "shortcuts" && components.host?.lowercased() == "run-shortcut"
        return ownBoard || !runsShortcut
    }

    /// Indica se o endereço é um link `https` do Apple Music (host exato, sem diferenciar maiúsculas).
    public static func isAppleMusicWebLink(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == "https",
            let host = components.host?.lowercased()
        else { return false }
        return appleMusicHosts.contains(host)
    }
}
