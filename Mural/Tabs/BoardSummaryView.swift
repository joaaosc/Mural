import MuralKit
import SwiftUI

/// O resumo de um mural dentro da linha expandida da barra lateral: uma pílula por tipo de cartão presente (símbolo e número,
/// com as cores e os símbolos da janela de informações) e, embaixo, as pastas de cartões de dentro com a contagem de cada uma.
struct BoardSummaryView: View {
    let summary: BoardSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let kinds = summary.presentKinds.filter { $0 != .folder }
            if kinds.isEmpty, summary.folders.isEmpty {
                // Sem cartões, ainda pode haver textos livres soltos no mural.
                let freeTexts = summary.freeTextCount
                Text(
                    freeTexts > 0
                        ? BoardInfoView.itemsLine(items: 0, folders: 0, freeTexts: freeTexts)
                        : (summary.diagramCount > 0
                            ? BoardInfoView.diagramsLine(summary.diagramCount)
                            : String(localized: "Mural vazio", comment: "Resumo de um mural sem conteúdo"))
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if !kinds.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 46), spacing: 4, alignment: .leading)], alignment: .leading, spacing: 4
                ) {
                    ForEach(kinds, id: \.self) { kind in
                        pill(kind)
                    }
                }
            }
            ForEach(summary.folders) { folder in
                let title =
                    folder.name.isEmpty
                    ? String(localized: "Pasta", comment: "Nome exibido para uma pasta de cartões sem nome")
                    : folder.name
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(folder.color?.color ?? BoardInfoView.style(of: .folder).color)
                        .accessibilityHidden(true)
                    Text(title)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(folder.itemCount, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue(
                    String(localized: "\(folder.itemCount) itens", comment: "Contagem acessível de itens dentro da pasta"))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Resumo do mural")
    }

    private func pill(_ kind: ItemKind) -> some View {
        let style = BoardInfoView.style(of: kind)
        let count = summary.count(of: kind)
        return HStack(spacing: 3) {
            Image(systemName: style.symbol)
                .foregroundStyle(style.color)
            Text(count, format: .number)
                .monospacedDigit()
        }
        .font(.caption)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(style.color.opacity(0.14), in: .capsule)
        .help(style.title)
        // Símbolo e número viram uma frase só, a mesma da janela de informações: "8 notas". Vai no rótulo, e não no valor: no
        // macOS, um elemento que não é controle não publica valor de acessibilidade, e o VoiceOver leria só "Notas".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BoardInfoView.kindLabel(count: count, kind: kind))
        .accessibilityIdentifier("sidebar-summary-\(kind.rawValue)")
    }
}

/// Os resumos dos murais fechados, para a linha expandida não reler o `board.json` a cada vez que aparece. Vale enquanto a
/// revisão do conteúdo for a mesma da listagem: um mural editado tem revisão nova e é lido de novo.
@MainActor
final class BoardSummaryCache {
    private var stored: [BoardID: (revision: Int, summary: BoardSummary)] = [:]

    /// O resumo do mural: do modelo vivo se ele está aberto numa aba (pode ter mudanças ainda não gravadas), do cache se a
    /// revisão confere, senão lido do disco sem abrir sessão.
    /// - Returns: `nil` se o mural não pôde ser lido.
    func summary(for entry: BoardLibraryEntry, tabs: MuralTabs) async -> BoardSummary? {
        let id = entry.manifest.id
        if let board = tabs.tab(for: id)?.session.model?.board {
            return BoardSummary.make(from: board)
        }
        let revision = entry.manifest.contentRevision
        if let cached = stored[id], cached.revision == revision { return cached.summary }
        guard let board = try? await tabs.registry.library.readBoard(entry.route) else { return nil }
        let summary = BoardSummary.make(from: board)
        stored[id] = (revision, summary)
        return summary
    }
}
