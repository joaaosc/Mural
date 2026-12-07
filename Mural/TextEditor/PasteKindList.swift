import MuralKit
import SwiftUI

/// A lista "Colar como": uma linha por jeito de colar o texto, com o escolhido em destaque; as que não valem ficam desligadas, com a
/// razão no lugar do resumo.
struct PasteKindList: View {
    let suggestion: PasteKindSuggestion
    let selectedKind: PasteKind
    let boardName: String
    let choose: @MainActor (PasteKind) -> Void

    @Namespace private var selectionPill

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Colar como")
                .font(.headline)
                .padding(.horizontal, 10)
            VStack(spacing: 2) {
                ForEach(suggestion.options, id: \.self) { kind in
                    let reason = suggestion.unavailable[kind]
                    let title = PasteKindWording.title(of: kind)
                    PanelActionRow(
                        symbolName: PasteKindWording.symbol(of: kind),
                        title: title,
                        summary: PasteKindWording.summary(unavailable: reason, board: boardName),
                        isSelected: reason == nil && kind == selectedKind,
                        namespace: selectionPill,
                        help: reason
                            ?? String(
                                localized: "\(title) em \(boardName)",
                                comment: "Dica da opção de colagem; valores: tipo de cartão e nome do mural de destino"),
                        accessibilityLabel: reason.map {
                            String(
                                localized: "\(title), indisponível: \($0)",
                                comment: "Rótulo falado de uma opção de colagem indisponível; valores: tipo de cartão e motivo")
                        }
                            ?? String(
                                localized: "\(title) em \(boardName)",
                                comment: "Rótulo falado da opção de colagem; valores: tipo de cartão e nome do mural de destino"),
                        accessibilityHint: reason == nil
                            ? String(localized: "Escolhe como o texto vira cartão.", comment: "Dica de acessibilidade da opção de colagem")
                            : "",
                        alwaysShowsSummary: reason != nil,
                        action: { choose(kind) }
                    )
                    .disabled(reason != nil)
                    .opacity(reason == nil ? 1 : 0.55)
                    .accessibilityIdentifier("paste-destination-kind-\(identifier(of: kind))")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("paste-destination-kinds")
    }

    private func identifier(of kind: PasteKind) -> String {
        switch kind {
        case .sticky: "sticky"
        case .text: "text"
        case .checklist: "checklist"
        case .links: "links"
        }
    }
}
