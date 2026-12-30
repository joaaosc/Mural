import AppKit
import MuralKit
import SwiftUI

/// Pedido da folha "Adicionar links…": guarda a pasta e o ponto do mural de quando a folha abriu,
/// como `AppSourceRequest`, para que mudar a navegação não desvie os novos cartões.
struct AddLinksRequest: Identifiable {
    let id = UUID()
    let folderID: UUID?
    let anchor: BoardPoint?
}

/// Folha para colar ou arrastar vários endereços da web de uma vez e criar todos os cartões em um só lote.
///
/// Usa a mesma casca das demais folhas da barra de criação (`IntegrationSheetHeader`, tamanho redimensionável
/// `.integrationSheetSize()`), aceita colagem rica do Safari (preservando títulos e resumos via
/// `LinkPasteboardReader`), texto com múltiplos links (um por linha, lista ou Markdown) e arrasto de abas do
/// navegador. `Return` quebra linha no campo; `⌘↩` confirma o lote.
struct AddLinksSheet: View {
    let request: AddLinksRequest
    let onAdd: ([LinkDraft]) -> String?
    /// Origem da área de transferência no botão "Colar" (injetável nos testes para não tocar `.general`).
    let readPasteboard: () -> [LinkDraft]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var inputText = ""
    @State private var enrichments: [String: LinkDraft] = [:]
    @State private var parsed = WebLinkBatch.ParseResult()
    @State private var pasteFeedback: String?
    @State private var errorMessage: String?
    @State private var isDropTargeted = false
    @FocusState private var isEditorFocused: Bool

    init(
        request: AddLinksRequest,
        onAdd: @escaping ([LinkDraft]) -> String?,
        readPasteboard: @escaping () -> [LinkDraft] = { Self.draftsFromPasteboard(.general) }
    ) {
        self.request = request
        self.onAdd = onAdd
        self.readPasteboard = readPasteboard
    }

    /// Lê a área de transferência priorizando formatos ricos do Safari (que trazem título e resumo) e,
    /// sem eles, extrai todos os links presentes no texto simples.
    static func draftsFromPasteboard(_ pasteboard: NSPasteboard) -> [LinkDraft] {
        let rich = LinkPasteboardReader.drafts(from: pasteboard)
        if !rich.isEmpty { return rich }
        guard let text = pasteboard.string(forType: .string) else { return [] }
        // Sem teto de links: todos vão para o campo, e é lá que o excesso é cortado com aviso.
        // shortcut: só os primeiros 4 MB do texto colado são lidos, para a folha não travar; rever se alguém colar mais que isso.
        return WebLinkBatch.parse(text, limit: .max, maximumBytes: 4 << 20).drafts
    }

