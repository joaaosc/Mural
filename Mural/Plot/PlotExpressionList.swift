import MuralKit
import NumberKit
import SwiftUI

/// As contas de um cartão de função, uma por linha, com o motivo quando uma delas não se lê.
struct PlotExpressionList: View {
    @Binding var plot: PlotSnapshot
    let onCommit: () -> Void

    @FocusState private var focused: Int?
    @State private var showsHelp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(plot.expressions.indices, id: \.self) { index in row(index) }
            HStack {
                Button("Adicionar Função", systemImage: "plus") {
                    plot.expressions.append("")
                    focused = plot.expressions.count - 1
                }
                .disabled(plot.expressions.count >= PlotSnapshot.maximumExpressions)
                .accessibilityIdentifier("plot-add")
                Spacer()
                Button("Como escrever", systemImage: "questionmark.circle") { showsHelp = true }
                    .popover(isPresented: $showsHelp) { PlotHelp() }
            }
            .buttonStyle(.borderless)
        }
        .onChange(of: focused) { onCommit() }
    }

    private func row(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Capsule().fill(CompleteChart.colors[index]).frame(width: 14, height: 4).accessibilityHidden(true)
                Text(verbatim: "y =").monospaced().accessibilityHidden(true)
                TextField("Função \(index + 1)", text: $plot[expression: index], prompt: Text(verbatim: "a*sin(b*x)"))
                    .monospaced()
                    .labelsHidden()
                    .autocorrectionDisabled()
                    .focused($focused, equals: index)
                    .onSubmit(onCommit)
                    .accessibilityIdentifier("plot-expression-\(index)")
                if plot.expressions.count > 1 {
                    Button("Remover Função \(index + 1)", systemImage: "minus.circle") {
                        focused = nil
                        plot.expressions.remove(at: index)
                        plot.updateControls()
                        onCommit()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            if let note = Self.note(plot.expressions[index]) {
                Text(note).font(.callout).foregroundStyle(.secondary).padding(.leading, 22)
            }
        }
    }

    /// O erro em palavras ou, sem erro, como foi lido um número que parece milhar.
    static func note(_ expression: String) -> String? {
        let parsed: MathExpression
        do throws(MathExpression.Failure) {
            parsed = try MathExpression(expression)
        } catch {
            return text(error)
        }
        let numbers = parsed.ambiguousNumbers
        guard !numbers.isEmpty else { return nil }
        let list = numbers.map { "\($0.text) = \($0.value.formatted())" }.joined(separator: "; ")
        return String(
            localized: "Lido como: \(list). Ponto e vírgula são decimais.",
            comment: "Nota embaixo de uma conta digitada com 1.000: ali o número vale 1, e não mil")
    }

    private static func text(_ failure: MathExpression.Failure) -> String? {
        switch failure {
        // O campo vazio já mostra o exemplo.
        case .empty: nil
        case .tooLong, .tooDeep:
            String(localized: "Conta longa demais", comment: "Por que uma função digitada não aparece no gráfico")
        case .incomplete:
            String(
                localized: "Falta um valor ou fechar um parêntese", comment: "Por que uma função digitada não aparece no gráfico")
        case .unexpected(let text):
            String(localized: "Não entendi “\(text)”", comment: "Por que uma função digitada não aparece no gráfico")
        case .numberTooSmall(let text):
            String(
                localized: "“\(text)” é pequeno demais para calcular",
                comment: "Por que uma função com um número minúsculo, como 1e-400, não aparece no gráfico")
        case .unknownFunction(let name):
            String(localized: "Não conheço a função “\(name)”", comment: "Por que uma função digitada não aparece no gráfico")
        case .missingParentheses(let function):
            String(
                localized: "Faltam os parênteses: \(function)(x)",
                comment: "Por que uma função digitada, como sin x, não aparece no gráfico")
        case .argumentCount(let function, let expected):
            String(
                localized: "\(function) pede \(expected) valores separados por ;",
                comment: "Por que uma função digitada não aparece no gráfico: max(1; 2) pede dois valores")
        }
    }
}

extension PlotSnapshot {
    /// Lê e grava uma conta com os controles acompanhando. O índice pode já não existir quando o campo removido se despede.
    fileprivate subscript(expression index: Int) -> String {
        get { expressions.indices.contains(index) ? expressions[index] : "" }
        set {
            guard expressions.indices.contains(index), expressions[index] != newValue, newValue.utf8.count <= MathExpression.maximumBytes
            else { return }
            expressions[index] = newValue
            updateControls()
        }
    }
}
