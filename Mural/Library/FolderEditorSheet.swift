import AppKit
import MuralKit
import SwiftUI

/// A folha de pasta de murais, igual para criar e para editar, no desenho do painel de pasta do Finder: prévia, nome, cor
/// ("Automática" segue a cor de destaque do sistema), símbolo ou emoji. Return confirma pelo botão principal e Esc cancela; não
/// há `.onSubmit` para a ação não disparar duas vezes.
struct FolderEditorSheet: View {
    let title: LocalizedStringKey
    let actionTitle: LocalizedStringKey
    let onCancel: () -> Void
    /// Recebe o nome como digitado (quem grava normaliza, e vazio vira "Pasta sem nome"), a cor e o ícone.
    let onConfirm: (String, TagColor?, BoardFolderIcon?) -> Void

    @State private var name: String
    @State private var color: TagColor?
    @State private var icon: BoardFolderIcon?
    @State private var emojiDraft: String
    @State private var showsEmojiField: Bool
    /// Cada toque em "Emoji…" soma 1; a `.task(id:)` abaixo roda depois que o campo existe e só então pede o foco.
    @State private var emojiRequests = 0
    @FocusState private var focus: Field?
    @ScaledMetric(relativeTo: .body) private var cellSize = 30.0
    /// Com "Diferenciar sem cor", cada cor da fileira leva o símbolo dela: a matiz sozinha não distingue as bolinhas.
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private enum Field { case name, emoji }

