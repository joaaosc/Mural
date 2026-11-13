import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// O tamanho comum das folhas de "adicionar por app": abre em 560 × 440 pt (a de Lugares e a de Livros, com a prévia ao lado, são
    /// mais largas), nunca menor que o mínimo e a pessoa arrasta a borda até 1 100 × 900 pt. No macOS a folha só é redimensionável
    /// quando o conteúdo aceita uma faixa de tamanhos (mínimo, ideal e máximo) E o dimensionamento é `.fitted`: medido no macOS 27.3, `.form` deixa a folha fixa mesmo com a faixa.
    func integrationSheetSize(minWidth: CGFloat = 440, idealWidth: CGFloat = 560) -> some View {
        frame(
            minWidth: minWidth, idealWidth: idealWidth, maxWidth: 1_100,
            minHeight: 320, idealHeight: 440, maxHeight: 900
        )
        .presentationSizing(.fitted)
    }
}

/// Cabeçalho comum das folhas de integração: símbolo monocromático, título e uma linha de apoio. Mesma linguagem do
/// cabeçalho dos cartões de app.
struct IntegrationSheetHeader: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Área tracejada que recebe arquivos soltos. `onDrop` devolve `false` quando nada do que chegou serve.
struct IntegrationDropZone: View {
    let symbol: String
    let title: String
    let subtitle: String
    let onDrop: ([URL]) -> Bool
    /// Áudio prometido (Gravador): quando presente, a área também aceita provedores de áudio sem URL de arquivo.
    var onAudioProviders: (([NSItemProvider]) -> Bool)?

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(subtitle).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(isTargeted ? Color.accentColor.opacity(0.12) : .clear)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.5),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6]))
        }
        .padding(12)
        .dropDestination(for: URL.self) { urls, _ in
            onDrop(urls)
        } isTargeted: {
            isTargeted = $0
        }
        .onDrop(of: [.audio], isTargeted: nil) { providers in
            // Arquivo do Finder já foi tratado pela URL; aqui só entra o que veio sem `public.file-url`.
            guard let onAudioProviders, !providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
            else { return false }
            return onAudioProviders(providers)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(subtitle)")
    }
}

/// Rodapé comum: botões extras à esquerda, Cancelar e a ação principal à direita (Return confirma, Esc cancela).
struct IntegrationSheetFooter<Leading: View>: View {
    let addTitle: String
    let addID: String
    let canAdd: Bool
    let onCancel: () -> Void
    let onAdd: () -> Void
    let leading: Leading

    init(
        addTitle: String, addID: String, canAdd: Bool, onCancel: @escaping () -> Void, onAdd: @escaping () -> Void,
        @ViewBuilder leading: () -> Leading
    ) {
        self.addTitle = addTitle
        self.addID = addID
        self.canAdd = canAdd
        self.onCancel = onCancel
        self.onAdd = onAdd
        self.leading = leading()
    }

    var body: some View {
        HStack {
            leading
            Spacer()
            Button("Cancelar", role: .cancel, action: onCancel)
                .keyboardShortcut(.cancelAction)
            Button(addTitle, action: onAdd)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canAdd)
                .accessibilityIdentifier(addID)
        }
        .padding(12)
    }
}

extension IntegrationSheetFooter where Leading == EmptyView {
    /// O rodapé sem botões extras à esquerda (Calendário e Lembretes).
    init(addTitle: String, addID: String, canAdd: Bool, onCancel: @escaping () -> Void, onAdd: @escaping () -> Void) {
        self.init(addTitle: addTitle, addID: addID, canAdd: canAdd, onCancel: onCancel, onAdd: onAdd) { EmptyView() }
    }
}
