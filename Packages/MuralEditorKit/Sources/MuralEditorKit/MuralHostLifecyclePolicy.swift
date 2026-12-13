import Foundation

public enum MuralHostLifecyclePolicy {
    // A saída pode anteceder a primeira observação do auxiliar. O sinal vale uma abertura da mesma cópia.
    public static func launchMarker(for host: URL) -> URL? {
        let manager = FileManager.default
        guard let group = manager.containerURL(forSecurityApplicationGroupIdentifier: EditorOutbox.groupIdentifier),
            let attributes = try? manager.attributesOfItem(atPath: comparablePath(host)),
            let volume = attributes[.systemNumber] as? NSNumber, let file = attributes[.systemFileNumber] as? NSNumber
        else { return nil }
        return group.appending(path: "EditorLaunch-\(volume)-\(file)")
    }

    public static func recordLaunch(at marker: URL, now: Date = .now) throws {
        try Data(String(now.timeIntervalSince1970).utf8).write(to: marker, options: .atomic)
    }

    public static func consumeLaunch(at marker: URL, now: Date = .now) -> Bool {
        guard let text = try? String(contentsOf: marker, encoding: .utf8) else { return false }
        try? FileManager.default.removeItem(at: marker)
        guard let issued = Double(text) else { return false }
        return (0...30).contains(now.timeIntervalSince1970 - issued)
    }

    public static func isHostRunning(_ hostURL: URL, among bundleURLs: [URL]) -> Bool {
        let host = comparablePath(hostURL)
        return bundleURLs.contains { comparablePath($0) == host }
    }

    /// Atalho (link simbólico), `/private/var` × `/var` e barra final escrevem a mesma cópia de formas
    /// diferentes: resolver antes de comparar evita que o Buvard aberto "não case" e o Editor fique aberto.
    private static func comparablePath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
