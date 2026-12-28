import NumberKit
import SwiftUI

/// Um número opcional num formulário. Lido a cada letra: com `format:` o valor só chegaria ao sair do campo, e "Salvar" o perderia.
struct ChartNumberField: View {
    let title: LocalizedStringKey
    @Binding var value: Double?
    /// Os campos com um texto que não é número, para o formulário não salvar outra coisa no lugar.
    @Binding var invalid: Set<String>
    let id: String
    let onLeave: () -> Void

    @FocusState private var isFocused: Bool
    @State private var text: String

    init(
        _ title: LocalizedStringKey, value: Binding<Double?>, invalid: Binding<Set<String>>, id: String, onLeave: @escaping () -> Void = {}
    ) {
        self.title = title
        _value = value
        _invalid = invalid
        self.id = id
        self.onLeave = onLeave
        _text = State(initialValue: Self.text(value.wrappedValue))
    }

    private static func text(_ value: Double?) -> String {
        value?.formatted(.number.precision(.significantDigits(1...15)).grouping(.never)) ?? ""
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text("Automático"))
            .foregroundStyle(invalid.contains(id) ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .onChange(of: text) {
                value = Self.number(text)
                if value == nil, !text.trimmingCharacters(in: .whitespaces).isEmpty { invalid.insert(id) } else { invalid.remove(id) }
            }
            // O valor trocado por fora (desfazer) aparece; o que a pessoa digita, como "2," a caminho de "2,5", não é mexido.
            .onChange(of: value) {
                if Self.number(text) != value { text = Self.text(value) }
            }
            .focused($isFocused)
            .onChange(of: isFocused) { _, isFocused in if !isFocused { onLeave() } }
            .onDisappear { invalid.remove(id) }
            .accessibilityIdentifier(id)
    }

    /// Aceita vírgula ou ponto e uma conta, como `2,5` ou `pi/2`.
    static func number(_ text: String) -> Double? {
        guard let expression = try? MathExpression(text), expression.variables.isEmpty else { return nil }
        let number = expression.evaluate([])
        return number.isFinite ? number : nil
    }
}
