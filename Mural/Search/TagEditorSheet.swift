import MuralKit
import MuralSearch
import SwiftUI

/// Folha para editar as etiquetas com nome de um cartão: lista as atuais, acrescenta novas (com sugestões do que já existe
/// nos murais) e dá cor a cada uma pelo menu de contexto.
struct TagEditorSheet: View {
    let title: String
    @Binding var tags: [String]
    let catalog: [TagSummary]
    let colorFor: (String) -> TagColor?
    let onSetColor: (String, TagColor?) -> Void
    let onCancel: () -> Void
    let onSave: () -> Void

    @State private var draft = ""
    @FocusState private var isFieldFocused: Bool

    /// O rascunho já aparado e limpo; `nil` quando não há nada que acrescentar.
    private var normalizedDraft: String? {
        TagName.normalize([draft]).first
    }

    private var suggestions: [String] {
        Self.suggestions(for: draft, in: catalog, excluding: tags)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Etiquetas de “\(title)”", comment: "Título da folha de etiquetas: o valor é o nome do cartão")
                .font(.headline)
            currentTags
            HStack {
                TextField("Nova etiqueta", text: $draft)
                    .textFieldStyle(.bordered)
                    .textInputBorderShape(.roundedRectangle)
                    .focused($isFieldFocused)
                    .accessibilityIdentifier("tag-editor-field")
                    .onSubmit(submit)
                Button("Adicionar", action: add)
                    .disabled(normalizedDraft == nil)
                    .accessibilityIdentifier("tag-editor-add")
            }
            if !suggestions.isEmpty {
                suggestionRow
            }
            Text("Return acrescenta a etiqueta; com o campo vazio, salva. Clique com o botão direito numa etiqueta para dar cor.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                // Sem `.defaultAction`: o Return é do campo (acrescenta ou, vazio, salva); os dois juntos fariam duas coisas.
                Button("Salvar") {
                    // O que está no campo e não foi acrescentado (sem Return) entra antes de gravar, em vez de se perder.
                    // O `onSave` roda no turno seguinte: a lista nova já chegou ao dono do estado.
                    if normalizedDraft != nil {
                        add()
                        Task { onSave() }
                    } else {
                        onSave()
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("tag-editor-save")
            }
        }
        .padding(24)
        .frame(width: 400)
        // Sem identificador no contêiner: no macOS ele se propaga a todos os controles e apaga os deles (`tag-editor-*`).
        .onAppear { isFieldFocused = true }
    }

    @ViewBuilder
    private var currentTags: some View {
        if tags.isEmpty {
            Text("Nenhuma etiqueta ainda.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(tags, id: \.self) { name in
                    TagChip(
                        name: name,
                        color: colorFor(name),
                        onSetColor: { onSetColor(name, $0) },
                        onRemove: { tags.removeAll { $0 == name } })
                }
            }
        }
    }

    private var suggestionRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(suggestions, id: \.self) { name in
                    Button(name) {
                        draft = name
                        add()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("tag-editor-suggestion-\(name)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    /// Return no campo: com texto acrescenta; vazio, salva a folha.
    private func submit() {
        if normalizedDraft == nil && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onSave()
        } else {
            add()
        }
    }

    /// A normalização descarta repetida e vazia e corta em 20; se a lista não cresceu, só limpa o campo.
    private func add() {
        tags = TagName.normalize(tags + [draft])
        draft = ""
        isFieldFocused = true
    }

    /// Nomes do catálogo que começam com o que foi digitado (sem maiúsculas nem acentos), fora os já presentes. Com o campo
    /// vazio, os mais usados.
    static func suggestions(for draft: String, in catalog: [TagSummary], excluding tags: [String], limit: Int = 6) -> [String] {
        let present = Set(tags.map(TagName.key))
        let prefix = TagName.key(draft.trimmingCharacters(in: .whitespacesAndNewlines))
        let matches = catalog.filter { summary in
            !present.contains(TagName.key(summary.name)) && TagName.key(summary.name).hasPrefix(prefix)
        }
        let ordered = prefix.isEmpty ? matches.sorted { $0.count > $1.count } : matches
        return ordered.prefix(limit).map(\.name)
    }
}

/// Cápsula de uma etiqueta: ponto de cor, nome e botão de remover; o menu de contexto troca a cor.
private struct TagChip: View {
    let name: String
    let color: TagColor?
    let onSetColor: (TagColor?) -> Void
    let onRemove: () -> Void

    private var colorBinding: Binding<TagColor?> {
        Binding(get: { color }, set: { onSetColor($0) })
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color?.color ?? Color.secondary.opacity(0.3))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(name)
                .lineLimit(1)
            Button("Remover \(name)", systemImage: "xmark.circle.fill", action: onRemove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("tag-editor-remove-\(name)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(.fill.quaternary))
        .accessibilityIdentifier("tag-editor-chip-\(name)")
        .contextMenu {
            Picker("Cor", selection: colorBinding) {
                ForEach(TagColor.allCases) { tagColor in
                    Label(tagColor.displayName, systemImage: tagColor.symbolName)
                        .tint(tagColor.color)
                        .tag(Optional(tagColor))
                }
            }
            .pickerStyle(.palette)
            Button("Sem cor") { onSetColor(nil) }
        }
    }
}
