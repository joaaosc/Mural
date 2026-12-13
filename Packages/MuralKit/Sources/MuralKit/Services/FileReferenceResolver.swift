import Foundation

/// Encontra neste Mac o arquivo ou a pasta de um cartão de referência (`FileReferenceInfo`) pelo marcador de acesso.
///
/// O marcador com escopo de segurança é o que devolve à sandbox o direito de ler um alvo que a pessoa escolheu antes; ele falha quando
/// o alvo foi apagado. Sem marcador (cartão vindo de outro Mac ou de um pacote, ou criação que falhou), o caminho guardado só serve
/// para conferir se algo ainda existe ali, sem dar acesso ao conteúdo; dentro da sandbox, essa conferência pode dizer "não existe"
/// mesmo quando existe. Resolver toca o disco: chame fora do ator principal.
public enum FileReferenceResolver {
    public enum Resolution: Equatable, Sendable {
        /// O alvo existe. `refreshed` traz nome, tamanho, tipo e caminho relidos, com o marcador regravado quando estava velho
        /// (`bookmarkIsStale`: o alvo mudou de nome ou de lugar) e `isMissing == false`. Não carrega a URL: o acesso de sandbox já foi
        /// encerrado quando `resolve` devolve; para abrir o alvo use `withAccess(to:_:)`.
        case found(refreshed: FileReferenceInfo, bookmarkIsStale: Bool)
        case missing
    }

    /// Sem janela (a resolução roda fora do ator principal) e sem montar volumes de rede: um disco desligado conta como não encontrado.
    private static let resolutionOptions: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI, .withoutMounting]
    private static let creationOptions: URL.BookmarkCreationOptions = [.withSecurityScope, .securityScopeAllowOnlyReadAccess]

    public static func resolve(_ info: FileReferenceInfo) -> Resolution {
        guard let bookmark = info.bookmark else {
            guard let path = info.path, FileManager.default.fileExists(atPath: path) else { return .missing }
            var refreshed = info
            refreshed.isMissing = false
            return .found(refreshed: refreshed, bookmarkIsStale: false)
        }
        guard let (url, isStale) = try? resolvedURL(bookmark) else { return .missing }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }

        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentTypeKey])
        return refreshed(info, at: url, isStale: isStale, values: values)
    }

    /// Na conferência automática, `nil` mantém o estado guardado quando o alvo não pôde ser verificado.
    public static func resolveBookmarked(_ info: FileReferenceInfo) -> Resolution? {
        guard let bookmark = info.bookmark else { return nil }
        do {
            let (url, isStale) = try resolvedURL(bookmark)
            guard url.startAccessingSecurityScopedResource() else { return nil }
            defer { url.stopAccessingSecurityScopedResource() }

            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentTypeKey])
            return refreshed(info, at: url, isStale: isStale, values: values)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return .missing
        } catch CocoaError.fileReadCorruptFile {
            // O macOS também devolve 259 após exclusão. Confira o próprio marcador, sem consultar o caminho.
            return NSURL.resourceValues(forKeys: [.nameKey], fromBookmarkData: bookmark) == nil ? nil : .missing
        } catch {
            return nil
        }
    }

    private static func refreshed(
        _ info: FileReferenceInfo, at url: URL, isStale: Bool, values: URLResourceValues?
    ) -> Resolution {
        var refreshed = info
        refreshed.displayName = FileManager.default.displayName(atPath: url.path)
        refreshed.isDirectory = values?.isDirectory == true
        refreshed.byteCount = refreshed.isDirectory ? nil : values?.fileSize.map(Int64.init)
        refreshed.typeIdentifier = values?.contentType?.identifier ?? info.typeIdentifier
        refreshed.path = url.path
        refreshed.isMissing = false
        // O marcador novo só pode ser criado com o acesso aberto; se falhar, o velho continua valendo enquanto resolver.
        if isStale, let fresh = try? url.bookmarkData(options: creationOptions, includingResourceValuesForKeys: nil, relativeTo: nil) {
            refreshed.bookmark = fresh
        }
        return .found(refreshed: refreshed, bookmarkIsStale: isStale)
    }

    /// Roda `body` com o acesso de sandbox ao alvo aberto e o fecha logo depois (para abrir ou revelar no Finder). `nil`, sem rodar
    /// `body`, quando o alvo não foi encontrado. Sem marcador também devolve `nil`: o caminho guardado serve só para `resolve`
    /// conferir que existe algo ali (`.found` sem acesso), e a sandbox não deixaria abri-lo.
    @discardableResult
    public static func withAccess<T>(
        to info: FileReferenceInfo, onRefresh: (FileReferenceInfo) -> Void = { _ in }, _ body: (URL) throws -> T
    ) rethrows -> T? {
        guard let bookmark = info.bookmark else { return nil }
        guard let (url, isStale) = try? resolvedURL(bookmark) else { return nil }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if isStale, let fresh = try? url.bookmarkData(options: creationOptions, includingResourceValuesForKeys: nil, relativeTo: nil) {
            var updated = info
            updated.bookmark = fresh
            updated.path = url.path
            updated.isMissing = false
            onRefresh(updated)
        }
        return try body(url)
    }

    private static func resolvedURL(_ bookmark: Data) throws -> (URL, Bool) {
        var isStale = false
        let url = try URL(
            resolvingBookmarkData: bookmark, options: resolutionOptions, relativeTo: nil, bookmarkDataIsStale: &isStale)
        return (url, isStale)
    }
}
