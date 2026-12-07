import MuralKit
import SwiftUI

/// Uma linha da aba "Destaques": a cor, a página e o trecho marcado. O menu de contexto troca a cor e remove.
struct ReadingHighlightRow: View {
    let entry: ReadingHighlightEntry
    let isSelected: Bool
    let identifier: String
    let highlights: ReadingHighlights
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(Color(nsColor: PDFHighlightGeometry.swatch(entry.highlight.color)))
                    .frame(width: 8, height: 8)
                    .padding(.top, 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Página \(entry.pageLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(snippet)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(entry.isLocated ? .primary : .secondary)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 8), tinted: true, opacity: 0.18) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Picker("Cor do Destaque", selection: colorBinding) {
                ForEach(PDFHighlightGeometry.choices, id: \.self) { color in
                    Text(color.displayName).tag(color)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Remover Destaque", systemImage: "trash") { highlights.remove([entry.id]) }
        }
        // Texto e estado no RÓTULO de um elemento só (o valor de elemento que não é controle não chega ao XCUITest).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityText(for: entry, isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }

    /// O trecho numa linha só: as quebras do PDF viram espaço.
    private var snippet: String { Self.snippet(of: entry) }

    private static func snippet(of entry: ReadingHighlightEntry) -> String {
        entry.highlight.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A marca do menu fica na cor atual; escolher outra pinta o destaque (e vira a cor padrão).
    private var colorBinding: Binding<StickyColor> {
        Binding(get: { entry.highlight.color }, set: { highlights.apply($0, to: [entry.id]) })
    }

    /// O estado vai no RÓTULO (o traço de seleção sozinho não chega ao teste de interface), como no `QuickOpenRow`.
    static func accessibilityText(for entry: ReadingHighlightEntry, isSelected: Bool) -> String {
        let page = entry.pageLabel
        let color = entry.highlight.color.displayName.lowercased()
        let text = snippet(of: entry)
        switch (entry.isLocated, isSelected) {
        case (true, false):
            return String(
                localized: "Página \(page), \(color): \(text)",
                comment: "Fala de um destaque do PDF. Valores: página, cor e trecho destacado.")
        case (true, true):
            return String(
                localized: "Página \(page), \(color), selecionado: \(text)",
                comment: "Fala de um destaque selecionado do PDF. Valores: página, cor e trecho destacado.")
        case (false, false):
            return String(
                localized: "Página \(page), \(color), não localizado: \(text)",
                comment: "Fala de um destaque não localizado no PDF. Valores: página, cor e trecho destacado.")
        case (false, true):
            return String(
                localized: "Página \(page), \(color), não localizado, selecionado: \(text)",
                comment: "Fala de um destaque não localizado e selecionado no PDF. Valores: página, cor e trecho destacado.")
        }
    }
}
