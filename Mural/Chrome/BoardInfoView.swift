import MuralKit
import SwiftUI

/// O botão "Informações" da barra da janela: abre o popover com o resumo do mural da aba ativa.
struct BoardInfoToolbarButton: View {
    let tabs: MuralTabs
    @State private var isPresented = false

    var body: some View {
        let session = tabs.selected?.session
        Button("Informações do mural", systemImage: "info.circle") { isPresented.toggle() }
            .disabled(session?.model == nil)
            .help("Informações do mural")
            .accessibilityIdentifier("toolbar-info")
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                if let session {
                    BoardInfoView(session: session, tabs: tabs)
                }
            }
            // O popover é do mural da aba: trocar de aba o fecha.
            .onChange(of: tabs.selectedID) { _, _ in isPresented = false }
    }
}

/// O que se sabe do mural: nome, onde está, datas, o que tem dentro, quanto ocupa, tema e zoom.
struct BoardInfoView: View {
    let session: BoardWindowSession
    let tabs: MuralTabs

    @State private var diskSize: Int64?

    var body: some View {
        let summary = session.model.map { BoardSummary.make(from: $0.board) }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).font(.headline)
                Text(location).font(.subheadline).foregroundStyle(.secondary)
            }

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                if let created = session.manifestCreatedAt { dateRow("Criado", created) }
                if let updated = session.manifestUpdatedAt { dateRow("Atualizado", updated) }
                row("Tamanho", diskSize.map { Self.byteCount($0) } ?? "Calculando…")
                row("Tema", themeName)
                row("Zoom", "\(Int((session.zoom.zoom * 100).rounded()))%")
            }
            .font(.callout)

            if let summary {
                Divider()
                contents(of: summary)
            }
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("board-info-popover")
        .task { diskSize = await session.packageDiskSize() }
    }

    // MARK: Conteúdo

    @ViewBuilder
    private func contents(of summary: BoardSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Self.itemsLine(items: summary.contentCount, folders: summary.folderCount))
                .font(.callout.weight(.semibold))
                .accessibilityIdentifier("board-info-total")
            if summary.total == 0 {
                Text("O mural está vazio.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(summary.presentKinds, id: \.self) { kind in
                let style = Self.style(of: kind)
                HStack(spacing: 8) {
                    Image(systemName: style.symbol)
                        .foregroundStyle(style.color)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    Text(style.title)
                    Spacer()
                    Text(summary.count(of: kind), format: .number).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value)
        }
    }

    private func dateRow(_ title: String, _ date: Date) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            VStack(alignment: .leading, spacing: 0) {
                Text(date, format: .relative(presentation: .named))
                Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Textos

    /// Onde o mural está.
    private var location: String {
        Self.location(of: session.cloud, syncRole: tabs.role(for: session.cloud))
    }

    private var themeName: String {
        session.workspace.themePalette.flatMap { ThemePalette(rawValue: $0)?.title } ?? "Padrão"
    }

    static func location(of cloud: BoardCloudInfo?, syncRole: BoardCloudInfo.Database?) -> String {
        guard let cloud, syncRole != nil else { return "Neste Mac" }
        switch cloud.database {
        case .private: return "iCloud (privado)"
        case .shared: return "Compartilhado por \(cloud.ownerDisplayName ?? "outra pessoa")"
        }
    }

    /// "7 itens em 2 pastas", "1 item", "2 itens".
    static func itemsLine(items: Int, folders: Int) -> String {
        let itemsText = items == 1 ? "1 item" : "\(items) itens"
        switch folders {
        case 0: return itemsText
        case 1: return "\(itemsText) em 1 pasta"
        default: return "\(itemsText) em \(folders) pastas"
        }
    }

    static func byteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Símbolo, cor e nome (no plural) de cada tipo de cartão.
    private static func style(of kind: ItemKind) -> (symbol: String, color: Color, title: String) {
        switch kind {
        case .image: ("photo", .blue, "Fotos")
        case .video: ("film", .purple, "Vídeos")
        case .text: ("text.document", .gray, "Notas")
        case .sticky: ("square.text.square", .yellow, "Post-its")
        case .link: ("link", .teal, "Links")
        case .music: ("music.note", .pink, "Músicas")
        case .checklist: ("checklist", .green, "Listas")
        case .reminder: ("bell", .orange, "Lembretes")
        case .pdf: ("richtext.page", .red, "PDFs")
        case .contact: ("person.crop.circle", .indigo, "Contatos")
        case .folder: ("folder", .brown, "Pastas")
        }
    }
}