    /// Caminho legível exibido abaixo do título na prévia (host + caminho curto sem esquema).
    static func displayAddress(of url: URL) -> String {
        let host = WebLink.displayHost(of: url)
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return host }
        let path = components.path
        if path.isEmpty || path == "/" { return host }
        return host + path
    }

    private var canAdd: Bool { !parsed.drafts.isEmpty }

    private var addButtonTitle: String {
        let count = parsed.drafts.count
        if count <= 1 {
            return String(localized: "Adicionar link", comment: "Botão principal da folha Adicionar links com 0 ou 1 link pronto")
        }
        return String(
            localized: "Adicionar \(count) links",
            comment: "Botão principal da folha Adicionar links com vários links prontos; o valor é a quantidade")
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "link.badge.plus",
                title: String(localized: "Adicionar links", comment: "Título da folha para inserir vários links no mural"),
                subtitle: String(
                    localized: "Cole vários endereços de uma vez — um por linha, em lista ou arrastando abas do navegador.",
                    comment: "Subtítulo da folha para inserir vários links no mural")
            )
            Divider()

            VStack(alignment: .leading, spacing: 10) {
                editorArea
                if !inputText.isEmpty || pasteFeedback != nil {
                    statusBar
                }
                if !parsed.drafts.isEmpty {
                    recognizedList
                }
                if let errorMessage {
                    ErrorMessageLabel(errorMessage)
                        .font(.callout)
                        .accessibilityIdentifier("add-links-error")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dropDestination(for: URL.self) { urls, _ in
                handleDrop(urls)
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }

            Divider()
            footer
        }
        .integrationSheetSize(minWidth: 460, idealWidth: 560)
        .defaultFocus($isEditorFocused, true)
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            if !isEditorFocused { isEditorFocused = true }
        }
        .onChange(of: inputText) { _, _ in
            errorMessage = nil
            pasteFeedback = nil
            reparse()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("add-links-sheet")
    }

    // MARK: Campo de entrada multilinha

    private var editorArea: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $inputText)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .focused($isEditorFocused)
                .accessibilityLabel("Endereços dos links")
                .accessibilityIdentifier("add-links-input")

            if inputText.isEmpty {
                Text(
                    String(
                        localized: "https://exemplo.com\nhttps://outro-site.com",
                        comment: "Exemplo de múltiplos links na caixa de texto da folha Adicionar links")
                )
                .font(.body)
                .foregroundStyle(contrast == .increased ? .secondary : .tertiary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 112, maxHeight: parsed.drafts.isEmpty ? .infinity : 168)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isDropTargeted
                        ? Color.accentColor
                        : Color.secondary.opacity(contrast == .increased ? 0.55 : 0.28),
                    lineWidth: isDropTargeted ? 1.5 : 1
                )
                .allowsHitTesting(false)
        }
    }

    // MARK: Resumo e prévia viva dos links reconhecidos

    private var statusBar: some View {
        HStack(spacing: 8) {
            Text(statusSummary)
                .font(.callout)
                .foregroundStyle(contrast == .increased ? .primary : .secondary)
                .lineLimit(2)
                .accessibilityIdentifier("add-links-status")
            Spacer(minLength: 0)
            if !inputText.isEmpty {
                Button("Limpar") {
                    inputText = ""
                    enrichments = [:]
                    pasteFeedback = nil
                    errorMessage = nil
                    reparse()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .accessibilityIdentifier("add-links-clear")
            }
        }
    }

    private var statusSummary: String {
        if let pasteFeedback, parsed.drafts.isEmpty {
            return pasteFeedback
        }
        let count = parsed.drafts.count
        var parts: [String] = []
        if count == 0 {
            parts.append(
                String(
                    localized: "Nenhum endereço da web reconhecido (use https:// ou www.).",
                    comment: "Aviso na folha Adicionar links quando o texto digitado não contém endereços válidos"))
        } else if count == 1 {
            parts.append(String(localized: "1 link pronto", comment: "Contagem de links prontos na folha Adicionar links (singular)"))
        } else {
            parts.append(
                String(
                    localized: "\(count) links prontos",
                    comment: "Contagem de links prontos na folha Adicionar links (plural); o valor é a quantidade"))
        }
        if parsed.duplicateCount == 1 {
            parts.append(String(localized: "1 repetido ignorado", comment: "Aviso de link duplicado ignorado na folha Adicionar links"))
        } else if parsed.duplicateCount > 1 {
            parts.append(
                String(
                    localized: "\(parsed.duplicateCount) repetidos ignorados",
                    comment: "Aviso de links duplicados ignorados na folha Adicionar links; o valor é a quantidade"))
        }
        if parsed.exceededLimit {
            parts.append(
                String(
                    localized: "limite de \(WebLinkBatch.maximumLinks) por vez",
                    comment: "Aviso quando a colagem excede o teto de links por lote; o valor é o teto"))
        }
        if parsed.inputTruncated {
            parts.append(
                String(
                    localized: "o fim do texto ficou de fora",
                    comment: "Aviso na folha Adicionar links quando o texto colado é maior do que ela lê de uma vez"))
        }
        if let pasteFeedback {
            parts.append(pasteFeedback)
        }
        return parts.joined(separator: " · ")
    }

    private var recognizedList: some View {
        let rows = parsed.drafts.map { RecognizedLinkRow(draft: $0) }
        return ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(rows) { row in
                    AddLinksPreviewRow(row: row) {
                        removeLink(dedupeKey: row.id)
                    }
                }
            }
            .padding(6)
        }
        .frame(minHeight: 88, maxHeight: .infinity)
        .background(Color.primary.opacity(contrast == .increased ? 0.06 : 0.03), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.secondary.opacity(contrast == .increased ? 0.35 : 0.14), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("add-links-preview")
    }

    // MARK: Rodapé

    private var footer: some View {
        HStack {
            Button(action: pasteFromClipboard) {
                Label(
                    String(localized: "Colar", comment: "Botão para colar links da área de transferência na folha Adicionar links"),
                    systemImage: "doc.on.clipboard")
            }
            .help(
                String(
                    localized: "Colar links da área de transferência preservando títulos do Safari",
                    comment: "Dica do botão Colar na folha Adicionar links")
            )
            .accessibilityIdentifier("add-links-paste")

            Spacer()

            Button("Cancelar", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)

            // Return quebra linha no campo multilinha; ⌘↩ confirma o lote inteiro.
            Button(addButtonTitle, action: confirm)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canAdd)
                .help(
                    canAdd
                        ? String(
                            localized: "Adicionar os links ao mural (⌘↩)",
                            comment: "Dica do botão principal da folha Adicionar links quando há links prontos")
                        : String(
                            localized: "Cole ou digite ao menos um endereço da web (https://…).",
                            comment: "Dica do botão principal da folha Adicionar links quando ainda não há links válidos")
                )
                .accessibilityIdentifier("add-links-confirm")
        }
        .padding(12)
    }

    // MARK: Ações

    private func reparse() {
        parsed = WebLinkBatch.parse(inputText, enrichments: enrichments)
    }

    private func pasteFromClipboard() {
        errorMessage = nil
        let incoming = readPasteboard()
        guard !incoming.isEmpty else {
            pasteFeedback = String(
                localized: "Nenhum link na área de transferência.",
                comment: "Aviso ao clicar em Colar na folha Adicionar links sem nenhum endereço web copiado")
            return
        }
        appendDrafts(incoming)
    }

    private func handleDrop(_ urls: [URL]) -> Bool {
        errorMessage = nil
        let drafts = urls.filter(WebLink.isCredentialFreeWebAddress).map { LinkDraft(url: $0) }
        guard !drafts.isEmpty else {
            pasteFeedback = String(
                localized: "Solte endereços da web (https://…).",
                comment: "Aviso ao arrastar algo que não é um endereço da web na folha Adicionar links")
            return false
        }
        appendDrafts(drafts)
        return true
    }

    private func appendDrafts(_ incoming: [LinkDraft]) {
        let merged = WebLinkBatch.appending(incoming, to: inputText, enrichments: enrichments)
        enrichments = merged.enrichments
        inputText = merged.text
        reparse()
        if merged.addedCount == 0, merged.alreadyPresentCount > 0 {
            pasteFeedback =
                merged.alreadyPresentCount == 1
                ? String(localized: "Este link já está na lista.", comment: "Aviso ao colar um link que já estava na folha Adicionar links")
                : String(
                    localized: "Estes links já estão na lista.",
                    comment: "Aviso ao colar vários links que já estavam na folha Adicionar links")
        } else {
            pasteFeedback = nil
        }
    }

    private func removeLink(dedupeKey: String) {
        pasteFeedback = nil
        enrichments.removeValue(forKey: dedupeKey)
        inputText = WebLinkBatch.removing(dedupeKey: dedupeKey, from: inputText)
        reparse()
    }

    private func confirm() {
        guard !parsed.drafts.isEmpty else { return }
        if let message = onAdd(parsed.drafts) {
            errorMessage = message
            return
        }
        dismiss()
    }
}