    init(
        title: LocalizedStringKey, actionTitle: LocalizedStringKey, name: String = "", color: TagColor? = nil,
        icon: BoardFolderIcon? = nil, onCancel: @escaping () -> Void,
        onConfirm: @escaping (String, TagColor?, BoardFolderIcon?) -> Void
    ) {
        self.title = title
        self.actionTitle = actionTitle
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _name = State(initialValue: name)
        _color = State(initialValue: color)
        _icon = State(initialValue: icon)
        if case .emoji(let text)? = icon {
            _emojiDraft = State(initialValue: text)
            _showsEmojiField = State(initialValue: true)
        } else {
            _emojiDraft = State(initialValue: "")
            _showsEmojiField = State(initialValue: false)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(title).font(.headline)
            FolderPreview(color: color, icon: icon)
            TextField("Nome da pasta", text: $name)
                .textFieldStyle(.bordered)
                .textInputBorderShape(.roundedRectangle)
                .focused($focus, equals: .name)
                .accessibilityIdentifier("folder-editor-name")
            colorRow
            symbolGrid
            footer
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle) { onConfirm(name, color, icon) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("folder-editor-confirm")
            }
        }
        .padding(24)
        .frame(width: 380)
        .defaultFocus($focus, .name)
        .onAppear { focus = .name }
        .onChange(of: emojiDraft) { _, draft in acceptEmoji(draft) }
        .task(id: emojiRequests) {
            guard emojiRequests > 0 else { return }
            // O campo acabou de entrar na árvore: foco e seletor no mesmo ciclo mandavam o emoji para o campo do nome.
            await Task.yield()
            focus = .emoji
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            NSApp.orderFrontCharacterPalette(nil)
        }
    }

    // MARK: Cor

    private var colorRow: some View {
        HStack(spacing: 10) {
            colorButton(nil)
            ForEach(TagColor.allCases) { colorButton($0) }
        }
        .accessibilityElement(children: .contain)
    }

    private func colorButton(_ choice: TagColor?) -> some View {
        let isSelected = color == choice
        let label =
            choice.map(\.displayName)
            ?? String(
                localized: "Automática (cor do sistema)",
                comment: "Primeira cor da folha de pasta: a pasta usa a cor de destaque dos Ajustes do Sistema")
        return Button {
            color = choice
        } label: {
            ZStack {
                Circle().fill(choice.folderColor).repaintsOnAccentChange()
                if choice == nil {
                    // "Sem cor": o círculo na cor do sistema cortado por uma barra, como a primeira bolinha do Finder.
                    Image(systemName: "slash.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                } else if let choice, differentiateWithoutColor {
                    Image(systemName: choice.symbolName)
                        .font(.system(size: 10, weight: .bold))
                        .glyphColor(on: choice.color)
                }
            }
            .frame(width: 20, height: 20)
            .padding(3)
            .overlay { Circle().strokeBorder(.primary, lineWidth: isSelected ? 2 : 0) }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(
            choice == nil
                ? String(
                    localized: "Cor do sistema", comment: "Dica da primeira cor da folha de pasta: a cor de destaque dos Ajustes do Sistema"
                ) : label
        )
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("folder-editor-color-\(choice?.rawValue ?? "auto")")
    }

    // MARK: Símbolos

    private var symbolGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(FolderSymbolCatalog.groups) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cellSize), spacing: 4)], spacing: 4) {
                            ForEach(group.symbols) { symbolButton($0) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .frame(height: 170)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    private func symbolButton(_ symbol: FolderSymbolCatalog.Symbol) -> some View {
        let isSelected = icon == .symbol(symbol.name)
        return Button {
            icon = .symbol(symbol.name)
            showsEmojiField = false
            emojiDraft = ""
        } label: {
            Image(systemName: symbol.name)
                .font(.body)
                .frame(width: cellSize, height: cellSize)
                .background(isSelected ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text(symbol.title))
        .accessibilityLabel(symbol.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("folder-editor-symbol-\(symbol.name)")
    }

    // MARK: Rodapé: sem ícone e emoji

    private var footer: some View {
        HStack {
            Button("Sem Ícone") {
                icon = nil
                showsEmojiField = false
                emojiDraft = ""
            }
            .disabled(icon == nil)
            .accessibilityIdentifier("folder-editor-no-icon")
            Spacer()
            if showsEmojiField {
                TextField("Emoji", text: $emojiDraft)
                    .textFieldStyle(.bordered)
                    .textInputBorderShape(.roundedRectangle)
                    .multilineTextAlignment(.center)
                    .frame(width: 64)
                    .focused($focus, equals: .emoji)
                    .accessibilityLabel("Emoji")
                    .accessibilityIdentifier("folder-editor-emoji")
            }
            Button("Emoji…") {
                showsEmojiField = true
                emojiRequests += 1
            }
            .accessibilityIdentifier("folder-editor-emoji-button")
        }
    }

    /// Guarda só o último emoji válido do que foi digitado ou colado e devolve o campo ao emoji atual: letras e emojis
    /// quebrados somem em vez de ficar escritos sem valer.
    private func acceptEmoji(_ draft: String) {
        guard showsEmojiField, !draft.isEmpty else { return }
        let valid = draft.reversed().lazy.compactMap { BoardFolderIcon(emoji: String($0)) }.first
        if let valid, case .emoji(let text) = valid {
            icon = valid
            if emojiDraft != text { emojiDraft = text }
        } else if case .emoji(let current)? = icon {
            emojiDraft = current
        } else {
            emojiDraft = ""
        }
    }
}

/// A pasta grande no topo da folha, na cor escolhida (ou na do sistema), com o símbolo ou o emoji por cima. Decorativa: o
/// estado já está nos botões selecionados.
private struct FolderPreview: View {
    let color: TagColor?
    let icon: BoardFolderIcon?

    var body: some View {
        ZStack {
            Image(systemName: "folder.fill")
                .font(.system(size: 64))
                .foregroundStyle(color.folderColor.gradient)
            switch icon {
            case .symbol(let name):
                Image(systemName: folderSymbolName(name))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .offset(y: 4)
            case .emoji(let text):
                Text(text).font(.system(size: 26)).offset(y: 4)
            case nil:
                EmptyView()
            }
        }
        .frame(height: 76)
        .repaintsOnAccentChange()
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Nova pasta") {
    FolderEditorSheet(title: "Nova Pasta de Murais", actionTitle: "Criar", onCancel: {}, onConfirm: { _, _, _ in })
}

#Preview("Editar, com cor e símbolo") {
    FolderEditorSheet(
        title: "Editar Pasta", actionTitle: "Salvar", name: "Projetos", color: .red, icon: .symbol("star.fill"),
        onCancel: {}, onConfirm: { _, _, _ in })
}
#endif
