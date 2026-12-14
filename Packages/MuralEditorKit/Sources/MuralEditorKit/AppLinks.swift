import Foundation

/// Os endereços das páginas públicas do Buvard (política de privacidade e suporte), abertos de dentro dos dois apps: a
/// diretriz 5.1.1(i) da Mac App Store pede o link da política também no app. Moram neste pacote porque o Buvard e o Editor do
/// Buvard os usam.
public enum AppLinks {
    /// A base do site, num lugar só. Provisória: `.invalid` é um domínio reservado que nunca resolve. Trocar esta linha pela
    /// base publicada (por exemplo `https://<usuario>.github.io/buvard-site/`); o `scripts/verify-app-store.sh` reprova o
    /// pacote de loja enquanto este texto provisório estiver aqui.
    static let site = URL(string: "https://endereco-a-definir.invalid/")!

    private static let pages = links(for: Bundle.main.preferredLocalizations.first ?? "pt-BR")
    public static let privacyPolicy = pages.privacy
    public static let support = pages.support

    static func links(for localization: String) -> (privacy: URL, support: URL) {
        let paths: (String, String) =
            switch Locale(identifier: localization).language.languageCode?.identifier {
            case "en": ("en/privacy/", "en/support/")
            case "es": ("es/privacidad/", "es/soporte/")
            case "de": ("de/datenschutz/", "de/support/")
            case "fr": ("fr/confidentialite/", "fr/assistance/")
            default: ("privacidade/", "suporte/")
            }
        return (site.appending(path: paths.0), site.appending(path: paths.1))
    }
}
