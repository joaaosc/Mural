import Foundation
import MuralKit

@MainActor
struct MuralExtensionContext {
    enum Scope: String, CaseIterable, Identifiable {
        case selection = "Seleção"
        case board = "Mural atual"
        case library = "Todos os murais"
        var id: Self { self }
    }

    struct Report {
        var boardCount = 0
        var exclusions: [String] = []
    }

    enum Failure: LocalizedError {
        case unavailable, emptySelection, limit, changed, save
        var errorDescription: String? {
            switch self {
            case .unavailable: "Abra um mural disponível antes de continuar."
            case .emptySelection: "Selecione os cartões cujo texto deseja compartilhar com a extensão."
            case .limit: "O texto excede o limite desta execução. Escolha um mural ou uma seleção menor."
            case .changed: "O mural de destino mudou durante a preparação. Tente salvar novamente."
            case .save: "Não foi possível guardar o resultado no mural."
            }
        }
    }

    let tabs: MuralTabs
    static let maximumTextBytes = 16 * 1_024 * 1_024
    static let maximumBatchBytes = 256 * 1_024

    /// `selected` é a seleção do momento do consentimento: relê-la aqui mandaria cartões que a pessoa não autorizou.
    func collect(
        scope: Scope,
        selected frozenSelection: Set<UUID>? = nil,
        consume: @escaping @Sendable ([String]) async throws -> Void,
        progress: @MainActor (Int, Int) -> Void
    ) async throws -> Report {
        try Task.checkCancellation()
        var report = Report()
        var totalBytes = 0
        switch scope {
        case .selection, .board:
            guard let session = tabs.selected?.session, let model = session.model,
                !model.isPersistenceSuspended
            else { throw Failure.unavailable }
            let selected = scope == .selection ? (frozenSelection ?? session.selectedItemIDs) : nil
            if let selected, selected.isEmpty { throw Failure.emptySelection }
            let snapshot = model.board
            let title = scope == .board ? session.title : nil
            try await deliver(
                snapshot, title: title, selected: selected, totalBytes: &totalBytes, consume: consume)
            report.boardCount = 1
            progress(1, 1)
        case .library:
            let listing = try await tabs.registry.library.listSavedReport()
            report.exclusions = listing.unreadable.map { "\($0.packageName): \($0.reason)" }
            let live = OpenBoardSessions.shared.live.filter { $0.registry.library === tabs.registry.library }
            var routes = listing.entries.map(\.route)
            for session in live where !routes.contains(session.route) { routes.append(session.route) }
            for (index, route) in routes.enumerated() {
                try Task.checkCancellation()
                let board: Board
                let title: String
                if let session = live.first(where: { $0.route == route }), let model = session.model {
                    guard !model.isPersistenceSuspended else {
                        report.exclusions.append("\(session.title): mural indisponível")
                        progress(index + 1, routes.count)
                        continue
                    }
                    board = model.board
                    title = session.title
                } else {
                    let name = listing.entries.first { $0.route == route }?.manifest.name ?? "Mural"
                    do {
                        guard let saved = try await tabs.registry.library.readBoard(route) else {
                            throw Failure.unavailable
                        }
                        board = saved
                        title = name
                    } catch {
                        try Task.checkCancellation()
                        report.exclusions.append("\(name): \(error.localizedDescription)")
                        progress(index + 1, routes.count)
                        continue
                    }
                }
                try await deliver(board, title: title, totalBytes: &totalBytes, consume: consume)
                report.boardCount += 1
                progress(index + 1, routes.count)
            }
        }
        try Task.checkCancellation()
        return report
    }

    // Uma cópia por mural evita manter toda a biblioteca viva durante a comunicação com a extensão.
    private func deliver(
        _ board: Board, title: String?, selected: Set<UUID>? = nil, totalBytes: inout Int,
        consume: @escaping @Sendable ([String]) async throws -> Void
    ) async throws {
        var batch: [String] = []
        var batchBytes = 0
        for text in Self.texts(in: board, title: title, selected: selected) {
            try Task.checkCancellation()
            let bytes = text.utf8.count
            guard bytes <= Self.maximumBatchBytes, totalBytes <= Self.maximumTextBytes - bytes else {
                throw Failure.limit
            }
            if batchBytes + bytes > Self.maximumBatchBytes {
                try await consume(batch)
                batch = []
                batchBytes = 0
            }
            batch.append(text)
            batchBytes += bytes
            totalBytes += bytes
        }
        if !batch.isEmpty { try await consume(batch) }
        try Task.checkCancellation()
    }

    /// Quantos murais "Todos os murais" vai ler, para o consentimento dizer o número.
    func libraryBoardCount() async throws -> Int {
        let listing = try await tabs.registry.library.listSavedReport()
        let routes = Set(listing.entries.map(\.route))
        let live = OpenBoardSessions.shared.live.filter { $0.registry.library === tabs.registry.library }
        return routes.union(live.map(\.route)).count
    }

    nonisolated static func texts(in board: Board, title: String?, selected: Set<UUID>? = nil) -> [String] {
        var result: [String] = []
        if let title { result.append(title) }
        for item in board.items where selected?.contains(item.id) ?? true {
            result.append(item.title)
            if let text = item.text { result.append(text) }
            if let caption = item.caption { result.append(caption) }
            if let checklist = item.checklist {
                if checklist.title != item.title { result.append(checklist.title) }
                result.append(checklist.intro)
                for section in checklist.sections {
                    result.append(section.title)
                    result.append(contentsOf: section.entries.map(\.text))
                }
            }
        }
        if selected == nil { result.append(contentsOf: board.freeTexts.map(\.text)) }
        return result.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    func save(png: Data, note: String, in session: BoardWindowSession) async throws {
        guard session.canEdit, let model = session.model, !model.isPersistenceSuspended else { throw Failure.unavailable }
        guard !png.isEmpty, png.count <= 16 * 1_024 * 1_024, !note.isEmpty,
            note.utf8.count <= Self.maximumBatchBytes
        else { throw Failure.limit }
        let revision = model.boardRevision
        let epoch = session.presentationEpoch
        let prepared = await model.prepareData(png, fileExtension: "png", kind: .image, title: "Nuvem de Palavras")
        guard !Task.isCancelled, session.canEdit, session.model === model, !model.isPersistenceSuspended,
            session.presentationEpoch == epoch, model.boardRevision == revision
        else {
            model.discard(prepared)
            if Task.isCancelled { throw CancellationError() }
            throw Failure.changed
        }
        guard prepared.failures.isEmpty, !prepared.items.isEmpty else {
            model.discard(prepared)
            throw Failure.save
        }
        let created = model.commit(prepared, accompanyingText: note)
        guard !created.isEmpty else { throw Failure.save }
        session.recordCreation("Guardar Nuvem de Palavras", items: Set(created.map(\.id)))
        session.captureBoardIfNeeded()
    }

    func save(note: String, in session: BoardWindowSession) throws {
        try Task.checkCancellation()
        guard session.canEdit, let model = session.model, !model.isPersistenceSuspended else { throw Failure.unavailable }
        guard !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            note.utf8.count <= Self.maximumBatchBytes
        else { throw Failure.limit }
        guard let created = model.importText(note, as: .text) else { throw Failure.save }
        session.recordCreation("Adicionar Resultado da Extensão", items: [created.id])
        session.captureBoardIfNeeded()
    }
}
