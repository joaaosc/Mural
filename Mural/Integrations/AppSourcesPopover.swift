import SwiftUI

/// Lista dos apps da Apple de onde se pode trazer conteúdo. Abre pelo botão "Apps…" da barra de criação.
struct AppSourcesPopover: View {
    var catalog: AppleAppCatalog = .shared
    let onSelect: (AppleApp) -> Void

    @State private var hovered: AppleApp?

    var body: some View {
        VStack(spacing: 2) {
            ForEach(AppleApp.allCases) { app in
                row(app)
            }
        }
        .padding(6)
        .frame(width: 280)
    }

    private func row(_ app: AppleApp) -> some View {
        let installed = catalog.isInstalled(app)
        let name = catalog.displayName(for: app)
        let detail = installed ? app.pickerHint : "Não instalado"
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
            .panelRowHighlight(isSelected: installed && hovered == app)
        }
        .buttonStyle(.plain)
        .disabled(!installed)
        .onHover { inside in
            if inside { hovered = app } else if hovered == app { hovered = nil }
        }
        .accessibilityLabel("\(name), \(installed ? app.pickerHint.lowercasedFirst : "não instalado")")
        .accessibilityIdentifier("create-app-\(app.rawValue)")
    }
}

private extension String {
    /// "Arrastar ou colar uma nota" → "arrastar ou colar uma nota", para a frase falada depois do nome.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

#if DEBUG
#Preview {
    AppSourcesPopover(onSelect: { _ in })
}
#endif
