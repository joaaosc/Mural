import MuralKit
import SwiftUI

#if DEBUG
import MuralSync
#endif

/// O que se sabe do mural: nome, onde está, datas, o que tem dentro, quanto ocupa, tema e zoom.
struct BoardInfoView: View {
    let session: BoardWindowSession
    let tabs: MuralTabs

    @Environment(RemoteContentConsent.self) private var consent: RemoteContentConsent?

    /// O espaço em disco: `nil` enquanto calcula; `.unavailable` se a pasta não pôde ser lida.
    @State private var diskSize: DiskSize = .calculating

    enum DiskSize: Equatable {
        case calculating
        case bytes(Int64)
        case unavailable

        var text: String {
            switch self {
            case .calculating: String(localized: "Calculando…", comment: "Estado de leitura do tamanho do mural")
            case .bytes(let bytes): BoardInfoView.byteCount(bytes)
            case .unavailable: String(localized: "Indisponível", comment: "Tamanho do mural indisponível")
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
                if let created = session.manifestCreatedAt {
                    dateRow(String(localized: "Criado", comment: "Campo da data de criação do mural"), created)
                }
                if let updated = session.manifestUpdatedAt {
                    dateRow(String(localized: "Atualizado", comment: "Campo da data de atualização do mural"), updated)
                }
                row(String(localized: "Tamanho", comment: "Campo do tamanho ocupado pelo mural"), diskSize.text)
                row(String(localized: "Tema", comment: "Campo do tema de cor do mural"), themeName)
                row(
                    String(localized: "Zoom", comment: "Campo do nível de zoom do mural"),
                    ZoomToolbarMenu.percentText(Int((session.zoom.zoom * 100).rounded())))
            }
            .font(.callout)

            if let summary {
                Divider()
                contents(of: summary)
            }

            if let count = session.model?.unreadableDiagramCount, count > 0 {
                Divider()
                UnreadableDiagramsNotice(count: count, onDiscard: session.discardUnreadableDiagrams)
            }

            if let consent, consent.canBlock(session.boardID) {
                Divider()
                if consent.temporaryBlocks.contains(session.boardID) {
                    Text("O bloqueio só vale até fechar o Buvard. Tente bloquear de novo para salvar a alteração.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Bloquear conteúdo da web") { consent.block(session.boardID) }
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
            if summary.diagramCount > 0 {
                Text(Self.diagramsLine(summary.diagramCount)).font(.callout).foregroundStyle(.secondary)
            }
            if summary.total == 0, summary.freeTextCount == 0, summary.diagramCount == 0 {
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
                .accessibilityLabel(Self.kindLabel(count: summary.count(of: kind), kind: kind))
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
        #if DEBUG
        // O dono só sabe que o mural é compartilhado pelo convite que o iCloud devolveu (`shareStates`); sem a sincronização
        // ligada não há convite, e o mural aparece como privado ou neste Mac.
        let share = CloudSyncController.current?.shareStates[session.boardID]
        return Self.location(
            of: session.cloud, syncRole: tabs.role(for: session.cloud),
            hasParticipants: share?.participants.isEmpty == false)
        #else
        String(localized: "Neste Mac", comment: "Local de armazenamento do mural")
        #endif
    }

    private var themeName: String {
        session.themePalette.flatMap { ThemePalette(rawValue: $0)?.title }
            ?? String(localized: "Padrão", comment: "Tema padrão do mural")
    }

    /// - Parameter hasParticipants: o convite do mural já tem ao menos uma pessoa (aceita ou pendente); só o dono a vê.
    static func location(of cloud: BoardCloudInfo?, syncRole: BoardCloudInfo.Database?, hasParticipants: Bool = false) -> String {
        guard let cloud, syncRole != nil else { return String(localized: "Neste Mac", comment: "Local de armazenamento do mural") }
        switch cloud.database {
        case .private:
            return hasParticipants
                ? String(localized: "Compartilhado por você", comment: "Mural privado compartilhado pelo próprio dono")
                : String(localized: "iCloud (privado)", comment: "Local e tipo de armazenamento do mural")
        case .shared:
            if let owner = cloud.ownerDisplayName {
                return String(
                    localized: "Compartilhado por \(owner)", comment: "Local do mural compartilhado; owner é o nome de uma pessoa")
            }
            return String(localized: "Compartilhado por outra pessoa", comment: "Local do mural compartilhado sem nome do dono")
        }
    }

    /// "7 itens em 2 pastas", "1 item", "2 itens", "3 textos livres", "2 itens e 1 texto livre".
    /// Um mural só com textos livres não tem "0 itens": a linha fala só dos textos.
    static func diagramsLine(_ count: Int) -> String {
        String(localized: "\(count) diagramas", comment: "Resumo do mural; singular: 1 diagrama; plural: N diagramas")
    }

    static func itemsLine(items: Int, folders: Int, freeTexts: Int = 0) -> String {
        if freeTexts > 0, items == 0 {
            return String(
                localized: "\(freeTexts) textos livres",
                comment: "Resumo de textos livres no mural; quantidade: one 1 texto livre, other N textos livres")
        }
        if freeTexts <= 0, folders == 0 {
            return String(localized: "\(items) itens", comment: "Resumo de cartões; quantidade: one 1 item, other N itens")
        }
        if freeTexts <= 0 {
            return String(
                localized: "\(items) itens em \(folders) pastas",
                comment: "Resumo de cartões em pastas; item e pasta usam one no singular e other no plural")
        }
        if folders == 0 {
            return String(
                localized: "\(items) itens e \(freeTexts) textos livres",
                comment: "Resumo de cartões e textos livres; item e texto usam one no singular e other no plural")
        }
        return String(
            localized: "\(items) itens em \(folders) pastas e \(freeTexts) textos livres",
            comment: "Resumo de cartões em pastas e textos livres; item, pasta e texto usam one no singular e other no plural")
    }

    /// "1 foto", "3 fotos": o que o VoiceOver lê numa linha de tipo.
    static func kindLabel(count: Int, kind: ItemKind) -> String {
        switch kind {
        case .image: String(localized: "\(count) fotos", comment: "Rótulo acessível de fotos; singular: 1 foto; plural: N fotos")
        case .video: String(localized: "\(count) vídeos", comment: "Rótulo acessível de vídeos; singular: 1 vídeo; plural: N vídeos")
        case .audio: String(localized: "\(count) áudios", comment: "Rótulo acessível de áudios; singular: 1 áudio; plural: N áudios")
        case .text: String(localized: "\(count) notas", comment: "Rótulo acessível de notas; singular: 1 nota; plural: N notas")
        case .sticky:
            String(
                localized: "\(count) notas adesivas",
                comment: "Rótulo acessível de notas adesivas; singular: 1 nota adesiva; plural: N notas adesivas")
        case .link: String(localized: "\(count) links", comment: "Rótulo acessível de links; singular: 1 link; plural: N links")
        case .music: String(localized: "\(count) músicas", comment: "Rótulo acessível de músicas; singular: 1 música; plural: N músicas")
        case .checklist: String(localized: "\(count) listas", comment: "Rótulo acessível de listas; singular: 1 lista; plural: N listas")
        case .reminder:
            String(localized: "\(count) lembretes", comment: "Rótulo acessível de lembretes; singular: 1 lembrete; plural: N lembretes")
        case .pdf: String(localized: "\(count) PDFs", comment: "Rótulo acessível de PDFs; singular: 1 PDF; plural: N PDFs")
        case .book: String(localized: "\(count) livros", comment: "Rótulo acessível de livros; singular: 1 livro; plural: N livros")
        case .contact:
            String(localized: "\(count) contatos", comment: "Rótulo acessível de contatos; singular: 1 contato; plural: N contatos")
        case .fileReference:
            String(
                localized: "\(count) referências a arquivo",
                comment: "Rótulo acessível de referências a arquivo; one: 1 referência a arquivo; other: N referências a arquivo")
        case .appLink:
            String(
                localized: "\(count) cartões de app",
                comment: "Rótulo acessível de cartões de app; one: 1 cartão de app; other: N cartões de app")
        case .table: String(localized: "\(count) tabelas", comment: "Rótulo acessível de tabelas; singular: 1 tabela; plural: N tabelas")
        case .plot: String(localized: "\(count) funções", comment: "Contagem de cartões de função; o valor é a quantidade")
        case .folder: String(localized: "\(count) pastas", comment: "Rótulo acessível de pastas; singular: 1 pasta; plural: N pastas")
        }
    }

    static func byteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Símbolo, cor e nome (no plural) de cada tipo de cartão; o resumo da barra lateral usa os mesmos.
    static func style(of kind: ItemKind) -> (symbol: String, color: Color, title: String) {
        switch kind {
        case .image: ("photo", .blue, String(localized: "Fotos", comment: "Tipo de cartão"))
        case .video: ("film", .purple, String(localized: "Vídeos", comment: "Tipo de cartão"))
        case .audio: ("waveform", .purple, String(localized: "Áudios", comment: "Tipo de cartão"))
        case .text: ("text.document", .gray, String(localized: "Notas", comment: "Tipo de cartão"))
        case .sticky: ("square.text.square", .yellow, String(localized: "Notas adesivas", comment: "Tipo de cartão"))
        case .link: ("link", .teal, String(localized: "Links", comment: "Tipo de cartão"))
        case .music: ("music.note", .pink, String(localized: "Músicas", comment: "Tipo de cartão"))
        case .checklist: ("checklist", .green, String(localized: "Listas", comment: "Tipo de cartão"))
        case .reminder: ("bell", .orange, String(localized: "Lembretes", comment: "Tipo de cartão"))
        case .pdf: ("richtext.page", .red, String(localized: "PDFs", comment: "Tipo de cartão"))
        case .book: ("richtext.page", .red, String(localized: "Livros", comment: "Tipo de cartão"))
        case .contact: ("person.crop.circle", .indigo, String(localized: "Contatos", comment: "Tipo de cartão"))
        case .fileReference: ("document", .gray, String(localized: "Referências a arquivo", comment: "Tipo de cartão"))
        case .appLink: ("app", .blue, String(localized: "Cartões de app", comment: "Tipo de cartão"))
        case .table: ("tablecells", .mint, String(localized: "Tabelas", comment: "Tipo de cartão"))
        case .plot: ("function", .cyan, String(localized: "Funções", comment: "Tipo de cartão, no plural: gráficos de funções digitadas"))
        case .folder: ("folder", .brown, String(localized: "Pastas", comment: "Tipo de cartão"))
        }
    }
}
