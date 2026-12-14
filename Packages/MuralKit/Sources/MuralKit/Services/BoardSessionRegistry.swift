import Foundation

/// Garante uma única `BoardSession` viva por `BoardID`.
///
/// Abrir é single-flight: duas cenas que pedem o mesmo mural ao mesmo tempo recebem a
/// mesma instância, nunca dois escritores do mesmo package. Janelas usam `acquire` e
/// `release`; a sessão só é aposentada quando o último dono a solta e ela está limpa.
/// Uma sessão suja sem donos fica registrada para que a próxima janela a recupere.
public actor BoardSessionRegistry {
    public nonisolated let library: BoardLibrary
    private var sessions: [BoardID: BoardSession] = [:]
    private var opening: [BoardID: Task<BoardSession, Error>] = [:]
    private var openingGeneration: [BoardID: UUID] = [:]
    private var owners: [BoardID: Int] = [:]
    private var ownerEpoch: [BoardID: UInt64] = [:]
    private var promotingDraftID: BoardID?

    public init(library: BoardLibrary) {
        self.library = library
    }

    public func open(_ route: BoardRoute) async throws -> BoardSession {
        let id = try Self.boardID(of: route)
        guard promotingDraftID != id else { throw BoardLibraryError.unavailableRoute(route) }
        if let existing = sessions[id] { return existing }
        if let pending = opening[id] {
            let generation = openingGeneration[id]
            let session = try await pending.value
            guard let generation, openingGeneration[id] == generation else {
                await session.retire()
                throw BoardLibraryError.unavailableRoute(route)
            }
            if let existing = sessions[id] { return existing }
            sessions[id] = session
            return session
        }

        let generation = UUID()
        let library = self.library
        let task = Task<BoardSession, Error> {
            guard let snapshot = try await library.open(route) else {
                throw BoardLibraryError.unavailableRoute(route)
            }
            return BoardSession(
                snapshot: snapshot, repository: try await library.repository(for: route), requiresExistingPackage: true)
        }
        opening[id] = task
        openingGeneration[id] = generation
        do {
            let session = try await task.value
            guard openingGeneration[id] == generation else {
                await session.retire()
                throw BoardLibraryError.unavailableRoute(route)
            }
            opening[id] = nil
            if let existing = sessions[id] { return existing }
            sessions[id] = session
            return session
        } catch {
            if openingGeneration[id] == generation {
                opening[id] = nil
                openingGeneration[id] = nil
            }
            throw error
        }
    }

    /// Abre (ou reutiliza) a sessão e registra mais um dono.
    public func acquire(_ route: BoardRoute) async throws -> BoardSession {
        let id = try Self.boardID(of: route)
        let epoch = ownerEpoch[id, default: 0]
        owners[id, default: 0] += 1
        do {
            return try await open(route)
        } catch {
            if ownerEpoch[id, default: 0] == epoch { dropOwner(of: id) }
            throw error
        }
    }

    /// Solta um dono. Devolve `true` quando a sessão foi aposentada e removida; uma
    /// sessão suja continua registrada (e viva) para não perder alterações.
    @discardableResult
    public func release(_ id: BoardID) async -> Bool {
        dropOwner(of: id)
        guard owners[id] == nil else { return false }
        guard let session = sessions[id] else { return true }
        guard await !session.isDirty else { return false }
        // Outra janela pode ter adquirido a sessão durante a suspensão acima.
        guard owners[id] == nil, sessions[id] === session else { return false }
        sessions[id] = nil
        openingGeneration[id] = nil
        await session.retire()
        return true
    }

    /// Remoção forçada (renomeação antiga, testes). A sessão removida é aposentada.
    public func close(_ id: BoardID) async {
        ownerEpoch[id, default: 0] &+= 1
        owners[id] = nil
        opening[id]?.cancel()
        opening[id] = nil
        openingGeneration[id] = nil
        guard let session = sessions.removeValue(forKey: id) else { return }
        await session.retire()
    }

    public func session(for id: BoardID) -> BoardSession? {
        sessions[id]
    }

    public func ownerCount(for id: BoardID) -> Int {
        owners[id] ?? 0
    }

    @discardableResult
    public func promoteWelcomeDraft(name: String) async throws -> BoardRoute {
        if let issue = BoardName.issue(in: name) { throw BoardLibraryError.invalidName(issue) }
        let state = try await library.lifecycleState()
        let draftID = state?.stableWelcomeID
        guard promotingDraftID == nil else { throw BoardLibraryError.welcomeDraftTransitionInProgress }
        if let draftID { promotingDraftID = draftID }
        defer { if let draftID, promotingDraftID == draftID { promotingDraftID = nil } }
        var draftSession: BoardSession?
        if let draftID {
            if let openingTask = opening[draftID] {
                let generation = openingGeneration[draftID]
                let draft = try await openingTask.value
                guard generation != nil, openingGeneration[draftID] == generation else {
                    throw BoardLibraryError.unavailableRoute(.welcomeDraft(draftID))
                }
                opening[draftID] = nil
                if sessions[draftID] == nil { sessions[draftID] = draft }
            }
            if let draft = sessions[draftID] {
                try await draft.prepareForPromotion()
                draftSession = draft
            }
        }
        do {
            let route = try await library.promoteWelcomeDraft(name: name)
            if let draftID, let draftSession {
                if sessions[draftID] === draftSession { sessions[draftID] = nil }
                ownerEpoch[draftID, default: 0] &+= 1
                owners[draftID] = nil
                openingGeneration[draftID] = nil
                await draftSession.finishPromotion()
            }
            return route
        } catch {
            await draftSession?.cancelPromotion()
            throw error
        }
    }

    private func dropOwner(of id: BoardID) {
        let remaining = (owners[id] ?? 0) - 1
        owners[id] = remaining > 0 ? remaining : nil
    }

    private static func boardID(of route: BoardRoute) throws -> BoardID {
        switch route {
        case .library:
            throw BoardLibraryError.unavailableRoute(route)
        case .welcomeDraft(let id), .saved(let id):
            return id
        }
    }
}
