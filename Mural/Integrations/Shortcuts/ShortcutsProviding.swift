import Foundation
import MuralKit

/// A permissão de Automação para ler os atalhos (Ajustes do Sistema › Privacidade e Segurança › Automação).
nonisolated enum ShortcutsAccess: Equatable, Sendable {
    case notDetermined
    case denied
    case granted
    /// O Shortcuts Events não existe ou não abriu neste Mac.
    case unavailable
}

/// Um atalho como a folha o mostra.
nonisolated struct ShortcutEntry: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let subtitle: String?
    let folderName: String?
    let colorHex: String?
}

/// A lista não pôde ser lida (permissão retirada no meio, tempo esgotado, alvo fechado).
nonisolated struct ShortcutsReadError: Error {
    /// O prazo (de um evento ou da leitura inteira) acabou.
    var timedOut = false
}

/// Ponte com o app Atalhos. Há uma versão real (um ator, que fala com o Shortcuts Events fora do ator principal) e uma falsa para
/// os testes.
protocol ShortcutsProviding: AnyObject, Sendable {
    /// A permissão atual, sem mostrar aviso nenhum.
    func authorization() async -> ShortcutsAccess
    /// Mostra o aviso do macOS se a pessoa ainda não decidiu. Só no clique em "Permitir acesso".
    func requestAccess() async -> ShortcutsAccess
    func shortcuts() async throws -> [ShortcutEntry]
}

/// Escolhe a ponte: a falsa nos testes de interface, a de Apple Events no uso normal.
@MainActor
enum ShortcutsCenter {
    #if DEBUG
    static let shared: any ShortcutsProviding =
        LaunchConfiguration.isUITesting
        ? FakeShortcutsLibrary(access: LaunchConfiguration.deniesShortcuts ? .denied : .granted) : ScriptingShortcutsLibrary()
    #else
    static let shared: any ShortcutsProviding = ScriptingShortcutsLibrary()
    #endif
}

/// Agrupa e filtra os atalhos da folha. Pura, para testar.
nonisolated enum ShortcutGrouping {
    struct Folder: Identifiable, Equatable {
        /// `nil`: atalhos fora de pasta.
        var name: String?
        var entries: [ShortcutEntry]
        var id: String { name ?? "" }
    }

    /// Atalhos cujo nome ou subtítulo contém a busca (sem diferenciar maiúsculas e acentos), por pasta em ordem alfabética, os sem
    /// pasta por último; dentro da pasta, por nome.
    static func folders(_ entries: [ShortcutEntry], query: String) -> [Folder] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = entries.filter {
            term.isEmpty || $0.name.localizedStandardContains(term) || ($0.subtitle?.localizedStandardContains(term) ?? false)
        }
        let byName = { (lhs: ShortcutEntry, rhs: ShortcutEntry) in lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending }
        return Dictionary(grouping: matching, by: \.folderName)
            .map { Folder(name: $0.key, entries: $0.value.sorted(by: byName)) }
            .sorted { lhs, rhs in
                guard let left = lhs.name else { return false }
                guard let right = rhs.name else { return true }
                return left.localizedStandardCompare(right) == .orderedAscending
            }
    }
}

extension ShortcutEntry {
    /// O cartão do atalho. `open-shortcut` abre o atalho no app para ver; rodar fica com o ▶ do cartão, só em mural próprio. A URL
    /// passa pelo classificador, como se a pessoa tivesse colado o link (mesmos tetos de texto).
    nonisolated var draft: AppLinkDraft? {
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "open-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: name)]
        // `URLComponents` deixa o "+" cru, e quem lê o endereço como formulário o troca por espaço.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url, var draft = AppLinkClassifier.classify(url), draft.app == .shortcuts else { return nil }
        draft.subtitle = folderName
        return draft
    }
}
