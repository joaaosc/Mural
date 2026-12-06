import AppKit
import MuralKit
import PDFKit

extension PDFKitView.Coordinator {
    /// Entrega aos destaques do painel os comandos deste `PDFView`, sem segurá-lo.
    func attachHighlights(_ tools: ReadingHighlights, to view: PDFView) {
        tools.attach(
            PDFHighlightCommands(
                apply: { [weak self, weak view] color, targets in
                    guard let self, let view else { return }
                    self.applyHighlight(color, to: targets, in: view)
                },
                remove: { [weak self] ids in
                    guard let self else { return }
                    self.session?.removeHighlights(ids, from: self.itemID)
                },
                show: { [weak self, weak view] id in
                    guard let self, let view else { return }
                    self.showHighlight(id, in: view)
                }),
            owner: self)
        if let view = view as? HighlightingPDFView {
            view.highlightMenuItems = { [weak self, weak view] point in
                guard let self, let view else { return [] }
                return self.highlightMenuItems(at: point, in: view)
            }
        }
    }

    /// A lista do cartão mudou (ou o documento chegou): pinta a diferença e entrega as linhas ao painel. O aviso ao painel vai
    /// depois de o SwiftUI terminar a atualização em curso (`updateNSView`), como o estado de carga.
    func paintHighlights(_ highlights: [PDFHighlight], in view: PDFView) {
        highlightList = highlights
        guard let entries = painter.apply(highlights, to: view.document) else { return }
        Task { @MainActor [weak self, weak view] in
            guard let self, let view else { return }
            self.reading?.highlights.publish(entries)
            self.publishHighlightSelection(in: view)
        }
    }

    /// O que a seleção do documento toca, para o menu Formatar acender "Destacar" e "Remover Destaque".
    func publishHighlightSelection(in view: PDFView) {
        let selection = view.currentSelection
        reading?.highlights.setSelection(
            hasText: PDFHighlightGeometry.hasText(selection), targets: painter.highlightIDs(touching: selection, in: view.document))
    }

    /// Pinta com a cor os destaques citados; sem citar nenhum, trabalha na seleção: destaca o texto dela que ainda não está
    /// marcado e pinta com a cor os destaques que ela toca, tudo numa ação só de desfazer. O destaque novo some da seleção na hora,
    /// para a cor aparecer.
    func applyHighlight(_ color: StickyColor, to targets: Set<UUID>?, in view: PDFView) {
        guard let session, let document = view.document else { return }
        if let targets, !targets.isEmpty {
            session.setHighlightColor(color, of: targets, in: itemID)
            return
        }
        guard let selection = view.currentSelection else { return }
        let touched = painter.highlightIDs(touching: selection, in: document)
        let covering = touched.compactMap { painter.highlight($0) }
        let created = PDFHighlightGeometry.highlights(from: selection, in: document, color: color, excluding: covering)
        guard !created.isEmpty else {
            // A seleção cabe toda dentro de destaques: só a cor muda.
            if !touched.isEmpty { session.setHighlightColor(color, of: touched, in: itemID) }
            return
        }
        let recolored = Set(covering.filter { $0.color != color }.map(\.id))
        guard session.addHighlights(created, to: itemID, recoloring: recolored, as: color) else { return }
        view.clearSelection()
    }

    /// Leva o PDF ao trecho. Sem selecioná-lo: a seleção cobriria a cor do destaque.
    func showHighlight(_ id: UUID, in view: PDFView) {
        guard let document = view.document, let highlight = painter.highlight(id),
            let selection = PDFHighlightGeometry.locate(highlight, in: document)
        else { return }
        view.go(to: selection)
    }

    /// Os itens do menu de contexto: sobre um destaque (ou com a seleção tocando algum), a cor e "Remover Destaque"; com texto
    /// selecionado fora deles, "Destacar" e as cores.
    func highlightMenuItems(at point: NSPoint, in view: PDFView) -> [NSMenuItem] {
        guard session != nil, let tools = reading?.highlights, let document = view.document else { return [] }
        var targets = painter.highlightIDs(touching: view.currentSelection, in: document)
        // Clique em cima de um trecho pintado: só ele muda. Sem isso, a cor vale para a seleção toda (inclui o que ainda não é destaque).
        var onHighlight = false
        if let page = view.page(for: point, nearest: false),
            let annotation = page.annotation(at: view.convert(point, to: page)),
            let id = painter.highlightID(for: annotation)
        {
            targets = [id]
            onHighlight = true
        }
        if !targets.isEmpty {
            let chosen: Set<UUID>? = onHighlight ? targets : nil
            let current = Set(targets.compactMap { painter.highlight($0)?.color })
            let colors = NSMenu()
            for color in PDFHighlightGeometry.choices {
                colors.addItem(
                    MenuAction.item(color.displayName, image: Self.swatchImage(color), isOn: current == [color]) {
                        [weak tools] in tools?.apply(color, to: chosen)
                    })
            }
            let colorItem = NSMenuItem(
                title: String(localized: "Cor do Destaque", comment: "Item de menu de contexto do PDF"), action: nil, keyEquivalent: "")
            colorItem.submenu = colors
            let remove = MenuAction.item(
                targets.count == 1
                    ? String(localized: "Remover Destaque", comment: "Item de menu de contexto do PDF")
                    : String(localized: "Remover Destaques", comment: "Item de menu de contexto do PDF, vários destaques")
            ) { [weak tools] in
                tools?.remove(targets)
            }
            return [colorItem, remove]
        }
        guard PDFHighlightGeometry.hasText(view.currentSelection) else { return [] }
        let last = tools.lastColor
        let highlight = MenuAction.item(
            String(localized: "Destacar", comment: "Item de menu de contexto do PDF"), image: Self.swatchImage(last)
        ) { [weak tools] in tools?.apply() }
        let colors = NSMenu()
        for color in PDFHighlightGeometry.choices {
            colors.addItem(
                MenuAction.item(color.displayName, image: Self.swatchImage(color), isOn: color == last) { [weak tools] in
                    tools?.apply(color)
                })
        }
        let colorItem = NSMenuItem(
            title: String(localized: "Destacar com a Cor", comment: "Item de menu de contexto do PDF"), action: nil, keyEquivalent: "")
        colorItem.submenu = colors
        return [highlight, colorItem]
    }

    /// Um círculo da cor, para os itens de menu.
    static func swatchImage(_ color: StickyColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { @Sendable rect in
            PDFHighlightGeometry.swatch(color).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            NSColor.black.withAlphaComponent(0.2).setStroke()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).stroke()
            return true
        }
        image.accessibilityDescription = color.displayName
        return image
    }
}
