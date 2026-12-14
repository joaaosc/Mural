import AppKit
import MuralKit

extension InkColor {
    /// A cor do painel de cores do sistema em sRGB e opaca (o traço guarda a opacidade da ferramenta, não a da cor). `nil` se
    /// a cor não tem como virar sRGB (um padrão, por exemplo).
    init?(nsColor: NSColor) {
        guard let srgb = nsColor.usingColorSpace(.sRGB),
            srgb.redComponent.isFinite, srgb.greenComponent.isFinite, srgb.blueComponent.isFinite
        else { return nil }
        func byte(_ component: CGFloat) -> UInt8 { UInt8((min(max(component, 0), 1) * 255).rounded()) }
        self.init(red: byte(srgb.redComponent), green: byte(srgb.greenComponent), blue: byte(srgb.blueComponent))
    }

    /// A mesma cor como `NSColor` sRGB, para abrir o painel de cores do sistema na cor atual do traço.
    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }

    /// A maior diferença entre os canais das duas cores, em passos de 0 a 255.
    func channelDistance(to other: InkColor) -> Int {
        max(abs(Int(red) - Int(other.red)), abs(Int(green) - Int(other.green)), abs(Int(blue) - Int(other.blue)))
    }
}

/// "Outras Cores…": o painel de cores do sistema (`NSColorPanel`, com paletas, roda, lápis e conta-gotas), no lugar de uma
/// folha própria. É uma janela única do app, então esta classe também é única: ela aponta o painel para a caixa de
/// ferramentas da janela que o pediu e solta a ligação quando o painel fecha.
@MainActor
final class InkColorPanel: NSObject {
    static let shared = InkColorPanel()

    /// Quanto tempo sem mexer na cor até ela entrar nas recentes: arrastar pela roda passa por centenas de cores, e só a
    /// última interessa.
    static let settleDelay: Duration = .milliseconds(600)

    /// Até quantos passos por canal uma cor que volta do painel ainda é a mesma. Ao abrir, o painel devolve a cor recebida
    /// passada pelo espaço de cor do seletor (roda, controles deslizantes), com 1 ou 2 passos de arredondamento: isso não é a
    /// pessoa escolhendo outra cor, e aceitar trocaria a cor da paleta por uma vizinha (e encheria as recentes de quase iguais).
    static let echoTolerance = 2

    /// A caixa de ferramentas que recebe as cores. Fraca: a janela dela pode fechar com o painel aberto.
    private weak var ink: InkToolbox?
    private var settleTask: Task<Void, Never>?
    private var pendingColor: InkColor?
    /// Se o alvo e a ação do painel ainda são desta classe (o `NSColorPanel` não deixa ler o alvo de volta).
    private var ownsPanelTarget = false

    /// Abre o painel de cores apontado para `ink`, já na cor atual do traço.
    func show(for ink: InkToolbox) {
        flushPendingRecent()
        self.ink = ink
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = ink.color.nsColor
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        ownsPanelTarget = true
        // Sai e entra de novo: evita registrar duas vezes se o painel já estava aberto.
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: panel)
        NotificationCenter.default.addObserver(
            self, selector: #selector(panelWillClose(_:)), name: NSWindow.willCloseNotification, object: panel)
        panel.orderFront(nil)
    }

    /// Fecha o painel se ele mira esta caixa de ferramentas: a janela do mural sai de cena e o painel não pode continuar
    /// mudando a cor de algo que ninguém vê.
    func detach(from ink: InkToolbox) {
        guard self.ink === ink else { return }
        flushPendingRecent()
        self.ink = nil
        guard ownsPanelTarget, NSColorPanel.sharedColorPanelExists else { return }
        let panel = NSColorPanel.shared
        releasePanel(panel)
        if panel.isVisible { panel.close() }
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        guard let ink, let color = InkColor(nsColor: sender.color),
            color.channelDistance(to: ink.color) > Self.echoTolerance
        else { return }
        // Durante o arrasto só a cor do traço muda; as recentes esperam a pessoa parar.
        ink.choose(color, remembersRecent: false)
        pendingColor = color
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.settleDelay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.flushPendingRecent()
        }
    }

    @objc private func panelWillClose(_ notification: Notification) {
        flushPendingRecent()
        releasePanel(NSColorPanel.shared)
    }

    private func releasePanel(_ panel: NSColorPanel) {
        // Só solta se a ligação ainda for desta classe: outro código pode ter apontado o painel para si.
        if ownsPanelTarget {
            panel.setTarget(nil)
            panel.setAction(nil)
            ownsPanelTarget = false
        }
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: panel)
        ink = nil
    }

    /// Passa a última cor mexida para as recentes, na hora (o painel fechou) ou depois da pausa.
    private func flushPendingRecent() {
        settleTask?.cancel()
        settleTask = nil
        if let color = pendingColor { ink?.rememberRecent(color) }
        pendingColor = nil
    }
}
