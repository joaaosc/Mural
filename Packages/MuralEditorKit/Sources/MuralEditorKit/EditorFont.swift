import AppKit

/// O desenho da letra do editor: a do sistema, a serifada (New York) ou a mono. O código fica sempre em mono.
public nonisolated enum EditorFontDesign: String, CaseIterable, Identifiable, Sendable {
    case system
    case serif
    case mono

    public static let storageKey = "editorFontDesign"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system:
            String(localized: "Sistema", bundle: #bundle, comment: "Desenho da letra do editor: a fonte do sistema.")
        case .serif:
            String(localized: "Serifa", bundle: #bundle, comment: "Desenho da letra do editor: com serifa (New York).")
        case .mono:
            String(localized: "Mono", bundle: #bundle, comment: "Desenho da letra do editor: monoespaçada.")
        }
    }
}

/// O tamanho da letra do editor, em pontos, em cinco passos; o padrão é o do texto do macOS.
public nonisolated enum EditorFontSize: Int, CaseIterable, Identifiable, Sendable {
    case small = 12
    case regular = 13
    case medium = 15
    case large = 17
    case extraLarge = 20

    public static let storageKey = "editorFontSize"

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .small: String(localized: "Pequeno", bundle: #bundle, comment: "Tamanho da letra do editor: o menor.")
        case .regular: String(localized: "Padrão", bundle: #bundle, comment: "Tamanho da letra do editor: o padrão do macOS.")
        case .medium: String(localized: "Médio", bundle: #bundle, comment: "Tamanho da letra do editor: acima do padrão.")
        case .large: String(localized: "Grande", bundle: #bundle, comment: "Tamanho da letra do editor: grande.")
        case .extraLarge: String(localized: "Muito grande", bundle: #bundle, comment: "Tamanho da letra do editor: o maior.")
        }
    }

    /// O passo de cima e o de baixo; `nil` nas pontas.
    public var larger: EditorFontSize? { Self.allCases.first { $0.rawValue > rawValue } }
    public var smaller: EditorFontSize? { Self.allCases.last { $0.rawValue < rawValue } }
}

/// Onde a fonte do editor fica guardada: nas preferências do grupo de apps, para o Buvard e o Editor do Buvard usarem a mesma escolha.
/// Nos testes, numa área própria, zerada a cada abertura: uma rodada que troca a fonte não muda a da pessoa nem a da rodada seguinte.
public enum EditorFontPreferences {
    public static let store: UserDefaults = {
        #if DEBUG || MURAL_PROFILING
        let process = ProcessInfo.processInfo
        #if DEBUG
        let isTesting =
            process.arguments.contains("-uiTesting") || process.arguments.contains("-uiTestingKeep")
            || process.environment["XCTestConfigurationFilePath"] != nil
        #else
        let isTesting = process.arguments.contains("-performanceFixture") || process.environment["XCTestConfigurationFilePath"] != nil
        #endif
        guard isTesting else { return AppAppearance.sharedPreferences() }
        let name = "com.joaocosta.Mural.uitests.editor-font"
        UserDefaults.standard.removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name) ?? .standard
        #else
        return AppAppearance.sharedPreferences()
        #endif
    }()
}

/// A fonte escolhida e as que saem dela: a do texto, a do código (mono, do mesmo tamanho) e a dos títulos (a do texto em negrito).
public struct EditorFonts: Equatable {
    public let body: NSFont
    public let code: NSFont
    public let heading: NSFont

    /// - Parameter scale: multiplicador do tamanho (o zoom da letra na nota em edição); 1 devolve as fontes de sempre.
    public init(design: EditorFontDesign, size: EditorFontSize, scale: CGFloat = 1) {
        let points = CGFloat(size.rawValue) * scale
        let system = NSFont.systemFont(ofSize: points)
        switch design {
        case .system:
            body = system
        case .serif:
            body = system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: points) } ?? system
        case .mono:
            body = .monospacedSystemFont(ofSize: points, weight: .regular)
        }
        code = .monospacedSystemFont(ofSize: points, weight: .regular)
        heading = NSFont(descriptor: body.fontDescriptor.withSymbolicTraits(.bold), size: points) ?? .boldSystemFont(ofSize: points)
    }
}
