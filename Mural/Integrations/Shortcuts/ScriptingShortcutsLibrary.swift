import AppKit
import CoreServices
import ScriptingBridge

/// Lê os atalhos da pessoa pelo "Shortcuts Events", o caminho que a Apple documenta para apps em sandbox (WWDC21 "Meet Shortcuts for
/// macOS"): o direito `scripting-targets` libera só o grupo `com.apple.shortcuts.run` do dicionário do Atalhos, e o macOS pede o
/// consentimento de Automação na primeira vez. O Mural só lê nomes, subtítulos, cores e pastas; nada é rodado por aqui.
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
        // Teto de 5 s para terminar de abrir.
        var waited = 0
        while !target.isFinishedLaunching, waited < 50 {
            try? await Task.sleep(for: .milliseconds(100))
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

    /// Nome, id, subtítulo e cor de todos os atalhos (um evento por propriedade) e a pasta de cada um (um evento por pasta).
    func readShortcuts() throws -> [ShortcutEntry] {
        guard let app = SBApplication(bundleIdentifier: Self.bundleIdentifier) else { throw ShortcutsReadError() }
        // Sem delegate, cada evento que falha vira exceção do Objective-C, que o Swift não captura e derruba o app.
        app.delegate = ScriptingFailureDelegate()
        app.timeout = 600  // em 1/60 s: 10 s por evento
        // Sem o dicionário do alvo, as propriedades não existiriam e `value(forKey:)` lançaria exceção.
        guard app.responds(to: NSSelectorFromString("shortcuts")),
            let list = app.value(forKey: "shortcuts") as? SBElementArray
        else { throw ShortcutsReadError() }
        let ids = try values(list, "id", of: app).map { $0 as? String }
        let names = try values(list, "name", of: app).map { $0 as? String }
        guard ids.count == names.count else { throw ShortcutsReadError() }
        let folders = folderNames(of: app)
        // Subtítulo e cor são enfeite: se falharem, a lista vem sem eles.
        let subtitles = (try? values(list, "subtitle", of: app)) ?? []
        let colors = (try? values(list, "color", of: app)) ?? []
        return ids.indices.compactMap { index in
            guard let id = ids[index], let name = names[index], !name.isEmpty else { return nil }
            let subtitle = subtitles.indices.contains(index) ? (subtitles[index] as? String).flatMap { $0.isEmpty ? nil : $0 } : nil
            let color = colors.indices.contains(index) ? Self.hex(colors[index]) : nil
            return ShortcutEntry(id: id, name: name, subtitle: subtitle, folderName: folders[id], colorHex: color)
        }
    }

    /// id do atalho → nome da pasta. Uma pasta que falha só deixa os atalhos dela em "Sem pasta".
    private func folderNames(of app: SBApplication) -> [String: String] {
        guard app.responds(to: NSSelectorFromString("folders")), let folders = app.value(forKey: "folders") as? SBElementArray,
            let names = try? values(folders, "name", of: app)
        else { return [:] }
        var map: [String: String] = [:]
        for (index, name) in names.enumerated() {
            guard let name = name as? String, !name.isEmpty, let folder = folders.object(at: index) as? SBObject,
                folder.responds(to: NSSelectorFromString("shortcuts")),
                let members = folder.value(forKey: "shortcuts") as? SBElementArray,
                let ids = try? values(members, "id", of: app)
            else { continue }
            for case let id as String in ids { map[id] = name }
        }
        return map
    }

    /// Uma propriedade de todos os elementos. A falha de um evento (negado, tempo esgotado) chega pelo `lastError`, nunca por exceção.
    private func values(_ elements: SBElementArray, _ key: String, of app: SBApplication) throws -> [Any] {
        let result = elements.array(byApplying: NSSelectorFromString(key))
        // `lastError` chega ao Swift como método: sem os parênteses, a comparação seria com a própria função e sempre verdadeira.
        if app.lastError() != nil { throw ShortcutsReadError() }
        return result
    }

    /// Cor `#RRGGBB` no sRGB; o que não for cor vira `nil`.
    nonisolated static func hex(_ value: Any) -> String? {
        guard let color = (value as? NSColor)?.usingColorSpace(.sRGB) else { return nil }
        let channels = [color.redComponent, color.greenComponent, color.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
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
