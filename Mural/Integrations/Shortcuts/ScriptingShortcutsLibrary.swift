import AppKit
import CoreServices
import OSLog
import ScriptingBridge

/// Lê os atalhos da pessoa pelo "Shortcuts Events", o caminho que a Apple documenta para apps em sandbox (WWDC21 "Meet Shortcuts for
/// macOS"): o direito `scripting-targets` libera só o grupo `com.apple.shortcuts.run` do dicionário do Atalhos, e o macOS pede o
/// consentimento de Automação na primeira vez. O Buvard só lê nomes, subtítulos, cores e pastas; nada é rodado por aqui.
///
/// O `SBApplication` não é `Sendable`: é criado e usado só dentro deste ator, a cada leitura.
actor ScriptingShortcutsLibrary {
    nonisolated static let bundleIdentifier = "com.apple.shortcuts.events"

    /// O alvo precisa estar aberto: fechado, a permissão volta `procNotFound` (-600). Ele não tem janela nem ícone no Dock.
    @MainActor
    func openTargetIfNeeded() async -> Bool {
        let identifier = Self.bundleIdentifier
        if NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains(where: \.isFinishedLaunching) {
            return true
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        guard let target = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration) else { return false }
        // Teto de 12 s para terminar de abrir.
        var waited = 0
        while !target.isFinishedLaunching, waited < 120 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
            waited += 1
        }
        return target.isFinishedLaunching
    }

    /// A permissão para o evento que a leitura manda (`get` da Suíte Core): o curinga poderia cair fora do grupo liberado pelo
    /// `scripting-targets`. `ask` mostra o aviso do macOS quando a pessoa ainda não decidiu.
    func authorization(ask: Bool) async -> ShortcutsAccess {
        guard await openTargetIfNeeded() else { return .unavailable }
        return Self.access(for: await Self.determinePermission(ask: ask))
    }

    nonisolated static func access(for status: OSStatus) -> ShortcutsAccess {
        switch status {
        case OSStatus(noErr): .granted
        case OSStatus(errAEEventWouldRequireUserConsent): .notDetermined
        case OSStatus(errAEEventNotPermitted): .denied
        // `procNotFound` (-600) depois de abrir o alvo, ou qualquer outro erro.
        default: .unavailable
        }
    }

    /// Com `ask`, a chamada espera a pessoa responder ao aviso por tempo indefinido: roda numa fila própria, fora do ator principal e
    /// sem prender uma linha do pool das tarefas.
    private static func determinePermission(ask: Bool) async -> OSStatus {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let target = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier)
                let status = withExtendedLifetime(target) {
                    target.aeDesc.map {
                        AEDeterminePermissionToAutomateTarget($0, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), ask)
                    } ?? OSStatus(procNotFound)
                }
                continuation.resume(returning: status)
            }
        }
    }

    /// Prazo da leitura inteira (todos os eventos somados).
    nonisolated static let readDeadline: TimeInterval = 20

    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Atalhos")

    /// Nome, id, subtítulo e cor de todos os atalhos (um evento por propriedade) e a pasta de cada um (um evento por pasta).
    func readShortcuts() throws -> [ShortcutEntry] {
        let deadline = Date.now.addingTimeInterval(Self.readDeadline)
        guard let app = SBApplication(bundleIdentifier: Self.bundleIdentifier) else { throw ShortcutsReadError() }
        // Sem delegate, cada evento que falha vira exceção do Objective-C, que o Swift não captura e derruba o app.
        app.delegate = ScriptingFailureDelegate()
        app.timeout = 600  // em 1/60 s: 10 s por evento
        // Sem o dicionário do alvo, as propriedades não existiriam e `value(forKey:)` lançaria exceção.
        guard app.responds(to: NSSelectorFromString("shortcuts")),
            let list = app.value(forKey: "shortcuts") as? SBElementArray
        else { throw ShortcutsReadError() }
        let ids = try values(list, "id", of: app, deadline: deadline).map { $0 as? String }
        let names = try values(list, "name", of: app, deadline: deadline).map { $0 as? String }
        guard ids.count == names.count else { throw ShortcutsReadError() }
        // Vazio só vale se o alvo também conta zero: uma resposta vazia com atalhos existentes é falha de leitura.
        if ids.isEmpty {
            let total = list.count
            if app.lastError() != nil || total > 0 { throw ShortcutsReadError() }
        }
        let folders = folderNames(of: app, deadline: deadline)
        // Subtítulo e cor são enfeite: se falharem, a lista vem sem eles.
        let subtitles = (try? values(list, "subtitle", of: app, deadline: deadline)) ?? []
        let colors = (try? values(list, "color", of: app, deadline: deadline)) ?? []
        return Self.entries(ids: ids, names: names, subtitles: subtitles, colors: colors, folders: folders)
    }

    /// Junta as colunas lidas (podem ter tamanhos diferentes: o que falta vira "sem") nos atalhos da folha. Pura, para testar.
    nonisolated static func entries(
        ids: [String?], names: [String?], subtitles: [Any], colors: [Any], folders: [String: String]
    ) -> [ShortcutEntry] {
        ids.indices.compactMap { index in
            guard let id = ids[index], names.indices.contains(index), let name = names[index], !name.isEmpty else { return nil }
            let subtitle = subtitles.indices.contains(index) ? (subtitles[index] as? String).flatMap { $0.isEmpty ? nil : $0 } : nil
            let color = colors.indices.contains(index) ? hex(colors[index]) : nil
            return ShortcutEntry(id: id, name: name, subtitle: subtitle, folderName: folders[id], colorHex: color)
        }
    }

    /// id do atalho → nome da pasta. O dicionário só declara o acessor `id` para pasta, então cada pasta é buscada por id (a posição
    /// não vale). Falha na leitura das pastas deixa os atalhos em "Sem pasta", mas fica registrada.
    private func folderNames(of app: SBApplication, deadline: Date) -> [String: String] {
        guard app.responds(to: NSSelectorFromString("folders")), let folders = app.value(forKey: "folders") as? SBElementArray else {
            Self.logger.error("Pastas: o alvo não expõe o elemento")
            return [:]
        }
        let folderIDs: [Any]
        let folderTitles: [Any]
        do {
            folderIDs = try values(folders, "id", of: app, deadline: deadline)
            folderTitles = try values(folders, "name", of: app, deadline: deadline)
        } catch {
            Self.logger.error("Pastas: falha ao ler ids e nomes (\(String(describing: error), privacy: .private))")
            return [:]
        }
        var map: [String: String] = [:]
        for (index, rawID) in folderIDs.enumerated() {
            guard index < folderTitles.count, let folderID = rawID as? String, let name = folderTitles[index] as? String, !name.isEmpty
            else { continue }
            do {
                try checkpoint(deadline)
                guard let folder = folders.object(withID: folderID) as? SBObject,
                    folder.responds(to: NSSelectorFromString("shortcuts")),
                    let members = folder.value(forKey: "shortcuts") as? SBElementArray
                else { continue }
                for case let id as String in try values(members, "id", of: app, deadline: deadline) { map[id] = name }
            } catch let failure as ShortcutsReadError where failure.timedOut {
                // Um evento que estourou o tempo encerra o laço: não esperar 10 s por pasta.
                Self.logger.error("Pastas: tempo esgotado, as demais ficam sem pasta")
                break
            } catch {
                Self.logger.error("Pasta ignorada: \(String(describing: error), privacy: .private)")
            }
        }
        return map
    }

    /// Cancelamento da tarefa e prazo total, conferidos entre um evento e outro.
    private func checkpoint(_ deadline: Date) throws {
        try Task.checkCancellation()
        if Date.now >= deadline { throw ShortcutsReadError(timedOut: true) }
    }

    /// Uma propriedade de todos os elementos. A falha de um evento (negado, tempo esgotado) chega pelo `lastError`, nunca por exceção.
    private func values(_ elements: SBElementArray, _ key: String, of app: SBApplication, deadline: Date) throws -> [Any] {
        try checkpoint(deadline)
        let result = elements.array(byApplying: NSSelectorFromString(key))
        // `lastError` chega ao Swift como método: sem os parênteses, a comparação seria com a própria função e sempre verdadeira.
        if let error = app.lastError() {
            throw ShortcutsReadError(timedOut: (error as NSError).code == Self.timeoutCode)
        }
        return result
    }

    /// `errAETimeout`.
    private nonisolated static let timeoutCode = -1712

    /// Cor `#RRGGBB` no sRGB; o que não for cor vira `nil`. Aceita `NSColor` e o descritor `typeRGBColor` (3 × UInt16 na ordem nativa).
    nonisolated static func hex(_ value: Any) -> String? {
        let channels: [Int]
        if let color = (value as? NSColor)?.usingColorSpace(.sRGB) {
            channels = [color.redComponent, color.greenComponent, color.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        } else if let descriptor = value as? NSAppleEventDescriptor, descriptor.descriptorType == DescType(typeRGBColor),
            descriptor.data.count == 6
        {
            // O Apple Event Manager entrega os tipos padrão (inclusive `typeRGBColor`) já na ordem de bytes NATIVA do Mac
            // (guia "Universal Binary Programming Guidelines"), então lê-se sem trocar. Reserva: o caminho normal é o `NSColor`.
            channels = descriptor.data.withUnsafeBytes { buffer in
                (0..<3).map {
                    let raw = buffer.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)
                    return Int((Double(raw) / 65535 * 255).rounded())
                }
            }
        } else {
            return nil
        }
        return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
    }
}

extension ScriptingShortcutsLibrary: ShortcutsProviding {
    func authorization() async -> ShortcutsAccess { await authorization(ask: false) }

    func requestAccess() async -> ShortcutsAccess { await authorization(ask: true) }

    /// Sem permissão, mandar o evento faria o macOS mostrar o aviso fora do clique em "Permitir acesso".
    func shortcuts() async throws -> [ShortcutEntry] {
        guard await authorization(ask: false) == .granted else { throw ShortcutsReadError() }
        return try readShortcuts()
    }
}

/// Sem estado; o ScriptingBridge a chama na linha do evento que falhou, por isso fora do ator principal. Devolver `nil` faz a leitura
/// seguir com resultado vazio e o erro no `lastError`.
nonisolated final class ScriptingFailureDelegate: NSObject, SBApplicationDelegate {
    func eventDidFail(_ event: UnsafePointer<AppleEvent>, withError error: any Error) -> Any? { nil }
}
