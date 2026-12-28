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
    /// Muda o tamanho de um cartão solto no mural (`nil` volta ao padrão); `nil` esconde o submenu "Tamanho". Pastas e prévias
    /// de pasta não passam: o cartão guardado numa pasta não muda de tamanho.
    var onResize: ((UUID, BoardSize?) -> Void)? = nil
    /// Marca ou reabre o lembrete; `nil` onde a bolinha não é clicável (a prévia de pasta).
    var onToggleReminder: ((UUID) -> Void)? = nil
    /// Toca ou pausa a música; `nil` onde o botão não aparece (a prévia de pasta).
    var onToggleMusic: ((UUID) -> Void)? = nil
    var musicPhase: MusicCardPhase = .idle
    /// `nil` onde não há seletor (a prévia de pasta que aparece ao passar o ponteiro).
    var selection: CardSelection? = nil
    /// Falso nas demonstrações em memória das boas-vindas, onde ações como Abrir e Apagar não se aplicam.
    var allowsContextMenu = true

    @State private var isConfirmingDelete = false
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var videoPreview = VideoPreviewPhase.idle
    @State private var isMediaMissing = false
    @State private var audioDuration: TimeInterval?
    @State private var liveMapLabel: String?
    /// Os fechos do menu de contexto, numa caixa que vive com o cartão (ver `CardMenuActions`).
    @State private var menuActions = CardMenuActions()
    @Environment(\.boardActions) private var boardActions
    @Environment(\.isOwnBoard) private var isOwnBoard
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.systemProviders) private var providers
    @Environment(WeatherCenter.self) private var weather: WeatherCenter?

    /// Cartão solto nos tamanhos Grande ou Extra (dentro de pasta o tamanho é ignorado): só estes reagem ao ponteiro com a elevação (`CardPointerLift`).
    private var isEnlarged: Bool {
        // Só quem muda por degraus: um post-it de 180 (120 × 1,5) coincidiria com Extra e ganharia a elevação.
        item.parentID == nil && item.size != nil && BoardLayout.supportsSizeSteps(item) && BoardLayout.sizeStep(of: item) != .normal
    }

    private var isSelected: Bool { selection?.selected.contains(item.id) ?? false }

    /// A prévia do vídeo ao passar o ponteiro só vale onde há seletor (mural e pasta aberta, não a prévia de pasta),
    /// com ele fechado, e some com Reduzir Movimento.
    private var allowsHoverVideo: Bool { selection != nil && selection?.isActive != true && !reduceMotion }

    var body: some View {
        HeroSlot(id: item.id, context: hero) {
            cardSurface
        }
    }

    /// O diálogo só entra no fundo ao confirmar, sem trocar a identidade do cartão.
    @ViewBuilder
    private var cardSurface: some View {
        let selected = isSelected
        let selectionActive = selection?.isActive == true
        let showsFoldToggle = item.kind == .text && rendersContent && selection != nil && boardActions?.session != nil
        let forecast = weatherForecast
        let detail = accessibilityDetail(forecast: forecast)
        let _ = refreshMenuActions()
        let card = Button(action: activate) {
            ZStack(alignment: .bottomLeading) {
                if rendersContent {
                    CardView(item: item, model: model, showsFooter: true, showsFoldToggle: showsFoldToggle)
                        .environment(\.hoverVideoPreviewEnabled, allowsHoverVideo)
                        .environment(\.cardIsHovered, isHovering)
                        .environment(\.weatherSourcesInCardButton, true)
                    // Notas, post-its, atalhos e lugares do Mapas reservam o rodapé na própria face.
                    if item.kind != .text, item.kind != .sticky, item.appLink?.app != .shortcuts, item.appLink?.app != .maps {
                        VStack(alignment: .leading, spacing: 0) {
                            CardTagsRow(tags: item.tags)
                            CardCaptionView(title: item.shownMediaTitle, caption: item.caption)
                        }
                        .padding(.bottom, forecast == nil ? 0 : WeatherCard.attributionInset + WeatherCard.attributionHeight)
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
            .onPreferenceChange(CardLiveMapLabelKey.self) { liveMapLabel = $0 }
        }
        .buttonStyle(.plain)
        .helpIfPresent(item.captionHelp)
        // Só no botão do cartão: aplicado depois das sobreposições, o rótulo cobriria também o da bolinha.
        .accessibilityLabel(liveMapLabel ?? CardAccessibilityValue.label(for: item))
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
        .overlay(alignment: .topLeading) {
            if showsFoldToggle, !selectionActive, let boardActions {
                CardFoldToggle(itemID: item.id, title: item.title, actions: boardActions, open: activate)
            }
        }
        .overlay(alignment: .topLeading) { reminderToggle }
        .overlay(alignment: .topLeading) { musicToggle }
        .overlay(alignment: .trailing) { audioToggle }
        .overlay(alignment: .bottomTrailing) { shortcutRun }
        .overlay(alignment: .bottomTrailing) {
            if rendersContent, let legal = forecast?.attribution.httpsLegalURL {
                WeatherCard.sourcesLink(to: legal)
            }
        }
        .overlay(alignment: .bottomLeading) { contactActions }
        .onHover { if item.kind == .music || item.isBookCard || isEnlarged { isHovering = $0 } }
        .contextMenu {
            if allowsContextMenu {
                CardContextMenu(
                    item: item, model: model, actions: menuActions, offers: menuOffers, musicPhase: musicPhase)
            }
        }
        .modifier(CardPointerLift(isActive: isEnlarged, isHovering: isHovering))
        // Voltar a Normal esconde a elevação; sem zerar, ao voltar a Grande com o ponteiro já em outro lugar o cartão nasceria elevado.
        .onChange(of: isEnlarged) { _, enlarged in
            if !enlarged, item.kind != .music, !item.isBookCard { isHovering = false }
        }

        card.background {
            if isConfirmingDelete {
                Color.clear.confirmationDialog("Apagar “\(CardAccessibilityValue.name(for: item))”?", isPresented: $isConfirmingDelete) {
                    Button("Apagar", role: .destructive) {
                        withAnimation(reduceMotion ? nil : .smooth) { onDelete?(item.id) ?? model.delete(item.id) }
                    }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text(ItemKind.deleteWarning(for: item, childCount: model.descendantCount(of: item.id)))
                }
            }
        }
    }

    /// Botão sobre a bolinha do lembrete, fora do botão do cartão (botão dentro de botão não recebe o clique).
    /// Com o seletor de ⌘ aberto some, e o clique marca o cartão.
    @ViewBuilder
    private var reminderToggle: some View {
        if item.kind == .reminder, let reminder = item.reminder, !reminder.isDetached, let onToggleReminder, selection?.isActive != true {
            ReminderToggleButton(itemID: item.id, title: item.title, isCompleted: reminder.isCompleted, action: onToggleReminder)
        }
    }

    /// Tocar/pausar sobre o canto do cartão de música: sempre visível no cartão vivo, respeitando o consentimento.
    @ViewBuilder
    private var musicToggle: some View {
        if item.kind == .music, rendersContent, let onToggleMusic, selection?.isActive != true,
            remoteContentAllowed || musicPhase != .idle
        {
            MusicToggleButton(itemID: item.id, title: item.title, phase: musicPhase, action: onToggleMusic)
        }
    }

    /// Tocar/pausar do cartão de áudio, sempre visível à direita; some com o seletor de ⌘ aberto, na prévia de pasta (sem
    /// seletor), fora da região desenhada e com o arquivo ausente.
    @ViewBuilder
    private var audioToggle: some View {
        if item.kind == .audio, rendersContent, !isMediaMissing, selection != nil, selection?.isActive != true,
            let url = model.fileURL(for: item)
        {
            AudioToggleButton(itemID: item.id, title: item.title, url: url, model: model)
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

    /// Põe na caixa do menu os fechos desta passada do mural. Roda no corpo de propósito: é o ponto que sempre vê os fechos novos
    /// antes de qualquer clique, e a caixa não é observada, então escrever nela não refaz nada. O pedido de apagar guarda só a
    /// ligação do estado, e não o cartão inteiro: a caixa vive no estado do cartão, e guardar o cartão dentro dela seria um ciclo.
    private func refreshMenuActions() {
        let confirmDelete = $isConfirmingDelete
        menuActions.open = onOpen
        menuActions.requestDelete = { confirmDelete.wrappedValue = true }
        menuActions.moveToBoard = onMoveToBoard
        menuActions.moveUp = onMoveUp
        menuActions.moveIntoFolder = onMoveIntoFolder
        menuActions.setColorTag = onSetColorTag
        menuActions.rename = onRename
        menuActions.editCaption = onEditCaption
        menuActions.editTags = onEditTags
        menuActions.resize = onResize
        menuActions.toggleMusic = onToggleMusic
    }

    /// O que o menu oferece aqui: as ações opcionais que o mural passou.
    private var menuOffers: CardMenuOffers {
        CardMenuOffers(
            rename: onRename != nil, editCaption: onEditCaption != nil, editTags: onEditTags != nil, resize: onResize != nil,
            toggleMusic: onToggleMusic != nil)
    }

    /// Avisa quando o sistema não abriu o link do cartão de app.
    private func reportAppLink(_ outcome: AppLinkOpener.Outcome) {
        if case .failed(let message) = outcome { model.lastError = message }
    }

    /// Legenda, detalhes do tipo (site, contagem, prazo, artista) e cor, separados por vírgula; vazio sem nenhum deles.
    private func accessibilityDetail(forecast: WeatherCardData?) -> String {
        CardAccessibilityValue.text(
            for: item, childCount: item.kind == .folder ? model.children(of: item.id).count : 0, videoPreview: videoPreview,
            audioDuration: audioDuration, isTargetMissing: isMediaMissing,
            weather: forecast, weatherStatus: weatherStatus, accessNotice: systemAccessNotice)
    }

    /// O aviso de sem acesso do tipo do cartão (lembrete ou evento), para o valor falado.
    private var systemAccessNotice: String? {
        switch item.kind {
        case .reminder: SystemAccessNotice.reminders(providers.reminders)
        case .appLink where item.appLink?.app == .calendar: SystemAccessNotice.calendar(providers.calendar)
        default: nil
        }
    }

    private var weatherForecast: WeatherCardData? {
        guard remoteContentAllowed, let snapshot = item.appLink, snapshot.app == .weather, let place = snapshot.place else { return nil }
        return (weather ?? .shared).cached(for: place)
    }

    private var weatherStatus: WeatherStatus {
        guard let snapshot = item.appLink, snapshot.app == .weather else { return .loading }
        return WeatherFormat.status(
            place: snapshot.place, subtitle: snapshot.subtitle, remoteAllowed: remoteContentAllowed,
            failed: remoteContentAllowed && (snapshot.place.map { (weather ?? .shared).failed(for: $0) } ?? false))
    }

    /// Com o seletor aberto (ou ⌘ segurado no clique), o clique marca o cartão em vez de abrir.
    private func activate() {
        if let selection, selection.isActive || NSEvent.modifierFlags.contains(.command) {
            selection.toggle(item.id)
        } else {
            onOpen()
        }
    }

    /// Aviso da faixa quando o alvo do cartão sumiu; `nil` com o alvo ao alcance.
    private var missingMessage: String? {
        switch item.kind {
        case .fileReference: item.fileReference.flatMap(FileReferenceCard.missingMessage(for:))
        case .reminder:
            item.reminder?.isMissing == true
                ? String(localized: "Apagado no Lembretes", comment: "Faixa do cartão: o lembrete foi apagado no app Lembretes") : nil
        case .appLink:
            item.appLink?.event?.isMissing == true
                ? String(localized: "Apagado no Calendário", comment: "Faixa do cartão: o evento foi apagado no app Calendário") : nil
        case .image, .video, .audio, .pdf, .book:
            isMediaMissing ? String(localized: "Arquivo não encontrado", comment: "Faixa do cartão: o arquivo sumiu do Mac") : nil
        default: nil
        }
    }
}

/// Os rótulos de acessibilidade dos botões sobre o cartão. Dizem de QUAL cartão falam ("Tocar Faixa"): com o VoiceOver ou o
/// Controle por Voz, vários cartões iguais ficam na tela e "Tocar" sozinho não aponta nenhum. Sem título, só a ação.
enum CardButtonLabel {
    /// A ação do botão. Cada uma é uma frase inteira com o título ("Tocar Faixa 1"): traduzir verbo e título em separado
    /// não serve a idiomas que mudam a ordem.
    enum Verb {
        case play, pause, loading, reopen

        /// Só a ação, para o texto de ajuda do botão e para o cartão sem título.
        var name: String {
            switch self {
            case .play: String(localized: "Tocar", comment: "Botão do cartão: tocar a faixa ou o áudio")
            case .pause: String(localized: "Pausar", comment: "Botão do cartão: pausar a faixa ou o áudio")
            case .loading: String(localized: "Carregando", comment: "Botão do cartão: a faixa está carregando")
            case .reopen: String(localized: "Reabrir", comment: "Botão do lembrete concluído: voltar a deixá-lo pendente")
            }
        }
    }

    static func action(_ verb: Verb, title: String) -> String {
        if title.isEmpty { return verb.name }
        return switch verb {
        case .play: String(localized: "Tocar \(title)", comment: "Rótulo falado do botão de tocar. O valor é o título do cartão.")
        case .pause: String(localized: "Pausar \(title)", comment: "Rótulo falado do botão de pausar. O valor é o título do cartão.")
        case .loading:
            String(localized: "Carregando \(title)", comment: "Rótulo falado do botão enquanto carrega. O valor é o título do cartão.")
        case .reopen:
            String(localized: "Reabrir \(title)", comment: "Rótulo falado do botão de reabrir um lembrete. O valor é o título.")
        }
    }

    static func reminderToggle(title: String, isCompleted: Bool) -> String {
        if isCompleted { return action(.reopen, title: title) }
        return title.isEmpty
            ? String(localized: "Marcar como concluído", comment: "Rótulo falado da bolinha de um lembrete pendente")
            : String(
                localized: "Marcar \(title) como concluído",
                comment: "Rótulo falado da bolinha de um lembrete pendente. O valor é o título do lembrete.")
    }
}

/// Área de clique da bolinha do lembrete. Tem o piso de 20 pt na tela (não mais): com o mural longe, uma área maior faria o clique
/// que abre o cartão marcar o lembrete por engano. Só esta view lê o zoom, para a mudança dele não refazer os outros cartões.
private struct ReminderToggleButton: View {
    let itemID: UUID
    let title: String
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
        .accessibilityLabel(CardButtonLabel.reminderToggle(title: title, isCompleted: isCompleted))
        .accessibilityIdentifier("reminder-toggle")
    }
}

/// O StretchText da nota, no canto do cartão. Só esta view lê o zoom e a escolha da nota, para a mudança deles não refazer os cartões.
private struct CardFoldToggle: View {
    let itemID: UUID
    let title: String
    let actions: FocusedBoardActions
    /// Com ⌘, o clique é do cartão, como no resto dele.
    let open: () -> Void

    @Environment(\.canvasZoom) private var canvasZoom
    @Environment(\.foldsNoteParagraphs) private var foldsByDefault

    var body: some View {
        NoteFoldToggle(
            isOn: Binding(
                get: { actions.foldsParagraphs(for: itemID, byDefault: foldsByDefault) },
                set: { enabled in
                    if NSEvent.modifierFlags.contains(.command) {
                        open()
                    } else {
                        actions.setFoldsParagraphs(enabled, for: itemID)
                    }
                }),
            noteTitle: title
        )
        .scaleEffect(NoteFoldToggle.scale(forZoom: canvasZoom), anchor: .topLeading)
        .padding(9)
        .accessibilityIdentifier("card-fold-toggle")
    }
}

extension View {
    /// Dica de ponteiro só quando há texto: sem ele nenhuma dica vazia é posta (e a dos filhos continua valendo). A dica mora num
    /// fundo à parte, e não num `if` em volta da view: trocar de ramo remontaria o cartão (ponteiro em cima, prévia do vídeo,
    /// miniatura) ao dar ou tirar o título.
    func helpIfPresent(_ text: String?) -> some View {
        background {
            if let text { Color.clear.help(text) }
        }
    }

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
    let title: String
    let phase: MusicCardPhase
    let action: (UUID) -> Void

    @Environment(\.canvasZoom) private var canvasZoom

    private static let side: CGFloat = 26

    var body: some View {
        let verb: CardButtonLabel.Verb = phase == .playing ? .pause : phase == .loading ? .loading : .play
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
        .accessibilityLabel(CardButtonLabel.action(verb, title: title))
        .accessibilityIdentifier("music-toggle")
        .help(verb.name)
    }
}

/// "Rodar" do cartão do Atalhos: botão de material no canto de baixo à direita, no tamanho mínimo de 20 pt na tela.
private struct ShortcutRunButton: View {
    let title: String
    let action: () -> Void

    @Environment(\.canvasZoom) private var canvasZoom

    var body: some View {
        let side = AppLinkCard.runButtonSide
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: side, height: side)
                .roundCardButtonBackground()
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .scaleEffect(AppLinkCard.runButtonScale(zoom: canvasZoom), anchor: .bottomTrailing)
        .padding(6)
        .accessibilityLabel("Rodar \(title)")
        .accessibilityIdentifier("shortcut-run")
        .help("Rodar o atalho")
    }
}

/// Tocar/pausar do cartão de áudio. Segue o tocador único do app (`AudioPlaybackController`): tocar este para o outro.
private struct AudioToggleButton: View {
    let itemID: UUID
    let title: String
    let url: URL
    let model: BoardModel

    @Environment(\.canvasZoom) private var canvasZoom
    private static let side: CGFloat = 26

    var body: some View {
        let player = AudioPlaybackController.shared
        let playing = player.isPlaying(itemID)
        let verb: CardButtonLabel.Verb = playing ? .pause : .play
        Button {
            player.toggle(itemID: itemID, url: url, owner: ObjectIdentifier(model)) { [model] in
                model.lastError = String(
                    localized: "Não foi possível tocar este áudio.", comment: "Aviso quando o áudio do cartão não toca")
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
        .accessibilityLabel(CardButtonLabel.action(verb, title: title))
        .accessibilityIdentifier("audio-toggle")
        .help(verb.name)
    }
}
