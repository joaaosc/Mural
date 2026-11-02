import MuralKit
import MuralSync
import SwiftUI

/// O botão "Informações" da barra da janela: abre o popover com o resumo do mural da aba ativa.
struct BoardInfoToolbarButton: View {
    let tabs: MuralTabs
    @State private var isPresented = false

    var body: some View {
        let session = tabs.selected?.session
        Button("Informações do mural", systemImage: "info.circle") { isPresented.toggle() }
            .disabled(session?.model == nil || !tabs.hasVisibleBoard)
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

    /// O espaço em disco: `nil` enquanto calcula; `.unavailable` se a pasta não pôde ser lida.
    @State private var diskSize: DiskSize = .calculating

    enum DiskSize: Equatable {
        case calculating
        case bytes(Int64)
        case unavailable

        var text: String {
            switch self {
            case .calculating: "Calculando…"
            case .bytes(let bytes): BoardInfoView.byteCount(bytes)
            case .unavailable: "Indisponível"
            }
        }
    }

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
                row("Tamanho", diskSize.text)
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
        // A tarefa é cancelada quando o popover fecha, e a soma da pasta para junto (ver `packageDiskSize`).
        .task {
            let size = await session.packageDiskSize()
            guard !Task.isCancelled else { return }
            diskSize = size.map { .bytes($0) } ?? .unavailable
        }
    }

    // MARK: Conteúdo

    @ViewBuilder
    private func contents(of summary: BoardSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Self.itemsLine(items: summary.contentCount, folders: summary.folderCount, freeTexts: summary.freeTextCount))
                .font(.callout.weight(.semibold))
                .accessibilityIdentifier("board-info-total")
            if summary.total == 0, summary.freeTextCount == 0 {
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
                // Símbolo, nome e número viram uma frase só: "3 fotos".
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.kindLabel(count: summary.count(of: kind), style: style))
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
        // O dono só sabe que o mural é compartilhado pelo convite que o iCloud devolveu (`shareStates`); sem a sincronização
        // ligada não há convite, e o mural aparece como privado ou neste Mac.
        let share = CloudSyncController.current?.shareStates[session.boardID]
        return Self.location(
            of: session.cloud, syncRole: tabs.role(for: session.cloud),
            hasParticipants: share?.participants.isEmpty == false)
    }

    private var themeName: String {
        session.themePalette.flatMap { ThemePalette(rawValue: $0)?.title } ?? "Padrão"
    }

    /// - Parameter hasParticipants: o convite do mural já tem ao menos uma pessoa (aceita ou pendente); só o dono a vê.
    static func location(of cloud: BoardCloudInfo?, syncRole: BoardCloudInfo.Database?, hasParticipants: Bool = false) -> String {
        guard let cloud, syncRole != nil else { return "Neste Mac" }
        switch cloud.database {
        case .private: return hasParticipants ? "Compartilhado por você" : "iCloud (privado)"
        case .shared: return "Compartilhado por \(cloud.ownerDisplayName ?? "outra pessoa")"
        }
    }

    /// "7 itens em 2 pastas", "1 item", "2 itens", "3 textos livres", "2 itens e 1 texto livre".
    /// Um mural só com textos livres não tem "0 itens": a linha fala só dos textos.
    static func itemsLine(items: Int, folders: Int, freeTexts: Int = 0) -> String {
        let freeText = freeTexts == 1 ? "1 texto livre" : "\(freeTexts) textos livres"
        if items == 0, freeTexts > 0 { return freeText }
        let itemsText = items == 1 ? "1 item" : "\(items) itens"
        var line: String
        switch folders {
        case 0: line = itemsText
        case 1: line = "\(itemsText) em 1 pasta"
        default: line = "\(itemsText) em \(folders) pastas"
        }
        if freeTexts > 0 { line += " e \(freeText)" }
        return line
    }

    /// "1 foto", "3 fotos": o que o VoiceOver lê numa linha de tipo.
    static func kindLabel(count: Int, style: (symbol: String, color: Color, title: String, singular: String)) -> String {
        "\(count) \(count == 1 ? style.singular : style.title.lowercased())"
    }

    static func byteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Símbolo, cor e nome (no plural) de cada tipo de cartão; o resumo da barra lateral usa os mesmos.
    static func style(of kind: ItemKind) -> (symbol: String, color: Color, title: String, singular: String) {
        switch kind {
        case .image: ("photo", .blue, "Fotos", "foto")
        case .video: ("film", .purple, "Vídeos", "vídeo")
        case .text: ("text.document", .gray, "Notas", "nota")
        case .sticky: ("square.text.square", .yellow, "Post-its", "post-it")
        case .link: ("link", .teal, "Links", "link")
        case .music: ("music.note", .pink, "Músicas", "música")
        case .checklist: ("checklist", .green, "Listas", "lista")
        case .reminder: ("bell", .orange, "Lembretes", "lembrete")
        case .pdf: ("richtext.page", .red, "PDFs", "PDF")
        case .contact: ("person.crop.circle", .indigo, "Contatos", "contato")
        case .folder: ("folder", .brown, "Pastas", "pasta")
        }
    }
}
