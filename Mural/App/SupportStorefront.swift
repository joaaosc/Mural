import Foundation
import Observation
import StoreKit

/// A decisão depende da conta da App Store, nunca do idioma ou da região do Mac.
@MainActor @Observable
final class SupportStorefront {
    static let profileURL = URL(string: "https://ko-fi.com/joaaosc")

    private(set) var isAvailable = false
    private let profile: URL?
    @ObservationIgnored private var revision = 0

    init(profile: URL? = SupportStorefront.profileURL) {
        self.profile = profile
    }

    #if DEBUG
    @ObservationIgnored private var source: (@MainActor () async -> String?)?
    @ObservationIgnored private var changes: AsyncStream<Void>?

    convenience init(profile: URL?, changes: AsyncStream<Void>, source: @escaping @MainActor () async -> String?) {
        self.init(profile: profile)
        self.changes = changes
        self.source = source
    }
    #endif

    private func country() async -> String? {
        #if DEBUG
        if let source { return await source() }
        #endif
        return await Storefront.current?.countryCode
    }

    func hide() {
        revision += 1
        isAvailable = false
    }

    func observe() async {
        guard profile != nil else { return }
        #if DEBUG
        if let changes {
            await observe(changes)
            return
        }
        #endif
        await observe(Storefront.updates)
    }

    private func observe<Updates: AsyncSequence>(_ sequence: Updates) async where Updates.Failure == Never, Updates.Element: Sendable {
        var updates = sequence.makeAsyncIterator()
        await refresh()
        while !Task.isCancelled, await updates.next(isolation: MainActor.shared) != nil {
            await refresh()
        }
    }

    func refresh() async { await refresh(current: country) }

    func refresh(current: () async -> String?) async {
        guard !Task.isCancelled else { return }
        hide()
        let request = revision
        guard profile != nil, await current() == "USA", !Task.isCancelled, request == revision else { return }
        isAvailable = true
    }

    /// Uma troca de conta durante a consulta invalida o clique, inclusive se outra conta americana entrar.
    func destination() async -> URL? { await destination(current: country) }

    func destination(current: () async -> String?) async -> URL? {
        guard isAvailable else { return nil }
        let request = revision
        let country = await current()
        guard request == revision, !Task.isCancelled else { return nil }
        guard country == "USA" else {
            hide()
            return nil
        }
        return profile
    }
}
