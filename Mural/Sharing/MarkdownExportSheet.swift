import MuralEditorKit
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// A seleção é independente da seleção do mural. O painel salva exatamente as saídas mostradas na prévia.
struct MarkdownExportSheet: View {
    let session: BoardWindowSession
    let model: BoardModel
    let onExport: ([BoardWindowSession.MarkdownFile]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var notes: [BoardItem] = []
    @State private var selected: Set<UUID> = []
    @State private var focus: UUID?
    @State private var query = ""
    @State private var mode = MarkdownEditorMode.formatted
    @State private var combined = false
    @State private var prepared: [UUID: NoteMarkdownOutput] = [:]

    private var filtered: [BoardItem] {
        guard !query.isEmpty else { return notes }
        return notes.filter { $0.title.localizedStandardContains(query) || $0.text?.localizedStandardContains(query) == true }
    }

    private var chosen: [BoardItem] { notes.filter { selected.contains($0.id) } }

    private var includesPersonalCards: Bool {
        chosen.contains { item in
            item.embeddedCards.contains { attachment in
                switch attachment.card {
                case .contact, .reminder: true
                default: false
                }
            }
        }
    }

    private var files: [BoardWindowSession.MarkdownFile] {
        let outputs = chosen.compactMap { item in
            prepared[item.id].map { (name: BoardWindowSession.exportName(for: item), output: $0) }
        }
        guard outputs.count == selected.count else { return [] }
        if combined && outputs.count > 1 {
            return [(session.markdownBatchName, NoteMarkdownFile.combined(outputs.map(\.output)))]
        }
        return outputs
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Exportar Markdown").font(.title2.bold())
                Spacer()
                MarkdownModePicker(mode: $mode, identifier: "markdown-export-mode")
            }
            HSplitView {
                selection.frame(minWidth: 230, idealWidth: 270, maxWidth: 400)
                preview.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
            }
            if includesPersonalCards {
                Text("Contatos incluem só o nome. Lembretes incluem só o título e o estado de conclusão.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                if selected.count > 1 {
                    Toggle("Reunir em um único documento", isOn: $combined)
                        .toggleStyle(.checkbox)
                }
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Exportar…") {
                    onExport(files)
                    dismiss()
                }
                .disabled(files.isEmpty || files.contains { $0.output.hasUnresolvedAttachments })
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("markdown-export-save")
            }
        }
        .padding(20)
        .frame(minWidth: 660, idealWidth: 860, maxWidth: .infinity, minHeight: 420, idealHeight: 560, maxHeight: .infinity)
        .presentationSizing(.fitted)
        .onAppear {
            notes = session.markdownCandidates
            selected = Set(session.noteExportTargetIDs).intersection(notes.map(\.id))
            focus = chosen.first?.id
        }
        .task(id: selected) {
            for item in chosen where prepared[item.id] == nil {
                guard !Task.isCancelled else { return }
                var output = NoteMarkdownFile.output(for: item, model: model, includingImages: true)
                guard !Task.isCancelled else { return }
                if await NoteMarkdownFile.hasMissingImages(output.images) { output.hasUnresolvedAttachments = true }
                guard !Task.isCancelled else { return }
                prepared[item.id] = output
            }
        }
    }

    private var selection: some View {
        VStack(alignment: .leading) {
            TextField("Buscar notas", text: $query)
                .textFieldStyle(.bordered)
                .textInputBorderShape(.roundedRectangle)
                .accessibilityLabel("Buscar notas")
            HStack {
                Button("Selecionar tudo") { selected.formUnion(filtered.map(\.id)) }
                    .disabled(filtered.isEmpty || filtered.allSatisfy { selected.contains($0.id) })
                Button("Limpar seleção") { selected.removeAll() }
                    .disabled(selected.isEmpty)
            }
            List(filtered) { item in
                Toggle(
                    isOn: Binding(
                        get: { selected.contains(item.id) },
                        set: { include in
                            if include {
                                selected.insert(item.id)
                                focus = item.id
                            } else {
                                selected.remove(item.id)
                            }
                        }
                    )
                ) {
                    Text(BoardWindowSession.exportName(for: item)).lineLimit(2)
                }
                .toggleStyle(.checkbox)
            }
            .overlay {
                if !query.isEmpty && filtered.isEmpty { ContentUnavailableView.search(text: query) }
            }
            Text("Selecionadas: \(selected.count) de \(notes.count)").foregroundStyle(.secondary)
        }
        .padding(.trailing, 12)
    }

    @ViewBuilder private var preview: some View {
        if notes.isEmpty {
            ContentUnavailableView("Nenhuma nota de texto neste mural", systemImage: "text.document")
        } else if let missing = chosen.first(where: { prepared[$0.id]?.hasUnresolvedAttachments == true }) {
            ContentUnavailableView {
                Label("Anexo indisponível", systemImage: "exclamationmark.triangle")
            } description: {
                Text(MarkdownAttachmentError(name: BoardWindowSession.exportName(for: missing)).errorDescription ?? "")
            }
        } else if let first = chosen.first {
            let current = chosen.first { $0.id == focus } ?? first
            let output = combined && selected.count > 1 ? files.first?.output : prepared[current.id]
            VStack {
                if !combined && selected.count > 1 {
                    Picker("Prévia", selection: Binding(get: { current.id }, set: { focus = $0 })) {
                        ForEach(chosen) { item in
                            Text(BoardWindowSession.exportName(for: item)).tag(item.id)
                        }
                    }
                }
                if let output {
                    document(output)
                    if !output.images.isEmpty {
                        Label("As imagens originais podem conter dados de localização.", systemImage: "photo.on.rectangle")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView("Preparando Markdown…").frame(maxHeight: .infinity)
                }
            }
            .padding(.leading, 12)
        } else {
            ContentUnavailableView("Selecione as notas para exportar", systemImage: "text.document")
        }
    }

    private func document(_ output: NoteMarkdownOutput) -> some View {
        ScrollView {
            VStack(alignment: .leading) {
                if mode == .formatted {
                    MarkdownPreview(text: output.text)
                        .stretchMarkdownStyle(.notePage)
                        .mathFontMetrics(.notePage(scale: 1))
                        .environment(\.openURL, OpenURLAction { _ in .discarded })
                        .stretchMarkdownImage { image in
                            if let url = output.images.first(where: { output.imagesFolderName + "/" + $0.lastPathComponent == image.source }
                            ) {
                                ThumbnailView(url: url, kind: .image, maxPixelSize: 1600, contentMode: .fit)
                                    .frame(height: 200)
                                    .accessibilityLabel(image.alt)
                            } else {
                                Label(image.alt, systemImage: "photo")
                            }
                        }
                } else {
                    Text(verbatim: output.text).font(.body.monospaced())
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.background, in: .rect(cornerRadius: 8))
        .accessibilityIdentifier("markdown-export-preview")
    }
}
