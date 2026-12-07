import SwiftUI

/// Lista dos apps da Apple de onde se pode trazer conteúdo. Abre pelo botão "Apps…" da barra de criação.
struct AppSourcesPopover: View {
    var catalog: AppleAppCatalog = .shared
    let onSelect: (AppleApp) -> Void

    /// Linha em destaque: a do ponteiro ou a do teclado (mesmo realce).
    @State private var highlighted: AppleApp?
    @FocusState private var isFocused: Bool

    /// Próxima linha habilitada a partir de `index` (sem dar a volta); sem índice, a primeira (↓) ou a última (↑).
    static func nextEnabledIndex(from index: Int?, step: Int, enabled: [Bool]) -> Int? {
        let indices = enabled.indices.filter { enabled[$0] }
        guard let first = indices.first, let last = indices.last else { return nil }
        guard let index else { return step > 0 ? first : last }
        let next = step > 0 ? indices.first { $0 > index } : indices.last { $0 < index }
        return next ?? (indices.contains(index) ? index : (step > 0 ? first : last))
    }

    private var enabledFlags: [Bool] { AppleApp.creationSources.map { catalog.isInstalled($0) } }

    private func move(_ step: Int) {
        let apps = AppleApp.creationSources
        let current = highlighted.flatMap { apps.firstIndex(of: $0) }
        highlighted = Self.nextEnabledIndex(from: current, step: step, enabled: enabledFlags).map { apps[$0] }
    }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(AppleApp.creationSources) { app in
                row(app)
            }
        }
        .padding(6)
        .frame(width: 280)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onAppear {
            isFocused = true
            highlighted = Self.nextEnabledIndex(from: nil, step: 1, enabled: enabledFlags).map { AppleApp.creationSources[$0] }
        }
        .onKeyPress(.downArrow) {
            move(1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            move(-1)
            return .handled
        }
        .onKeyPress(.return) {
            guard let app = highlighted, catalog.isInstalled(app) else { return .ignored }
            onSelect(app)
            return .handled
        }
    }

    private func row(_ app: AppleApp) -> some View {
        let installed = catalog.isInstalled(app)
        let name = catalog.displayName(for: app)
        let detail = installed ? app.pickerHint : String(localized: "Não instalado", comment: "Estado de um app que não está instalado")
        return Button {
            onSelect(app)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: app.symbol)
                    .font(.system(size: 16))
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.body)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(.rect)
            .panelRowHighlight(isSelected: installed && highlighted == app)
        }
        .buttonStyle(.plain)
        .disabled(!installed)
        .onHover { inside in
            if inside { highlighted = app } else if highlighted == app { highlighted = nil }
        }
        .help(app.helpText)
        .accessibilityLabel(
            installed
                ? String(
                    localized: "\(name), \(app.pickerHint.lowercasedFirst)",
                    comment: "Rótulo falado de um app disponível; valores: nome do app e ação de importação")
                : String(localized: "\(name), não instalado", comment: "Rótulo falado de um app ausente; valor: nome do app")
        )
        .accessibilityIdentifier("create-app-\(app.rawValue)")
    }
}

extension String {
    /// "Arrastar ou colar uma nota" → "arrastar ou colar uma nota", para a frase falada depois do nome.
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

#if DEBUG
#Preview {
    AppSourcesPopover(onSelect: { _ in })
}
#endif
