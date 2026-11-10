import Foundation
import MuralKit
import Observation

/// Comandos que o `PDFKitView` entrega aos destaques ao montar, como os do painel (`PDFReadingCommands`).
struct PDFHighlightCommands {
    /// Pinta com a cor: os destaques citados, ou, com `nil`, os que a seleção do PDF toca; sem nenhum, destaca a seleção.
    var apply: (StickyColor, Set<UUID>?) -> Void
    /// Tira os destaques do cartão.
    var remove: (Set<UUID>) -> Void
    /// Leva o PDF ao trecho e o seleciona.
    var show: (UUID) -> Void
}

/// Os destaques do PDF aberto: a lista da aba "Destaques", o que a seleção do documento toca (para o menu Formatar) e a cor
/// padrão. Um por janela, dentro das ferramentas de leitura (`ReadingTools.highlights`).
@MainActor
@Observable
final class ReadingHighlights {
    /// A cor escolhida por último, que vira a do próximo "Destacar".
    static let colorKey = "pdfHighlightColor"

    /// As linhas da aba, na ordem do documento.
    private(set) var entries: [ReadingHighlightEntry] = []
    /// O documento tem texto selecionado.
    private(set) var hasTextSelection = false
    /// Os destaques pintados que a seleção do documento toca.
    private(set) var selectionTargets: Set<UUID> = []
    /// A linha marcada na aba (clique), que a tecla Apagar remove.
    private(set) var selectedEntry: UUID?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var commands: PDFHighlightCommands?
    @ObservationIgnored private var owner: ObjectIdentifier?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Dá para destacar (ou trocar a cor do que a seleção toca).
    var canApply: Bool { commands != nil && (hasTextSelection || !selectionTargets.isEmpty) }

    /// Dá para tirar o destaque que a seleção toca.
    var canRemove: Bool { commands != nil && !selectionTargets.isEmpty }

    /// Só as quatro cores oferecidas; qualquer outra coisa gravada volta ao amarelo.
    var lastColor: StickyColor {
        get {
            defaults.string(forKey: Self.colorKey).flatMap(StickyColor.init(rawValue:))
                .flatMap { PDFHighlightGeometry.choices.contains($0) ? $0 : nil } ?? .yellow
        }
        set { defaults.set(newValue.rawValue, forKey: Self.colorKey) }
    }

    // MARK: Documento

    func attach(_ commands: PDFHighlightCommands, owner: AnyObject) {
        self.commands = commands
        self.owner = ObjectIdentifier(owner)
    }

    /// A página saiu: a lista e a seleção eram dela. A saída de um PDF antigo não apaga o que o novo já entregou.
    func detach(owner: AnyObject) {
        guard self.owner == ObjectIdentifier(owner) else { return }
        commands = nil
        self.owner = nil
        publish([])
        setSelection(hasText: false, targets: [])
    }

    func publish(_ entries: [ReadingHighlightEntry]) {
        if self.entries != entries { self.entries = entries }
        if let selectedEntry, !entries.contains(where: { $0.id == selectedEntry }) { self.selectedEntry = nil }
    }

    func setSelection(hasText: Bool, targets: Set<UUID>) {
        if hasTextSelection != hasText { hasTextSelection = hasText }
        if selectionTargets != targets { selectionTargets = targets }
    }

    // MARK: Ações

    /// Destaca a seleção (ou pinta os `targets`) com a cor; sem cor, a última escolhida. A cor escolhida vira a padrão.
    func apply(_ color: StickyColor? = nil, to targets: Set<UUID>? = nil) {
        let chosen = color ?? lastColor
        if color != nil { lastColor = chosen }
        commands?.apply(chosen, targets)
    }

    /// Tira os destaques que a seleção do documento toca.
    func removeSelectionTargets() {
        guard !selectionTargets.isEmpty else { return }
        commands?.remove(selectionTargets)
    }

    func remove(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        commands?.remove(ids)
    }

    /// Clique numa linha: marca a linha e, se o trecho foi achado, leva o PDF até ele.
    func select(_ id: UUID) {
        selectedEntry = id
        if entries.first(where: { $0.id == id })?.isLocated == true { commands?.show(id) }
    }

    /// Tecla Apagar na aba: tira o destaque da linha marcada.
    func removeSelectedEntry() {
        guard let selectedEntry else { return }
        remove([selectedEntry])
    }
}
