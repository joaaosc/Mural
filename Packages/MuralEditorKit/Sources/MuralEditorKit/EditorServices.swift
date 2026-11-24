import MuralKit
import SwiftUI

/// O que o editor de texto pede ao app que o hospeda: o Buvard, que tem a tira de cartão do mural, a busca do Apple Music e os
/// lembretes; ou o Editor do Buvard, o app auxiliar, que tem só o que cabe no próprio pacote.
///
/// Chega ao editor pelo ambiente (`editorServices`). Sem nada no ambiente (prévias, testes), vale `BasicEditorServices`. Cada
/// requisito tem um padrão nesta extensão: um app só reescreve o que tem de melhor.
@MainActor
public protocol EditorServices: AnyObject {
    /// O nome do app nas frases do editor: "Para procurar músicas, o Buvard precisa…".
    var appName: String { get }

    /// A tira de um cartão embutido como o texto a mostra (miniatura, capa da música, prévia do link e as cores do tema). Vira
    /// imagem de uma vez (`ImageRenderer`): nada dela pode depender de carregamento assíncrono.
    func cardStrip(for card: EmbeddedCard, title: String) -> AnyView

    /// O que a leitura de tela diz de um cartão embutido: "Música, Abbey Road".
    func cardLabel(for card: EmbeddedCard, title: String) -> String

    /// O raio dos cantos dos cartões do tema; a imagem colada no texto usa o mesmo.
    var cardCornerRadius: CGFloat { get }

    /// O catálogo do Apple Music de "Música…"; `nil` tira o item do botão Inserir e do menu.
    var musicCatalog: (any EditorMusicCatalog)? { get }

    /// Uma linha dos resultados da busca de música: capa, título e o que mais o app sabe dizer do item.
    func musicSearchRow(for music: MusicSnapshot) -> AnyView

    /// O app tem a folha de lembretes de "Lembrete…"; sem ela, o item sai do botão Inserir e do menu.
    var offersReminders: Bool { get }

    /// A folha que escolhe lembretes para embutir no texto. Só é pedida com `offersReminders`.
    func reminderPicker(onPick: @escaping ([ReminderSnapshot]) -> Void) -> AnyView
}

extension EditorServices {
    public var appName: String { "Buvard" }

    public func cardStrip(for card: EmbeddedCard, title: String) -> AnyView {
        AnyView(EditorCardStrip(card: card, title: title))
    }

    public func cardLabel(for card: EmbeddedCard, title: String) -> String {
        EditorCardWording.label(for: card, title: title)
    }

    // O mesmo raio do cartão de papel do Buvard (`Theme.cardCorner`): a nota tem os mesmos cantos nos dois apps.
    public var cardCornerRadius: CGFloat { 10 }

    public var musicCatalog: (any EditorMusicCatalog)? { nil }

    public func musicSearchRow(for music: MusicSnapshot) -> AnyView {
        AnyView(EditorMusicRow(music: music))
    }

    public var offersReminders: Bool { false }

    public func reminderPicker(onPick: @escaping ([ReminderSnapshot]) -> Void) -> AnyView {
        AnyView(EmptyView())
    }
}

/// Os serviços que o próprio pacote oferece: tira simples, sem busca de música e sem lembretes. Vale nas prévias, nos testes e
/// quando o app não põe os seus no ambiente.
public final class BasicEditorServices: EditorServices {
    public static let shared = BasicEditorServices()

    public init() {}
}

extension EnvironmentValues {
    /// Os serviços do app que hospeda o editor; `nil` usa `BasicEditorServices`.
    @Entry public var editorServices: (any EditorServices)? = nil
}

extension EnvironmentValues {
    /// Os serviços do ambiente, ou os do pacote.
    var resolvedEditorServices: any EditorServices {
        editorServices ?? BasicEditorServices.shared
    }
}
