import AppKit
import MuralKit
import SwiftUI

/// As ações que o mural passa ao cartão, numa caixa que o cartão guarda e renova a cada corpo dele.
///
/// O menu de contexto compara só valores (o cartão, o modelo, o que ele oferece) para o SwiftUI pular o corpo dele quando nada
/// mudou; um fecho novo a cada passada do mural faria o menu inteiro ser refeito em todo cartão. Os itens chamam os fechos por
/// esta caixa, que tem sempre os da última passada: o menu não fica preso a uma versão velha do mural.
@MainActor
final class CardMenuActions {
    var open: () -> Void = {}
    var requestDelete: () -> Void = {}
    var moveToBoard: ((UUID) -> Void)?
    var moveUp: ((UUID) -> Void)?
    var moveIntoFolder: ((UUID, UUID) -> Void)?
    var setColorTag: ((UUID, TagColor?) -> Void)?
    var rename: ((UUID) -> Void)?
    var editCaption: ((UUID) -> Void)?
    var editTags: ((UUID) -> Void)?
    var resize: ((UUID, BoardSize?) -> Void)?
    var toggleMusic: ((UUID) -> Void)?
}

/// Quais ações opcionais o cartão oferece neste lugar (o mural, a prévia de pasta, a pasta aberta).
struct CardMenuOffers: Equatable {
    var rename = false
    var editCaption = false
    var editTags = false
    var resize = false
    var toggleMusic = false
}

