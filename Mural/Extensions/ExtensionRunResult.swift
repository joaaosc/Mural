import MuralExtensions
import SwiftUI

/// Resultado da execução: a nuvem (decorativa) e, como alternativa em texto, a lista de palavras; depois, guardar ou descartar.
struct ExtensionRunResult: View {
    @Bindable var model: MuralExtensionRunModel

    var body: some View {
        if !model.words.isEmpty {
            ScrollView([.horizontal, .vertical]) { WordCloudImage(words: model.words) }
                .frame(minHeight: 160, maxHeight: 240)
                .accessibilityHidden(true)
            DisclosureGroup("^[\(model.words.count) palavra](inflect: true)") {
                ForEach(model.words, id: \.word) { word in
                    LabeledContent(word.word, value: word.weight, format: .number)
                }
            }
            .accessibilityIdentifier("extensions-run-result-list")
        }
        if let note = model.note {
            Text(note).textSelection(.enabled).accessibilityIdentifier("extensions-run-result-note")
        }
        if let session = model.resultSession, model.hasResult {
            HStack {
                Button("Guardar no mural “\(session.title)”", systemImage: "square.and.arrow.down", action: save)
                    .disabled(model.saving || model.savedMessage != nil)
                    .accessibilityIdentifier("extensions-run-save")
                Button("Descartar", systemImage: "trash", role: .destructive, action: model.discardResult)
                    .disabled(model.saving)
                    .accessibilityIdentifier("extensions-run-discard")
            }
        }
        if let saved = model.savedMessage {
            Label(saved, systemImage: "checkmark").accessibilityIdentifier("extensions-run-saved")
        }
    }

    private func save() {
        Task { await model.save() }
    }
}
