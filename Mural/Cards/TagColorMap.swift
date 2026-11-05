import MuralKit
import SwiftUI

/// O mapa nome → cor das etiquetas, pronto para os cartões desenharem as cápsulas. Vem do ambiente e é refeito uma vez por
/// mudança da organização da biblioteca (`TagColorsProvider`): cada cartão só lê o valor, sem observar o modelo.
/// A chave é `TagName.key`, a mesma da organização, então "Viagem" e "viágem" acham a mesma cor.
struct TagColorMap: Equatable {
    static let empty = TagColorMap(colors: [:])

    private let colors: [String: TagColor]

    private init(colors: [String: TagColor]) {
        self.colors = colors
    }

    init(_ assignments: [TagColorAssignment]) {
        // Duas atribuições para a mesma chave (arquivo editado à mão): vale a primeira, como em `tagColor(for:)`.
        self.init(colors: Dictionary(assignments.map { (TagName.key($0.name), $0.color) }, uniquingKeysWith: { first, _ in first }))
    }

    /// A cor da etiqueta; `nil` sem cor definida (a cápsula fica neutra).
    func color(for name: String) -> TagColor? {
        colors[TagName.key(name)]
    }
}

extension EnvironmentValues {
    @Entry var tagColors = TagColorMap.empty
}

/// Põe o mapa de cores no ambiente. A leitura da organização fica AQUI, no corpo do modificador: quem mexe nas cores refaz só
/// este nível, e não o `RootView` inteiro.
struct TagColorsProvider: ViewModifier {
    let organization: LibraryOrganizationModel?

    func body(content: Content) -> some View {
        content.environment(\.tagColors, TagColorMap(organization?.organization.tagColors ?? []))
    }
}