/// Os itens do menu de contexto do cartão: Abrir, Renomear, legenda, etiquetas, os do tipo, Mover, Tamanho, Cor e Apagar….
/// Numa view própria, de valores comparáveis: as leituras dela não entram na dependência do cartão, e o corpo só roda de novo
/// quando o cartão, o que ele oferece ou o que ela lê muda.
struct CardContextMenu: View {
    let item: BoardItem
    let model: BoardModel
    let actions: CardMenuActions
    let offers: CardMenuOffers
    let musicPhase: MusicCardPhase

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.linkPreviewCoordinator) private var linkPreviewCoordinator
    @Environment(\.isOwnBoard) private var isOwnBoard
    @Environment(\.boardActions) private var boardActions
    @Environment(\.foldsNoteParagraphs) private var foldsByDefault
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed

    /// Foto e vídeo não "renomeiam": ganham um título, que só aparece no cartão depois que a pessoa o dá.
    static func renameTitle(for item: BoardItem) -> LocalizedStringKey {
        guard item.kind == .image || item.kind == .video else { return "Renomear…" }
        return item.titleSetByUser ? "Editar Título…" : "Adicionar Título…"
    }

    var body: some View {
        Button("Abrir") { actions.open() }
        if offers.rename {
            Button(Self.renameTitle(for: item)) { actions.rename?(item.id) }
        }
        if offers.editCaption {
            Button(item.caption == nil ? "Adicionar legenda…" : "Editar legenda…") { actions.editCaption?(item.id) }
        }
        if offers.editTags {
            Button(item.tags.isEmpty ? "Adicionar etiquetas…" : "Editar etiquetas…") { actions.editTags?(item.id) }
        }
        linkMenu
        fileReferenceMenu
        appLinkMenu
        musicMenu
        notesMenu
        tableMenu
        plotMenu
        foldMenu
        moveMenu
        sizeMenu
        Divider()
        colorMenu
        Divider()
        Button("Apagar…", role: .destructive) { actions.requestDelete() }
    }

    /// Avisa quando o sistema não abriu o link do cartão de app.
    private func reportAppLink(_ outcome: AppLinkOpener.Outcome) {
        if case .failed(let message) = outcome { model.lastError = message }
    }

    /// Só para cartão de app: abrir no app da Apple, copiar o link e, no Atalhos de um mural próprio, rodar.
    @ViewBuilder
    private var appLinkMenu: some View {
        if item.kind == .appLink, let snapshot = item.appLink {
            Button(AppLinkOpener.openingTitle(for: snapshot)) {
                reportAppLink(AppLinkOpener.open(snapshot, ownBoard: isOwnBoard))
            }
            if AppLinkOpener.canRun(snapshot, ownBoard: isOwnBoard) {
                Button("Rodar Atalho") { reportAppLink(AppLinkOpener.run(snapshot, ownBoard: isOwnBoard)) }
            }
            Button("Copiar Link") { PasteboardExporter.copy(item, from: model) }
            if snapshot.app == .maps, snapshot.hasMapLocationReference, remoteContentAllowed {
                // Limpa o cache em RAM do lugar e tenta resolver novamente sem gravar dados do MapKit no cartão.
                Button("Atualizar") {
                    MapPlaceResolutionCache.shared.invalidate(for: snapshot)
                    MapSnapshotCache.shared.forgetFailures()
                    MapResolveRetry.shared.request(itemID: item.id)
                }
            }
            if snapshot.app == .weather, remoteContentAllowed {
                // Tira o aviso de lugar não achado (se houver) e força nova busca da previsão, sem esperar os 60 s da falha.
                Button("Atualizar") {
                    if snapshot.place == nil, !model.isReadOnly { model.updateAppLinkPlace(itemID: item.id, place: nil, subtitle: nil) }
                    MapResolveRetry.shared.request(itemID: item.id)
                    // Sem lugar não há previsão a renovar; `nil` renovaria a de todos os cartões.
                    if let place = snapshot.place { WeatherCenter.shared.refresh(place) }
                }
                if let legal = WeatherCenter.shared.legalURL(for: snapshot.place) {
                    Button("Fontes de dados do tempo…") { NSWorkspace.shared.open(legal) }
                }
            }
        }
    }

    /// Só para link: abrir a página no navegador, copiar o endereço e buscar a prévia de novo.
    @ViewBuilder
    private var linkMenu: some View {
        if let url = item.browserURL {
            Button("Abrir no navegador") { NSWorkspace.shared.open(url) }
            Button("Copiar link") { PasteboardExporter.copy(item, from: model) }
            Button("Atualizar prévia") { linkPreviewCoordinator?.request([item.id], force: true) }
                .disabled(!remoteContentAllowed || linkPreviewCoordinator == nil)
        }
    }

    /// Só para referência a arquivo: mostrar no Finder, abrir e copiar o caminho (cada um precisa do alvo ao alcance).
    @ViewBuilder
    private var fileReferenceMenu: some View {
        if item.kind == .fileReference, let reference = item.fileReference {
            let available = !reference.isMissing && reference.bookmark != nil
            Button("Mostrar no Finder") { FileReferenceOpener.reveal(item, in: model) }
                .disabled(!available)
            Button("Abrir no app padrão") { FileReferenceOpener.open(item, in: model) }
                .disabled(!available)
            if reference.path != nil {
                Button("Copiar caminho") { PasteboardExporter.copy(item, from: model) }
            }
        }
    }

    /// Só para música: tocar ou pausar, abrir no Música e, com endereço, copiar o link do Apple Music.
    @ViewBuilder
    private var musicMenu: some View {
        if item.kind == .music {
            if offers.toggleMusic {
                Button(musicPhase == .playing ? "Pausar" : "Tocar") { actions.toggleMusic?(item.id) }
                    .disabled(!remoteContentAllowed && musicPhase != .playing)
            }
            Button("Abrir no Música") { if let music = item.music { MusicOpener.open(music) } }
        }
        if item.kind == .music, let url = item.music?.url, ExternalURLPolicy.isAppleMusicWebLink(url) {
            Button("Copiar link") { PasteboardExporter.copy(item, from: model) }
        }
    }

    /// Nota, post-it e lista: compartilhar texto formatado ou exportar.
    @ViewBuilder
    private var notesMenu: some View {
        if item.kind == .text || item.kind == .sticky || item.kind == .checklist {
            Button("Compartilhar…") { NotesSharing().share(item, model: model, from: nil) }
            Menu("Exportar") {
                Button("Markdown…") { boardActions?.exportNote(item.id) }
                Button("PDF…") { boardActions?.exportNote(item.id, format: .pdf) }
                Divider()
                Button("Copiar como Markdown") { boardActions?.copyNoteAsMarkdown(item.id) }
            }
            .disabled(item.isBlank)
        }
    }

    /// Só para tabela: trocar entre tabela e gráfico e abrir o editor do gráfico. Sem número nenhum não há o que desenhar.
    @ViewBuilder
    private var tableMenu: some View {
        if let table = item.table, let boardActions {
            let canChart = table.chart != nil || !table.chartValueColumns.isEmpty
            Button(table.showsChart ? "Mostrar como Tabela" : "Mostrar como Gráfico") {
                boardActions.showTable(asChart: !table.showsChart, item.id)
            }
            .disabled(!canChart)
            Button("Editar Gráfico…") { boardActions.editChart(item.id) }
                .disabled(!canChart)
            Button("Copiar Tabela") { PasteboardExporter.copy(item, from: model) }
            Button("Copiar como Markdown") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(table.markdown(), forType: .string)
            }
            Menu("Exportar") {
                Button("CSV…") { boardActions.exportTable(item.id, as: .csv) }
                Button("Imagem do Gráfico…") { boardActions.exportTable(item.id, as: .chartImage) }
                    .disabled(table.chart == nil)
                Divider()
                Button("Copiar Gráfico como Imagem") { boardActions.copyChartImage(item.id) }
                    .disabled(table.chart == nil)
                if NumberKitAccess.isUnlocked {
                    Button("Figura…") { boardActions.exportFigure(item.id) }
                        .disabled(table.chart == nil)
                }
            }
        }
    }

    @ViewBuilder
    private var plotMenu: some View {
        if item.plot != nil, let boardActions {
            Button("Copiar Função") { PasteboardExporter.copy(item, from: model) }
            Button("Copiar Gráfico como Imagem") { boardActions.copyFigure(item.id) }
            if NumberKitAccess.isUnlocked {
                Button("Exportar Figura…") { boardActions.exportFigure(item.id) }
            }
        }
    }

    /// Nota e lista com texto dobrável: ligar ou desligar a dobra só neste cartão, com a marca do que vale agora (a escolha dele
    /// ou o ajuste global).
    @ViewBuilder
    private var foldMenu: some View {
        if NoteFolding.source(of: item) != nil {
            Toggle(
                "StretchText",
                isOn: Binding(
                    get: { boardActions?.foldsParagraphs(for: item.id, byDefault: foldsByDefault) ?? foldsByDefault },
                    set: { boardActions?.setFoldsParagraphs($0, for: item.id) }))
        }
    }

    /// Alternativa ao arrasto: devolver ao mural (ou à pasta de cima) um cartão guardado e levar
    /// qualquer cartão, pasta inclusive, a outra pasta, de qualquer nível.
    @ViewBuilder
    private var moveMenu: some View {
        if let parentID = item.parentID {
            Button("Mover para o mural") {
                withAnimation(reduceMotion ? nil : .smooth) { actions.moveToBoard?(item.id) ?? model.moveToBoard(item.id) }
            }
            if model.item(id: parentID)?.parentID != nil {
                Button("Mover para a pasta de cima") {
                    withAnimation(reduceMotion ? nil : .smooth) { actions.moveUp?(item.id) ?? model.moveUp(item.id) }
                }
            }
        }
        let destinations = model.folderDestinations(for: item.id)
        if !destinations.isEmpty {
            Menu("Mover para a pasta") {
                ForEach(destinations, id: \.id) { destination in
                    Button(destination.title) {
                        withAnimation(reduceMotion ? nil : .smooth) {
                            actions.moveIntoFolder?(item.id, destination.id)
                                ?? model.moveIntoFolder(item.id, folderID: destination.id)
                        }
                    }
                }
            }
        }
    }

    /// Só no cartão solto no mural: os tamanhos predefinidos e a volta ao padrão, a alternativa ao arrasto do canto do cartão.
    @ViewBuilder
    private var sizeMenu: some View {
        if offers.resize, item.kind == .sticky {
            BoardSizeMenu(stickySize: item.size) { size in
                withAnimation(reduceMotion ? nil : .smooth) { actions.resize?(item.id, size) }
            }
        } else if offers.resize, item.kind == .image {
            // As mesmas proporções em que o arrasto do canto encaixa, mantendo o lado maior do tamanho atual. A marca fica na
            // proporção em que a foto está; no tamanho padrão (150 × 190) nenhuma está marcada.
            Menu("Tamanho") {
                Picker("Proporção", selection: proportionBinding) {
                    ForEach(BoardLayout.imageProportions(for: item), id: \.self) { proportion in
                        Text(proportion.menuTitle).tag(Optional(proportion))
                    }
                }
                .pickerStyle(.inline)
                Divider()
                Button("Tamanho padrão") { actions.resize?(item.id, nil) }
                    .disabled(item.size == nil)
            }
        } else if offers.resize, let table = item.table {
            BoardSizeMenu(sizes: BoardLayout.tablePresetSizes, isStandard: item.size == nil) { size in
                withAnimation(reduceMotion ? nil : .smooth) { actions.resize?(item.id, size) }
            }
            if !table.showsChart {
                Button("Ajustar o Cartão à Tabela") {
                    let size = TableCard.fittedSize(title: item.title, table: table)
                    withAnimation(reduceMotion ? nil : .smooth) { actions.resize?(item.id, size) }
                }
            }
        } else if offers.resize, BoardLayout.supportsSizeSteps(item) {
            // Sem alças: o tamanho vem só daqui. Normal é o padrão e não deixa tamanho gravado.
            Picker(
                "Tamanho",
                selection: Binding<CardSizeStep?>(
                    get: { BoardLayout.exactSizeStep(of: item) },
                    set: { step in
                        guard let step else { return }
                        let size = step == .normal ? nil : BoardLayout.size(of: step, for: item)
                        withAnimation(reduceMotion ? nil : .smooth) { actions.resize?(item.id, size) }
                    })
            ) {
                ForEach(CardSizeStep.allCases, id: \.self) { step in
                    Text(step.title).tag(Optional(step))
                }
            }
        } else if offers.resize, let current = BoardLayout.calendarCardSize(of: item) {
            // Os mesmos tamanhos em que o arrasto do canto encaixa; o médio é o padrão.
            Picker(
                "Tamanho",
                selection: Binding(
                    get: { current },
                    set: { size in withAnimation(reduceMotion ? nil : .smooth) { actions.resize?(item.id, size.storedSize) } })
            ) {
                ForEach(CalendarCardSize.allCases, id: \.self) { size in
                    Text(size.title).tag(size)
                }
            }
        }
    }

    /// Fileira de bolinhas como as tags do Finder. Tocar na cor que o cartão já tem tira a cor.
    @ViewBuilder
    private var colorMenu: some View {
        Picker("Cor", selection: colorTagBinding) {
            ForEach(TagColor.allCases) { color in
                Label(color.displayName, systemImage: "circle.fill")
                    .tint(color.color)
                    .tag(Optional(color))
            }
        }
        .pickerStyle(.palette)
        if item.colorTag != nil {
            Button("Remover cor") { setColorTag(nil) }
        }
    }

    /// A proporção da foto no menu "Tamanho": escolher outra aplica o tamanho dela.
    private var proportionBinding: Binding<ImageProportion?> {
        Binding(
            get: { BoardLayout.imageProportion(of: item) },
            set: { newValue in
                guard let newValue, let size = BoardLayout.imageSize(for: item, in: newValue) else { return }
                withAnimation(reduceMotion ? nil : .smooth) { actions.resize?(item.id, size) }
            }
        )
    }

    private var colorTagBinding: Binding<TagColor?> {
        Binding(
            get: { item.colorTag },
            set: { newValue in setColorTag(newValue == item.colorTag ? nil : newValue) }
        )
    }

    private func setColorTag(_ color: TagColor?) {
        withAnimation(reduceMotion ? nil : .smooth) {
            if let setColorTag = actions.setColorTag {
                setColorTag(item.id, color)
            } else {
                _ = model.setColorTag(color, for: item.id)
            }
        }
    }
}

extension CardSizeStep {
    /// O nome do passo no menu "Tamanho".
    var title: LocalizedStringKey {
        switch self {
        case .normal: "Normal"
        case .large: "Grande"
        case .extraLarge: "Extra"
        }
    }
}
