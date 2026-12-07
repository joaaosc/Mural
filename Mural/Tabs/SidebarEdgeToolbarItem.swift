import AppKit

/// A conta da largura do espaçador que empurra o botão da lista até a borda direita da área da lista de murais.
///
/// Tudo em coordenadas de TELA: em tela cheia a barra mora em outra janela, e só a tela é comum à barra e à janela do mural.
enum SidebarEdgeMetrics {
    /// A largura da lista de murais em todos os modos, a única fonte dela (`MuralsSidebar.width` lê daqui): o vidro vai até a
    /// borda, sem divisória. 280 pt dão folga ao editor de diagramas, que não cabia nos 240 de antes.
    static let sidebarExtent: CGFloat = 280
    /// Folga entre o botão da lista e a borda: o botão não encosta na divisória.
    static let buttonInset: CGFloat = 8
    /// Distância usada enquanto o fim do espaçador e o começo do botão ainda não foram medidos.
    static let defaultGap: CGFloat = 8

    /// A largura que o espaçador precisa ter. Nunca negativa; entrada não finita vira 0 (sem espaçador, o botão fica onde estava).
    static func spacerWidth(
        mainWindowMinX: CGFloat, progress: Double, buttonWidth: CGFloat, gap: CGFloat, spacerMinX: CGFloat
    ) -> CGFloat {
        guard progress.isFinite else { return 0 }
        let clamped = CGFloat(min(max(progress, 0), 1))
        let width = mainWindowMinX + clamped * sidebarExtent - buttonInset - buttonWidth - gap - spacerMinX
        return width.isFinite ? max(0, width) : 0
    }
}

/// O elo entre a animação da lista (`SidebarTransition`) e a barra da janela. Não é `@Observable` de propósito: quem escuta é
/// a barra de AppKit, por closure, e nenhuma view do SwiftUI precisa reavaliar o corpo a cada quadro da animação.
@MainActor
final class SidebarEdgeLink {
    /// 0 com a lista escondida, 1 à mostra; os valores intermediários chegam durante a animação.
    var progress: Double = 0 {
        didSet { onChange?(progress) }
    }
    var onChange: ((Double) -> Void)?
}

/// A view vazia do espaçador. Arrastar nela move a janela, como na faixa de título, e ela some para a acessibilidade.
final class SidebarEdgeView: NSView {
    private var widthConstraint: NSLayoutConstraint!
    /// Chamado quando algo que muda a posição do espaçador na tela acontece (entrou na janela, janela mexeu, tela cheia).
    var onGeometryChange: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        widthConstraint = widthAnchor.constraint(equalToConstant: 0)
        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint.isActive = true
        setAccessibilityElement(false)
        postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(geometryChanged), name: NSView.frameDidChangeNotification, object: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) não é usado") }

    override var mouseDownCanMoveWindow: Bool { true }

    /// A largura atual pedida ao Auto Layout.
    var width: CGFloat { widthConstraint.constant }

    /// Só mexe na restrição se a diferença passar de 0,5 pt: sem isso a medida, o layout e a medida seguinte formariam um laço.
    func apply(width newWidth: CGFloat) {
        guard abs(newWidth - widthConstraint.constant) > 0.5 else { return }
        widthConstraint.constant = newWidth
    }

    /// Passa a ouvir a janela do mural (mexer, redimensionar, tela cheia): a borda da lista anda junto com ela.
    func observe(mainWindow: NSWindow?) {
        guard let mainWindow else { return }
        let names: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didMoveNotification,
            NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
        ]
        for name in names {
            NotificationCenter.default.addObserver(self, selector: #selector(geometryChanged), name: name, object: mainWindow)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { geometryChanged() }
    }

    private var isGeometryUpdateScheduled = false

    /// A notificação de quadro chega no meio do layout da barra, e mexer na restrição ali pediria outro layout dentro do
    /// primeiro. A conta fica para logo depois, e várias notificações seguidas viram uma só.
    @objc private func geometryChanged() {
        guard !isGeometryUpdateScheduled else { return }
        isGeometryUpdateScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            isGeometryUpdateScheduled = false
            onGeometryChange?()
        }
    }

    /// A borda esquerda do espaçador em coordenadas de tela, ou nil fora de uma janela.
    var screenMinX: CGFloat? {
        guard let window else { return nil }
        return window.convertToScreen(convert(bounds, to: nil)).minX
    }
}

extension NSToolbarItem.Identifier {
    static let sidebarEdge = Self("sidebar-edge")
}

extension NSToolbarItem {
    /// O item do espaçador: sem cápsula de vidro, sem item no menu de transbordo e que só sai se a pessoa quiser (`.user`).
    @MainActor
    static func sidebarEdge(view: SidebarEdgeView) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .sidebarEdge)
        item.label = ""
        item.paletteLabel = String(localized: "Borda da Lista", comment: "Nome do espaçador da lista na paleta da barra de ferramentas")
        item.view = view
        item.isBordered = false
        item.menuFormRepresentation = nil
        item.visibilityPriority = .user
        return item
    }
}
