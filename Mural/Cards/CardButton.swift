import AppKit
import MuralKit
import SwiftUI

/// Cartão clicável do mural, da prévia de pasta e de dentro da pasta: abre o item,
/// participa da transição de "crescer do cartão" e oferece Abrir, Mover, Cor e Apagar… no menu de
/// contexto, com confirmação antes de apagar. Com o seletor de ⌘ aberto, o clique marca.
/// A cor escolhida vai no valor de acessibilidade, já que o visual (papel tingido ou bolinha) não é lido.
struct CardButton: View {
    let item: BoardItem
    let model: BoardModel
    let hero: CardHero
    /// Fora da região pré-carregada, mantém o botão e suas ações acessíveis sem construir a prévia visual.
    var rendersContent = true
    var onOpen: () -> Void
    var onDelete: ((UUID) -> Void)? = nil
    var onMoveToBoard: ((UUID) -> Void)? = nil
    var onMoveIntoFolder: ((UUID, UUID) -> Void)? = nil
    var onSetColorTag: ((UUID, TagColor?) -> Void)? = nil
    /// Move o cartão por um deslocamento em pontos do mural, a alternativa ao arrasto para VoiceOver; `nil` onde o cartão não se move.
    var onNudge: ((UUID, CGSize) -> Void)? = nil
    var onMoveUp: ((UUID) -> Void)? = nil
    /// Pede o nome novo do cartão; `nil` esconde a ação (por exemplo, na prévia de pasta).
    var onRename: ((UUID) -> Void)? = nil
    /// Abre a edição da legenda persistente; `nil` esconde a ação na prévia de pasta.
    var onEditCaption: ((UUID) -> Void)? = nil
    /// "Adicionar/Editar etiquetas…" no menu do cartão.
    var onEditTags: ((UUID) -> Void)? = nil
    /// Muda o tamanho de um post-it solto no mural (`nil` volta ao padrão); `nil` esconde o submenu "Tamanho". Pastas e prévias
    /// de pasta não passam: o post-it guardado numa pasta não muda de tamanho.
    var onResize: ((UUID, BoardSize?) -> Void)? = nil
    /// Tamanho já calculado pelo canvas, quando disponível. Evita repetir o cálculo
    /// de `BoardLayout.size(of:)` só para marcar o preset padrão do submenu.
    var isStandardSize: Bool? = nil
    /// Marca ou reabre o lembrete; `nil` onde a bolinha não é clicável (a prévia de pasta).
    var onToggleReminder: ((UUID) -> Void)? = nil
    /// Toca ou pausa a música; `nil` onde o botão não aparece (a prévia de pasta).
    var onToggleMusic: ((UUID) -> Void)? = nil
    var musicPhase: MusicCardPhase = .idle
    /// `nil` onde não há seletor (a prévia de pasta que aparece ao passar o ponteiro).
    var selection: CardSelection? = nil

    @State private var isConfirmingDelete = false
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var videoPreview = VideoPreviewPhase.idle
    @State private var isMediaMissing = false
    @State private var audioDuration: TimeInterval?
    @Environment(\.linkPreviewCoordinator) private var linkPreviewCoordinator
    @Environment(\.isOwnBoard) private var isOwnBoard
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed

    private var isSelected: Bool { selection?.selected.contains(item.id) ?? false }

    /// A prévia do vídeo ao passar o ponteiro só vale onde há seletor (mural e pasta aberta, não a prévia de pasta),
    /// com ele fechado, e some com Reduzir Movimento.
    private var allowsHoverVideo: Bool { selection != nil && selection?.isActive != true && !reduceMotion }

    var body: some View {
        HeroSlot(id: item.id, context: hero) {
            cardSurface
        }
    }

