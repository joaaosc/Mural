import MuralKit
import SwiftUI

/// Escolhe como a figura sai, com ela ao lado no tamanho em que vai aparecer.
struct FigureExportSheet: View {
    let item: BoardItem
    let onCancel: () -> Void
    let onCopy: (FigureOptions) -> Void
    let onExport: (FigureOptions) -> Void

    @State private var options = FigureOptions()

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "photo.on.rectangle",
                title: String(localized: "Exportar Figura", comment: "Título da folha que exporta um gráfico"),
                subtitle: item.title.isEmpty ? item.kind.creationTitle : item.title)
            Divider()
            HStack(spacing: 0) {
                form.frame(width: 340)
                Divider()
                ViewThatFits {
                    preview
                    // O slide não cabe na folha: encolhido só na prévia.
                    preview.scaleEffect(0.5).frame(width: options.size.points.width / 2, height: options.size.points.height / 2)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Exportar…"), addID: "figure-export", canAdd: true, onCancel: onCancel,
                onAdd: { onExport(options) }
            ) {
                Button("Copiar") { onCopy(options) }.accessibilityIdentifier("figure-copy")
            }
        }
        .integrationSheetSize(minWidth: 860, idealWidth: 900)
        .accessibilityIdentifier("figure-sheet")
    }

    private var preview: some View {
        FigureRenderer.figure(of: item, options: options)
            .border(.separator)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Prévia da figura"))
    }

    private var form: some View {
        Form {
            Picker("Arquivo", selection: $options.format) {
                ForEach(FigureOptions.Format.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("figure-format")
            Picker("Tamanho", selection: $options.size) {
                ForEach(FigureOptions.Size.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("figure-size")
            Toggle("Mostrar título", isOn: $options.showsTitle)
            Toggle("Fundo transparente", isOn: $options.isTransparent)
        }
        .formStyle(.grouped)
    }
}

#if DEBUG
#Preview("Exportar figura", traits: .fixedLayout(width: 900, height: 460)) {
    FigureExportSheet(
        item: BoardItem(kind: .plot, title: "Onda", plot: .starter), onCancel: {}, onCopy: { _ in }, onExport: { _ in })
}
#endif
