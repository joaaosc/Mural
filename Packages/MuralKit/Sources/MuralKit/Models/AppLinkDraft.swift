import Foundation

/// Um link de app reconhecido (`AppLinkClassifier`), ainda sem cartão.
public struct AppLinkDraft: Sendable, Hashable {
    public var app: AppLinkApp
    public var url: URL
    public var title: String?
    public var subtitle: String?
    public var place: PlaceInfo?
    /// Evento do Calendário escolhido na folha de eventos (o link colado não traz um).
    public var event: EventInfo?
    /// O que o link do Livros já diz do livro (o número da loja).
    public var book: AppLinkBook?

    public init(
        app: AppLinkApp, url: URL, title: String? = nil, subtitle: String? = nil, place: PlaceInfo? = nil, event: EventInfo? = nil,
        book: AppLinkBook? = nil
    ) {
        self.app = app
        self.url = url
        self.title = title
        self.subtitle = subtitle
        self.place = place
        self.event = event
        self.book = book
    }

    /// O estado que o cartão guarda; sem título, o nome do app.
    public var snapshot: AppLinkSnapshot {
        AppLinkSnapshot(
            app: app, url: url, title: title ?? app.displayName, subtitle: subtitle, place: place, event: event, book: book)
    }
}
