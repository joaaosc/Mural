import Foundation
import Testing

@testable import MuralEditorKit

struct MuralHostLifecyclePolicyTests {
    @Test("A abertura pelo hospedeiro é de uso único e expira antes de outra sessão")
    func hostLaunch() throws {
        let marker = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        let now = Date.now
        #expect(!MuralHostLifecyclePolicy.consumeLaunch(at: marker))
        try MuralHostLifecyclePolicy.recordLaunch(at: marker, now: now)
        #expect(MuralHostLifecyclePolicy.consumeLaunch(at: marker, now: now.addingTimeInterval(1)))
        #expect(!MuralHostLifecyclePolicy.consumeLaunch(at: marker))
        for offset in [-1.0, 31] {
            try MuralHostLifecyclePolicy.recordLaunch(at: marker, now: now)
            #expect(!MuralHostLifecyclePolicy.consumeLaunch(at: marker, now: now.addingTimeInterval(offset)))
        }
    }

    @Test("Só a cópia do Buvard que contém o Editor mantém o auxiliar aberto")
    func matchesOnlyTheContainingMuralCopy() {
        let installed = URL(fileURLWithPath: "/Applications/Buvard.app", isDirectory: true)
        let development = URL(fileURLWithPath: "/tmp/Buvard.app", isDirectory: true)

        #expect(MuralHostLifecyclePolicy.isHostRunning(installed, among: [development, installed]))
        #expect(!MuralHostLifecyclePolicy.isHostRunning(installed, among: [development]))
    }

    @Test("O caminho da cópia hospedeira é comparado após normalização lexical")
    func standardizesTheContainingMuralPath() {
        let host = URL(fileURLWithPath: "/Applications/Buvard.app", isDirectory: true)
        let running = URL(fileURLWithPath: "/Applications/temporary/../Buvard.app", isDirectory: true)

        #expect(MuralHostLifecyclePolicy.isHostRunning(host, among: [running]))
    }

    @Test("Um link simbólico no caminho da cópia hospedeira continua sendo a mesma cópia")
    func resolvesSymbolicLinks() throws {
        try withSymlinkedCopy { viaLink, resolved, _ in
            #expect(MuralHostLifecyclePolicy.isHostRunning(viaLink, among: [resolved]))
            #expect(MuralHostLifecyclePolicy.isHostRunning(resolved, among: [viaLink]))
        }
    }

    @Test("O caminho com ou sem barra final é a mesma cópia hospedeira")
    func ignoresTrailingSlash() throws {
        try withSymlinkedCopy { _, resolved, _ in
            let asDirectory = URL(fileURLWithPath: resolved.path, isDirectory: true)
            let asFile = URL(fileURLWithPath: resolved.path, isDirectory: false)

            #expect(MuralHostLifecyclePolicy.isHostRunning(asDirectory, among: [asFile]))
            #expect(MuralHostLifecyclePolicy.isHostRunning(asFile, among: [asDirectory]))
        }
    }

    @Test("Outra cópia em outro caminho continua não valendo, mesmo com atalhos no meio")
    func otherCopyStillDoesNotMatch() throws {
        try withSymlinkedCopy { viaLink, _, other in
            #expect(!MuralHostLifecyclePolicy.isHostRunning(viaLink, among: [other]))
            #expect(!MuralHostLifecyclePolicy.isHostRunning(viaLink, among: []))
        }
    }

    /// Pasta temporária real com `real/Buvard.app`, `outra/Buvard.app` e um link simbólico `atalho` para `real`.
    /// O sistema entrega o caminho do app aberto já resolvido; o Editor pode ter o caminho pelo atalho.
    private func withSymlinkedCopy(
        _ body: (_ viaLink: URL, _ resolved: URL, _ other: URL) throws -> Void
    ) throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("buvard-host-\(UUID().uuidString)", isDirectory: true)
        let real = root.appendingPathComponent("real", isDirectory: true)
        let copy = real.appendingPathComponent("Buvard.app", isDirectory: true)
        let otherCopy = root.appendingPathComponent("outra/Buvard.app", isDirectory: true)
        try fileManager.createDirectory(at: copy, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: otherCopy, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("atalho", isDirectory: true)
        try fileManager.createSymbolicLink(at: link, withDestinationURL: real)
        defer { try? fileManager.removeItem(at: root) }

        try body(
            link.appendingPathComponent("Buvard.app", isDirectory: true),
            copy.resolvingSymlinksInPath(),
            otherCopy)
    }
}
