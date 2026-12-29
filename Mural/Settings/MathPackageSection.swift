import SwiftUI

/// O que o pacote de gráficos libera, na aba Extensões, e a compra para quem ainda não o tem.
struct MathPackageSection: View {
    let purchases: AppPurchases
    let isUnlocked: Bool
    /// Falso quando o Mac proíbe compras: a explicação fica, a oferta não.
    let canPay: Bool

    var body: some View {
        Section {
            LabeledContent {
                if isUnlocked { Label("Liberado", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary) }
            } label: {
                // Nome de produto: igual em todos os idiomas.
                Text(verbatim: "MathPackage").font(.headline)
                Text("Dado, gráfico e função vivos no mesmo mural.")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("extensions-mathpackage")
            feature(
                "Gráfico completo", "Dispersão, área, histograma, várias séries, margem de erro e escala logarítmica.",
                symbol: "chart.dots.scatter")
            feature(
                "Tendência", "Reta, polinômio, exponencial, potência e logaritmo, com a equação e o R².",
                symbol: "chart.line.uptrend.xyaxis")
            feature("Função com controles", "Digite a sin(b x) e arraste a e b para ver a curva mudar.", symbol: "function")
            feature("Totais", "Soma, média, mediana e desvio padrão de cada coluna.", symbol: "sum")
            feature("Figura para entregar", "PDF nítido em qualquer tamanho e PNG de alta resolução.", symbol: "richtext.page")
            if !isUnlocked, canPay { PurchaseOffer(product: .mathPackage, purchases: purchases, id: "extensions-mathpackage") }
        } footer: {
            Text("Ver, copiar e ler os valores do que já está no mural é sempre gratuito.")
        }
    }

    private func feature(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, symbol: String) -> some View {
        Label {
            Text(title)
            Text(detail).font(.callout).foregroundStyle(.secondary)
        } icon: {
            // Os símbolos têm larguras diferentes, e o texto ao lado sairia desalinhado.
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 24)
        }
    }
}