    /// Mantém o `ConfirmationDialog` fora da árvore enquanto nenhum cartão está pedindo confirmação.
    /// Cada cartão continua anexando o diálogo no instante em que `isConfirmingDelete` muda para `true`.
    @ViewBuilder
    private var cardSurface: some View {
        let selected = isSelected
        let selectionActive = selection?.isActive == true
        let detail = accessibilityDetail
        let card = Button(action: activate) {
            ZStack(alignment: .bottomLeading) {
                if rendersContent {
                    CardView(item: item, model: model)
                        .environment(\.hoverVideoPreviewEnabled, allowsHoverVideo)
                        .environment(\.cardIsHovered, isHovering)
                    // A legenda e as etiquetas dividem o canto de baixo: as etiquetas ficam acima da legenda.
                    VStack(alignment: .leading, spacing: 0) {
                        CardTagsRow(tags: item.tags)
                        CardCaptionView(caption: item.caption)
                    }
                } else {
                    Color.clear
                }
            }
            // A forma do cartão, para as formas de dentro (`ConcentricRectangle`) acompanharem o raio dele.
            .containerShape(Theme.shape(for: item.kind))
            .overlay { CardFocusRing(kind: item.kind) }
            .onPreferenceChange(VideoPreviewPhaseKey.self) { videoPreview = $0 }
            .onPreferenceChange(CardTargetMissingKey.self) { isMediaMissing = $0 }
            .onPreferenceChange(CardAudioDurationKey.self) { audioDuration = $0 }
        }
        .buttonStyle(.plain)
        // Só no botão do cartão: aplicado depois das sobreposições, o rótulo cobriria também o da bolinha.
        .accessibilityLabel(CardAccessibilityValue.label(for: item))
        .accessibilityValue(detail, isEnabled: !detail.isEmpty)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .nudgeActions(onNudge.map { onNudge in { delta in onNudge(item.id, delta) } })
        // O evento do Calendário muda de tamanho só entre os prontos: o arrasto do canto tem aqui a alternativa sem ponteiro.
        .accessibilityActions {
            if let onResize, let current = BoardLayout.calendarCardSize(of: item) {
                ForEach(CalendarCardSize.allCases.filter { $0 != current }, id: \.self) { size in
                    Button(size.accessibilityActionTitle) {
                        onResize(item.id, size.storedSize)
                        AccessibilityNotification.Announcement(size.announcement).post()
                    }
                }
            }
        }
        .overlay {
            if selected {
                // `strokeBorder` desenha para dentro: a borda de fora do anel é a do cartão, no raio dele (distância zero).
                Theme.shape(for: item.kind)
                    .strokeBorder(.tint, lineWidth: 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            if selectionActive {
                SelectionBadge(isSelected: selected)
                    .offset(x: -SelectionBadge.outset, y: -SelectionBadge.outset)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottom) { missingStrip }
        .overlay(alignment: .topLeading) { reminderToggle }
        .overlay(alignment: .topLeading) { musicToggle }
        .overlay(alignment: .trailing) { audioToggle }
        .overlay(alignment: .bottomTrailing) { shortcutRun }
        .overlay(alignment: .bottomLeading) { contactActions }
        .onHover { if item.kind == .music || item.isBookCard { isHovering = $0 } }
        .contextMenu {
            DeferredMenu {
                Button("Abrir", action: onOpen)
                if let onRename {
                    Button("Renomear…") { onRename(item.id) }
                }
                if let onEditCaption {
                    Button(item.caption == nil ? "Adicionar legenda…" : "Editar legenda…") {
                        onEditCaption(item.id)
                    }
                }
                if let onEditTags {
                    Button(item.tags.isEmpty ? "Adicionar etiquetas…" : "Editar etiquetas…") {
                        onEditTags(item.id)
                    }
                }
                linkMenu
                fileReferenceMenu
                appLinkMenu
                musicMenu
                notesMenu
                moveMenu
                sizeMenu
                Divider()
                colorMenu
                Divider()
                Button("Apagar…", role: .destructive) { isConfirmingDelete = true }
            }
        }

        if isConfirmingDelete {
            card.confirmationDialog("Apagar “\(item.title)”?", isPresented: $isConfirmingDelete) {
                Button("Apagar", role: .destructive) {
                    withAnimation(reduceMotion ? nil : .smooth) { onDelete?(item.id) ?? model.delete(item.id) }
                }
            } message: {
                Text(ItemKind.deleteWarning(for: item, childCount: model.descendantCount(of: item.id)))
            }
        } else {
            card
        }
    }

    /// Botão sobre a bolinha do lembrete, fora do botão do cartão (botão dentro de botão não recebe o clique).
    /// Com o seletor de ⌘ aberto some, e o clique marca o cartão.
    @ViewBuilder
    private var reminderToggle: some View {
        if item.kind == .reminder, let reminder = item.reminder, !reminder.isDetached, let onToggleReminder, selection?.isActive != true {
            ReminderToggleButton(itemID: item.id, isCompleted: reminder.isCompleted, action: onToggleReminder)
        }
    }

    /// Tocar/pausar sobre o canto do cartão de música: aparece com o ponteiro em cima ou enquanto toca.
    @ViewBuilder
    private var musicToggle: some View {
        if item.kind == .music, let onToggleMusic, selection?.isActive != true, isHovering || musicPhase != .idle {
            MusicToggleButton(itemID: item.id, phase: musicPhase, action: onToggleMusic)
        }
    }

    /// Tocar/pausar do cartão de áudio, sempre visível à direita; some com o seletor de ⌘ aberto, na prévia de pasta (sem
    /// seletor), fora da região desenhada e com o arquivo ausente.
    @ViewBuilder
    private var audioToggle: some View {
        if item.kind == .audio, rendersContent, !isMediaMissing, selection != nil, selection?.isActive != true,
            let url = model.fileURL(for: item)
        {
            AudioToggleButton(itemID: item.id, url: url, model: model)
        }
    }

    /// Faixa de aviso com o botão de apagar para o cartão sem alvo; some com o seletor aberto e na prévia de pasta.
    @ViewBuilder
    private var missingStrip: some View {
        if let message = missingMessage,
            MissingTargetStrip.isShown(message: message, hasSelector: selection != nil, selectorIsActive: selection?.isActive == true)
        {
            MissingTargetStrip(message: message) { isConfirmingDelete = true }
        }
    }

    /// "Rodar" sobre o canto do cartão do Atalhos: só num mural próprio e para um atalho `shortcuts://`. Fora do botão do cartão
    /// (botão dentro de botão não recebe o clique).
    @ViewBuilder
    private var shortcutRun: some View {
        if item.kind == .appLink, let snapshot = item.appLink, selection?.isActive != true,
            AppLinkOpener.canRun(snapshot, ownBoard: isOwnBoard)
        {
            ShortcutRunButton(title: item.title) { reportAppLink(AppLinkOpener.run(snapshot, ownBoard: isOwnBoard)) }
        }
    }

    /// Ligar, mensagem e e-mail no pé do cartão de contato: fora do botão do cartão (botão dentro de botão não recebe o clique),
    /// só onde o cartão é desenhado e com o seletor de ⌘ fechado.
    @ViewBuilder
    private var contactActions: some View {
        if item.kind == .contact, rendersContent, let contact = item.contact, selection?.isActive != true {
            ContactCardActions(contact: contact) { model.lastError = $0 }
        }
    }

    /// Avisa quando o sistema não abriu o link do cartão de app.
    private func reportAppLink(_ outcome: AppLinkOpener.Outcome) {
        if case .failed(let message) = outcome { model.lastError = message }
    }

    /// Só para cartão de app: abrir no app da Apple, copiar o link e, no Atalhos de um mural próprio, rodar.
    @ViewBuilder
    private var appLinkMenu: some View {
        if item.kind == .appLink, let snapshot = item.appLink {
            Button("Abrir no \(AppleAppCatalog.shared.displayName(for: AppleApp(snapshot.app)))") {
                reportAppLink(AppLinkOpener.open(snapshot, ownBoard: isOwnBoard))
            }
            if AppLinkOpener.canRun(snapshot, ownBoard: isOwnBoard) {
                Button("Rodar Atalho") { reportAppLink(AppLinkOpener.run(snapshot, ownBoard: isOwnBoard)) }
            }
            Button("Copiar Link") { PasteboardExporter.copy(item, from: model) }
            if snapshot.app == .maps, snapshot.place == nil, !model.isReadOnly, remoteContentAllowed {
                // Limpa o aviso gravado e a espera entre tentativas: o cartão localiza de novo. Sem entrada de desfazer de
                // propósito: só apaga um aviso local, e o lugar achado depois não é uma ação da pessoa.
                Button("Atualizar") {
                    model.updateAppLinkPlace(itemID: item.id, place: nil, subtitle: nil)
                    MapResolveRetry.shared.request(itemID: item.id)
                }
            }
            if snapshot.app == .weather, remoteContentAllowed {
                // Tira o aviso de lugar não achado (se houver) e força nova busca da previsão, sem esperar os 60 s da falha.
                Button("Atualizar") {
                    if snapshot.place == nil, !model.isReadOnly { model.updateAppLinkPlace(itemID: item.id, place: nil, subtitle: nil) }
                    MapResolveRetry.shared.request(itemID: item.id)
                    WeatherCenter.shared.refresh(snapshot.place)
                }
                if let legal = WeatherCenter.shared.attribution?.legalURL, legal.scheme?.lowercased() == "https" {
                    Button("Fontes de dados do tempo…") { NSWorkspace.shared.open(legal) }
                }
            }
        }
    }

    /// Legenda, detalhes do tipo (site, contagem, prazo, artista) e cor, separados por vírgula; vazio sem nenhum deles.
    private var accessibilityDetail: String {
        CardAccessibilityValue.text(
            for: item, childCount: item.kind == .folder ? model.children(of: item.id).count : 0, videoPreview: videoPreview,
            audioDuration: audioDuration, isTargetMissing: isMediaMissing,
            weather: weatherForecast, weatherStatus: weatherStatus)
    }

    private var weatherForecast: WeatherCardData? {
        item.appLink?.app == .weather ? item.appLink?.place.flatMap { WeatherCenter.shared.cached(for: $0) } : nil
    }

    private var weatherStatus: WeatherStatus {
        let place = item.appLink?.place
        return WeatherFormat.status(
            place: place, subtitle: item.appLink?.subtitle, remoteAllowed: remoteContentAllowed,
            failed: place.map { WeatherCenter.shared.failed(for: $0) } ?? false)
    }

    /// Com o seletor aberto (ou ⌘ segurado no clique), o clique marca o cartão em vez de abrir.
    private func activate() {
        if let selection, selection.isActive || NSEvent.modifierFlags.contains(.command) {
            selection.toggle(item.id)
        } else {
            onOpen()
        }
    }

    /// Só para link: abrir a página no navegador, copiar o endereço e buscar a prévia de novo.
    @ViewBuilder
    private var linkMenu: some View {
        if let url = item.browserURL {
            Button("Abrir no navegador") { NSWorkspace.shared.open(url) }
            Button("Copiar link") { PasteboardExporter.copy(item, from: model) }
            Button("Atualizar prévia") { linkPreviewCoordinator?.request([item.id], force: true) }
                .disabled(linkPreviewCoordinator == nil)
        }
    }

    /// Só para referência a arquivo: mostrar no Finder, abrir e copiar o caminho (cada um precisa do alvo ao alcance).
    @ViewBuilder
    private var fileReferenceMenu: some View {
        if item.kind == .fileReference, let reference = item.fileReference {
            let available = !reference.isMissing && reference.bookmark != nil
            Button("Mostrar no Finder") { FileReferenceOpener.reveal(item) }
                .disabled(!available)
            Button("Abrir no app padrão") { FileReferenceOpener.open(item) }
                .disabled(!available)
            if reference.path != nil {
                Button("Copiar caminho") { PasteboardExporter.copy(item, from: model) }
            }
        }
    }

    /// Aviso da faixa quando o alvo do cartão sumiu; `nil` com o alvo ao alcance.
    private var missingMessage: String? {
        switch item.kind {
        case .fileReference: item.fileReference.flatMap(FileReferenceCard.missingMessage(for:))
        case .reminder: item.reminder?.isMissing == true ? "Apagado no Lembretes" : nil
        case .appLink: item.appLink?.event?.isMissing == true ? "Apagado no Calendário" : nil
        case .image, .video, .audio, .pdf, .book: isMediaMissing ? "Arquivo não encontrado" : nil
        default: nil
        }
    }

    /// Só para música: tocar ou pausar, abrir no Música e, com endereço, copiar o link do Apple Music.
    @ViewBuilder
    private var musicMenu: some View {
        if item.kind == .music {
            if let onToggleMusic {
                Button(musicPhase == .playing ? "Pausar" : "Tocar") { onToggleMusic(item.id) }
            }
            Button("Abrir no Música") { if let music = item.music { MusicOpener.open(music) } }
        }
        if item.kind == .music, let url = item.music?.url, ExternalURLPolicy.isAppleMusicWebLink(url) {
            Button("Copiar link") { PasteboardExporter.copy(item, from: model) }
        }
    }

    /// Nota, post-it e lista: mandar o texto ao app Notas.
    @ViewBuilder
    private var notesMenu: some View {
        if item.kind == .text || item.kind == .sticky || item.kind == .checklist {
            Button("Salvar no Notas") { NotesSharing().share(item, model: model, from: nil) }
        }
    }

    /// Alternativa ao arrasto: devolver ao mural (ou à pasta de cima) um cartão guardado e levar
    /// qualquer cartão, pasta inclusive, a outra pasta, de qualquer nível.
    @ViewBuilder
    private var moveMenu: some View {
        if let parentID = item.parentID {
            Button("Mover para o mural") {
                withAnimation(reduceMotion ? nil : .smooth) { onMoveToBoard?(item.id) ?? model.moveToBoard(item.id) }
            }
            if model.item(id: parentID)?.parentID != nil {
                Button("Mover para a pasta de cima") {
                    withAnimation(reduceMotion ? nil : .smooth) { onMoveUp?(item.id) ?? model.moveUp(item.id) }
                }
            }
        }
        let destinations = model.folderDestinations(for: item.id)
        if !destinations.isEmpty {
            Menu("Mover para a pasta") {
                ForEach(destinations, id: \.id) { destination in
                    Button(destination.title) {
                        withAnimation(reduceMotion ? nil : .smooth) {
                            onMoveIntoFolder?(item.id, destination.id)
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
        if let onResize, item.kind == .sticky {
            BoardSizeMenu(
                sides: BoardLayout.stickyPresetSides,
                isStandard: isStandardSize ?? (BoardLayout.size(of: item) == BoardLayout.cardSize(for: item))
            ) { size in
                withAnimation(reduceMotion ? nil : .smooth) { onResize(item.id, size) }
            }
        } else if let onResize, item.kind == .image {
            // As mesmas proporções em que o arrasto do canto encaixa, mantendo o lado maior do tamanho atual. A marca fica na
            // proporção em que a foto está; no tamanho padrão (150 × 190) nenhuma está marcada.
            Menu("Tamanho") {
                Picker("Proporção", selection: proportionBinding(onResize)) {
                    ForEach(BoardLayout.imageProportions(for: item), id: \.self) { proportion in
                        Text(proportion.menuTitle).tag(Optional(proportion))
                    }
                }
                .pickerStyle(.inline)
                Divider()
                Button("Tamanho padrão") { onResize(item.id, nil) }
                    .disabled(item.size == nil)
            }
        } else if let onResize, let current = BoardLayout.calendarCardSize(of: item) {
            // Os mesmos tamanhos em que o arrasto do canto encaixa; o médio é o padrão.
            Picker(
                "Tamanho",
                selection: Binding(
                    get: { current },
                    set: { size in withAnimation(reduceMotion ? nil : .smooth) { onResize(item.id, size.storedSize) } })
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
    private func proportionBinding(_ onResize: @escaping (UUID, BoardSize?) -> Void) -> Binding<ImageProportion?> {
        Binding(
            get: { BoardLayout.imageProportion(of: item) },
            set: { newValue in
                guard let newValue, let size = BoardLayout.imageSize(for: item, in: newValue) else { return }
                withAnimation(reduceMotion ? nil : .smooth) { onResize(item.id, size) }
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
            if let onSetColorTag {
                onSetColorTag(item.id, color)
            } else {
                _ = model.setColorTag(color, for: item.id)
            }
        }
    }
}

/// Área de clique da bolinha do lembrete. Tem o piso de 20 pt na tela (não mais): com o mural longe, uma área maior faria o clique
/// que abre o cartão marcar o lembrete por engano. Só esta view lê o zoom, para a mudança dele não refazer os outros cartões.
private struct ReminderToggleButton: View {
    let itemID: UUID
    let isCompleted: Bool
    let action: (UUID) -> Void

    @Environment(\.canvasZoom) private var canvasZoom

    var body: some View {
        let side = max(22, 20 / canvasZoom)
        Button {
            action(itemID)
        } label: {
            Color.clear.frame(width: side, height: side).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .padding(4)
        .accessibilityLabel(isCompleted ? "Reabrir" : "Marcar como concluído")
        .accessibilityIdentifier("reminder-toggle")
    }
}

extension View {
    /// O fundo dos botões redondos de dentro do cartão: material comum (o vidro fica na camada de controles, não no conteúdo) e um
    /// contorno fino, sem o qual o círculo some sobre papel escuro ou sobre uma foto da mesma luminância. O material desenha
    /// também sob o shader de esmaecer do mural (medido nos três botões, no claro e no escuro).
    func roundCardButtonBackground() -> some View {
        background(.regularMaterial, in: .circle)
            .overlay { Circle().strokeBorder(.separator) }
    }
}

/// Tocar/pausar do cartão de música. O botão cresce com `scaleEffect` (como a alça de `ResizeHandle`) até ter 20 pt na tela,
/// preso ao canto de cima à esquerda, sem mudar o desenho com o mural no zoom normal.
private struct MusicToggleButton: View {
    let itemID: UUID
    let phase: MusicCardPhase
    let action: (UUID) -> Void

    @Environment(\.canvasZoom) private var canvasZoom

    private static let side: CGFloat = 26

    var body: some View {
        let title = phase == .playing ? "Pausar" : phase == .loading ? "Carregando" : "Tocar"
        Button {
            action(itemID)
        } label: {
            ZStack {
                if phase == .loading {
                    LoadingIndicator()
                } else {
                    Image(systemName: phase == .playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .frame(width: Self.side, height: Self.side)
            .roundCardButtonBackground()
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .scaleEffect(max(1, 20 / (Self.side * canvasZoom)), anchor: .topLeading)
        .padding(6)
        .accessibilityLabel(title)
        .accessibilityIdentifier("music-toggle")
        .help(title)
    }
}

/// "Rodar" do cartão do Atalhos: botão de material no canto de baixo à direita, no tamanho mínimo de 20 pt na tela.
private struct ShortcutRunButton: View {
    let title: String
    let action: () -> Void

    @Environment(\.canvasZoom) private var canvasZoom
    private static let side: CGFloat = 26

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: Self.side, height: Self.side)
                .roundCardButtonBackground()
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .scaleEffect(max(1, 20 / (Self.side * canvasZoom)), anchor: .bottomTrailing)
        .padding(6)
        .accessibilityLabel("Rodar \(title)")
        .accessibilityIdentifier("shortcut-run")
        .help("Rodar o atalho")
    }
}

/// Tocar/pausar do cartão de áudio. Segue o tocador único do app (`AudioPlaybackController`): tocar este para o outro.
private struct AudioToggleButton: View {
    let itemID: UUID
    let url: URL
    let model: BoardModel

    @Environment(\.canvasZoom) private var canvasZoom
    private static let side: CGFloat = 26

    var body: some View {
        let player = AudioPlaybackController.shared
        let playing = player.isPlaying(itemID)
        let title = playing ? "Pausar" : "Tocar"
        Button {
            player.toggle(itemID: itemID, url: url, owner: ObjectIdentifier(model)) { [model] in
                model.lastError = "Não foi possível tocar este áudio."
            }
        } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: Self.side, height: Self.side)
                .roundCardButtonBackground()
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .scaleEffect(max(1, 20 / (Self.side * canvasZoom)), anchor: .trailing)
        .padding(8)
        .accessibilityLabel(title)
        .accessibilityIdentifier("audio-toggle")
        .help(title)
    }
}

/// Adia o conteúdo do menu de contexto para o `body` próprio: as leituras dele não entram na dependência do cartão.
private struct DeferredMenu<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}
