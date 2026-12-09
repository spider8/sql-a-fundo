import Foundation

public enum ResourceLocator {
    /// A pasta Resources: dentro do .app, ou a do repositório quando o binário roda solto
    /// (testes, `swift run`).
    public static var directory: URL {
        if let bundled = Bundle.main.resourceURL,
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent("guide.json").path) {
            return bundled
        }
        return repositoryResources
    }

    static var repositoryResources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Content
            .deletingLastPathComponent() // SQLCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // raiz
            .appendingPathComponent("Resources")
    }
}