/// Linha imutável da prévia de links reconhecidos (uma única view raiz por elemento no `LazyVStack`).
private struct RecognizedLinkRow: Identifiable {
    let id: String
    let title: String
    let address: String
    let showsSeparateTitle: Bool

    init(draft: LinkDraft) {
        id = WebLink.dedupeKey(for: draft.url)
        address = AddLinksSheet.displayAddress(of: draft.url)
        let trimmedTitle = draft.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedTitle.isEmpty {
            title = trimmedTitle
            showsSeparateTitle = true
        } else {
            title = WebLink.displayHost(of: draft.url)
            showsSeparateTitle = false
        }
    }
}

private struct AddLinksPreviewRow: View {
    let row: RecognizedLinkRow
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(row.showsSeparateTitle ? row.title : row.address)
                    .font(.callout.weight(row.showsSeparateTitle ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(row.showsSeparateTitle ? row.address : "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .opacity(row.showsSeparateTitle ? 1 : 0)
                    .frame(height: row.showsSeparateTitle ? nil : 0)
                    .accessibilityHidden(!row.showsSeparateTitle)
            }

            Spacer(minLength: 4)

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remover da lista", comment: "Dica do botão de remover um link na folha Adicionar links"))
            .accessibilityLabel(
                String(
                    localized: "Remover \(row.title)",
                    comment: "Rótulo acessível do botão de remover um link específico na folha Adicionar links; o valor é o título ou site")
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

#if DEBUG
#Preview("Adicionar links, claro") {
    AddLinksSheet(request: AddLinksRequest(folderID: nil, anchor: nil), onAdd: { _ in nil })
        .preferredColorScheme(.light)
}

#Preview("Adicionar links, escuro") {
    AddLinksSheet(request: AddLinksRequest(folderID: nil, anchor: nil), onAdd: { _ in nil })
        .preferredColorScheme(.dark)
}
#endif
