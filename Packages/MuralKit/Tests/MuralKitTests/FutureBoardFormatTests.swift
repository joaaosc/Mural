import Foundation
import Testing

@testable import MuralKit

/// Um mural de uma build mais nova pode ter tipos de cartão e campos que esta build não conhece. A versão é lida antes do resto,
/// para o mural valer como "de uma versão mais nova" (e nada ser tocado) em vez de "ilegível".
@Suite("Mural de formato futuro")
struct FutureBoardFormatTests {
    /// Versão e forma que nenhuma build conhece: tipo de cartão novo, campo novo em cartão e no mural, e tipo errado onde esta
    /// build espera outro.
    private static let hostileBoard = Data(
        #"""
        {"formatVersion":99,
         "items":[{"id":"not-a-uuid","kind":"holograma","title":42,"position":{"x":"aqui"},"novoCampo":{"a":[1,2,{"b":null}]}}],
         "freeTexts":"nada",
         "camadaNova":[1,2,3]}
        """#.utf8)

    private static let viewState = Data("view-state de outra build, que seria posto em quarentena".utf8)

    private func makeRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralFuture-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Caminho relativo → bytes de cada arquivo do pacote (as pastas entram com bytes vazios).
    private func contents(of package: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: package.path) {
            let url = package.appendingPathComponent(path)
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            result[isDirectory.boolValue ? path + "/" : path] = isDirectory.boolValue ? Data() : try Data(contentsOf: url)
        }
        return result
    }

    /// Cria um mural salvo e troca o `board.json` e o `view-state.json` pelos do futuro.
    private func futureBoard(in library: BoardLibrary) async throws -> (route: BoardRoute, id: BoardID, package: URL) {
        let route = try await library.createNamedBoard("Do futuro")
        guard case .saved(let id) = route else { throw CocoaError(.fileReadUnknown) }
        let package = try await library.repository(for: route).packageURL(for: id)
        try Self.hostileBoard.write(to: package.appendingPathComponent("board.json"))
        try Self.viewState.write(to: package.appendingPathComponent("view-state.json"))
        return (route, id, package)
    }

    @Test("Repositório e biblioteca: futureBoardFormat sem tocar em nenhum arquivo, view-state incluído")
    func repositoryReportsFutureFormat() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = BoardLibrary(rootDirectory: root)
        let (route, id, package) = try await futureBoard(in: library)
        let repository = try await library.repository(for: route)
        let before = try contents(of: package)

        await #expect(throws: BoardRepositoryError.futureBoardFormat(99)) { try await repository.load(id) }
        await #expect(throws: BoardRepositoryError.futureBoardFormat(99)) { try await repository.readBoard(id) }
        await #expect(throws: BoardRepositoryError.futureBoardFormat(99)) { try await library.readBoard(route) }

        #expect(try contents(of: package) == before)
        #expect(try Data(contentsOf: package.appendingPathComponent("view-state.json")) == Self.viewState)
    }

    @Test("Pacote portátil: validação e importação recusam como schema futuro, sem criar mural")
    func portablePackageReportsFutureFormat() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = BoardLibrary(rootDirectory: root)
        let (_, _, package) = try await futureBoard(in: library)
        let service = BoardPortablePackageService(availableCapacity: { _ in nil })

        // `validate` percorre a leitura completa do pacote.
        do {
            try await service.validate(package)
            Issue.record("a validação deveria recusar o pacote")
        } catch BoardPortablePackageError.futureBoardSchema(let version) {
            #expect(version == 99)
        }
        // `importPackage` passa primeiro pela triagem (`preflight`) e depois pela leitura da cópia.
        let before = try contents(of: package)
        do {
            _ = try await library.importPackage(from: package)
            Issue.record("a importação deveria recusar o pacote")
        } catch BoardLibraryError.portable(.futureBoardSchema(let version)) {
            #expect(version == 99)
        }
        #expect(try contents(of: package) == before)
    }

    @Test("Versão ilegível ou ausente continua sendo arquivo ilegível")
    func unreadableVersionIsStillCorrupted() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = BoardLibrary(rootDirectory: root)
        let (route, _, package) = try await futureBoard(in: library)
        for body in [#"{"items":[]}"#, #"{"formatVersion":"muito nova","items":[]}"#, "não é JSON"] {
            try Data(body.utf8).write(to: package.appendingPathComponent("board.json"))
            await #expect {
                try await library.readBoard(route)
            } throws: { error in
                guard case BoardRepositoryError.corruptedBoard = error else { return false }
                return true
            }
        }
    }
}
