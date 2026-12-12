import Foundation
import SwiftUI

/// O campo numérico ao lado de um controle deslizante do tema próprio: mostra o valor com a unidade ("184°", "35%") e
/// aceita um número digitado, para quem quer um valor exato que o controle, curto, não acerta. O texto só vale ao
/// confirmar (Return ou sair do campo): aí o número é arredondado, preso à faixa do controle e reescrito já ajustado;
/// texto que não é número devolve o valor que estava.
struct CustomThemeValueField: View {
    /// O que o campo guarda, para o VoiceOver ("Matiz em graus").
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Quantas unidades do campo valem 1 no valor: 1 para graus, 100 para por cento.
    let scale: Double
    /// O sinal depois do número ("°" ou "%").
    let unit: String
    let identifier: String

    @State private var text = ""
    /// O foco mora na mesma view do campo: sair dele confirma o que foi digitado.
    @FocusState private var isFocused: Bool

    /// Largura para os quatro caracteres do maior valor ("359°", "100%"): o tamanho do campo diz quanto cabe nele.
    private static let width: CGFloat = 52

    var body: some View {
        TextField(title, text: $text)
            // Num formulário (Ajustes) o título do campo aparecia em cima dele, cortado; o rótulo da linha já o apresenta.
            .labelsHidden()
            .textFieldStyle(.bordered)
            .textInputBorderShape(.roundedRectangle)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: Self.width)
            .focused($isFocused)
            .onSubmit { commit() }
            .onChange(of: isFocused) { if !isFocused { commit() } }
            // O valor muda por fora do campo (controle deslizante, roda, outro editor): o texto acompanha.
            .onChange(of: value, initial: true) { text = Self.shown(value, scale: scale, unit: unit) }
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
    }

    private func commit() {
        let current = Self.shown(value, scale: scale, unit: unit)
        // Só escreve quando o número inteiro mudou: passar pelo campo com Tab não conta como ajuste.
        if let typed = Self.value(typed: text, scale: scale, unit: unit, in: range),
            Self.shown(typed, scale: scale, unit: unit) != current
        {
            value = typed
        }
        // Reescreve sempre: o número pode ter sido preso à faixa sem o valor mudar, ou o texto não era número.
        text = Self.shown(value, scale: scale, unit: unit)
    }

    /// O texto do campo para um valor: o número inteiro e a unidade ("35%").
    static func shown(_ value: Double, scale: Double, unit: String) -> String {
        Int((value * scale).rounded()).formatted() + unit
    }

    /// O valor que um texto digitado dá: aceita o número com ou sem a unidade, na escrita do idioma (vírgula decimal),
    /// arredonda para a unidade inteira do campo e prende à faixa. `nil` quando o texto não é um número.
    static func value(
        typed text: String, scale: Double, unit: String, in range: ClosedRange<Double>, locale: Locale = .current
    ) -> Double? {
        let digits = text.replacing(unit, with: "").trimmingCharacters(in: .whitespaces)
        guard let number = try? Double(digits, format: .number.locale(locale)), number.isFinite else { return nil }
        return min(max(number.rounded() / scale, range.lowerBound), range.upperBound)
    }
}
