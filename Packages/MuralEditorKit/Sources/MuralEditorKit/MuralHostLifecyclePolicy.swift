import Foundation

public enum MuralHostLifecyclePolicy {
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
