import Foundation

public enum MuralHostLifecyclePolicy {
    public static func isHostRunning(_ hostURL: URL, among bundleURLs: [URL]) -> Bool {
        let host = hostURL.standardizedFileURL
        return bundleURLs.contains { $0.standardizedFileURL == host }
    }
}
