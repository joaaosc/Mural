import AppKit
import SwiftUI

/// As ações do menu de contexto do fundo do mural. `nil` no lugar do menu o desliga (sem permissão de edição).
struct BoardBackgroundMenu {
    var onPaste: () -> Void
    var onNewNote: () -> Void
    var onNewSticky: () -> Void
    var onNewTable: () -> Void
    var onNewPlot: () -> Void
    /// `nil` esconde "Nova Pasta de Cartões…" (nível máximo de pastas).
    var onNewFolder: (() -> Void)?
}

extension View {
    /// Shift + arrastar numa área vazia desenha um retângulo e marca os cartões que ele cruza, somados ao que
    /// já estava marcado. Sem Shift no começo, informa o deslocamento ao consumidor; sobre um cartão, o arrasto
    /// continua sendo do cartão (o gesto fica atrás dele).
    /// - Parameters:
    ///   - space: espaço de coordenadas em que `frames` são medidos; o modificador precisa ficar dentro dele.
    ///   - selection: `nil` desliga o retângulo (nível coberto, prévia de pasta).
    ///   - origin: deslocamento da origem do espaço nomeado dentro do modificador.
    ///   - lineWidth: espessura do contorno; no mural com zoom, `1 / zoom` para ficar com um ponto na tela.
    ///   - isActive: avisa enquanto o retângulo existe (o mural não abre a prévia de pasta nesse tempo).
    ///   - onPan: translação total em pontos da tela; `nil` ao terminar ou cancelar.
    ///   - backgroundMenu: menu de contexto do fundo vazio; `nil` não oferece nenhum.
    ///   - onBackgroundTap: clique simples no fundo vazio (sem arrastar); `nil` não escuta o clique.
    ///   - frames: quadros dos cartões, capturados no início da seleção.
    func marqueeSelecting(
        in space: String,
        selection: CardSelection?,
        origin: CGSize = .zero,
        lineWidth: CGFloat = 1,
        isActive: Binding<Bool> = .constant(false),
        onPan: ((CGSize?) -> Void)? = nil,
        backgroundMenu: BoardBackgroundMenu? = nil,
        onBackgroundTap: (() -> Void)? = nil,
        frames: @escaping () -> [UUID: CGRect]
    ) -> some View {
        modifier(
            MarqueeSelecting(
                space: space, selection: selection, origin: origin, lineWidth: lineWidth,
                isActive: isActive, onPan: onPan, backgroundMenu: backgroundMenu, onBackgroundTap: onBackgroundTap,
                frames: frames))
    }
}

private struct MarqueeSelecting: ViewModifier {
    let space: String
    let selection: CardSelection?
    let origin: CGSize
    let lineWidth: CGFloat
    @Binding var isActive: Bool
    let onPan: ((CGSize?) -> Void)?
    let backgroundMenu: BoardBackgroundMenu?
    let onBackgroundTap: (() -> Void)?
    let frames: () -> [UUID: CGRect]

    @State private var marquee: MarqueeSelection?
    /// A modalidade é escolhida uma vez e mantida até o fim do arrasto.
    @State private var isPanning = false
    /// Shift segurado agora, pelas teclas que a janela recebe (vale também para eventos simulados).
    @State private var isShiftHeld = false
    /// Volta sozinho a falso, inclusive quando o gesto é cancelado sem `onEnded`.
    @GestureState private var isDragging = false
    /// Os quadros não mudam enquanto o gesto começou no vazio; capturá-los uma vez evita
    /// reconstruir o dicionário inteiro a cada evento de movimento.
    @State private var marqueeFrames: [UUID: CGRect] = [:]

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear
                    .contentShape(.rect)
                    .gesture(gesture, isEnabled: selection != nil)
                    // Simultâneo: o clique não atrasa nem disputa o arrasto, que só começa depois de 3 pt.
                    .simultaneousGesture(TapGesture().onEnded { onBackgroundTap?() }, isEnabled: onBackgroundTap != nil)
                    .contextMenu {
                        if let backgroundMenu {
                            Button("Colar", action: backgroundMenu.onPaste)
                            Divider()
                            Button("Nova Nota", action: backgroundMenu.onNewNote)
                            Button("Nova Nota Adesiva", action: backgroundMenu.onNewSticky)
                            Button("Nova Tabela", action: backgroundMenu.onNewTable)
                            if NumberKitAccess.isUnlocked { Button("Nova Função", action: backgroundMenu.onNewPlot) }
                            if let onNewFolder = backgroundMenu.onNewFolder {
                                Button("Nova Pasta de Cartões…", action: onNewFolder)
                            }
                        }
                    }
            }
            .overlay(alignment: .topLeading) {
                if let rect = marquee?.rect {
                    Rectangle()
                        .fill(.tint.opacity(0.12))
                        .stroke(.tint, lineWidth: lineWidth)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX + origin.width, y: rect.minY + origin.height)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: isDragging) { _, dragging in
                if !dragging { finish() }
            }
            .onModifierKeysChanged(mask: .shift, initial: true) { _, keys in
                isShiftHeld = keys.contains(.shift)
            }
    }

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(space))
            .simultaneously(with: DragGesture(minimumDistance: 3, coordinateSpace: .global))
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                guard let local = value.first, let global = value.second else { return }
                update(local, screenTranslation: global.translation)
            }
            .onEnded { _ in finish() }
    }

    private func update(_ value: DragGesture.Value, screenTranslation: CGSize) {
        guard let selection else { return }
        if marquee == nil && !isPanning {
            if isShiftHeld || NSEvent.modifierFlags.contains(.shift) {
                marqueeFrames = frames()
                marquee = MarqueeSelection(start: value.startLocation, base: selection.selected)
                isActive = true
            } else {
                isPanning = true
            }
        }
        if isPanning {
            onPan?(screenTranslation)
        } else {
            marquee?.current = value.location
            if let marquee {
                selection.select(marquee.selection(in: marqueeFrames))
            }
        }
    }

    private func finish() {
        marquee = nil
        marqueeFrames.removeAll(keepingCapacity: true)
        if isPanning { onPan?(nil) }
        isPanning = false
        if isActive { isActive = false }
    }
}
