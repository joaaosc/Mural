import AppKit
import ExtensionFoundation
import MuralExtensions
import StoreKit
import SwiftUI

struct MuralExtensionsView: View {
    @Bindable var model: MuralExtensionRunModel
    private let catalog = MuralExtensionCatalog.shared
    private var purchase: WordCloudPurchase { model.purchase }

    var body: some View {
        HSplitView {
            ExtensionBrowser().frame(minWidth: 260)
            VStack(alignment: .leading, spacing: 12) {
                Text("Executar extensão").font(.headline)
                Picker("Extensão", selection: $model.selected) {
                    Text("Selecione").tag(nil as AppExtensionIdentity?)
                    ForEach(catalog.identities) { identity in
                        Text(identity.localizedName).tag(identity as AppExtensionIdentity?)
                    }
                }
                .disabled(model.running)
                PurchaseSection(purchase: purchase, buy: { Task { await buy() } }, restore: { Task { await restore() } })
                if model.selected.map(MuralExtensionConnection.isOwnWordCloud) == true && !purchase.unlocked {
                    EmptyView()
                } else {
                    Picker("Conteúdo", selection: $model.scope) {
                        ForEach(MuralExtensionContext.Scope.allCases) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }
                    .disabled(model.running)
                    ForEach(model.commands, id: \.id) { item in
                        Button(item.title, systemImage: item.displaySymbol) { Task { await model.requestAuthorization(item) } }
                            .disabled(model.running || !model.supports(item, scope: model.scope))
                    }
                }
                if model.running {
                    ProgressView("Processando…")
                    Button("Cancelar") { model.cancel() }
                }
                if !model.words.isEmpty {
                    ScrollView { WordCloudImage(words: model.words).accessibilityHidden(true) }
                        .frame(maxHeight: 200)
                    List(model.words, id: \.word) { word in
                        HStack {
                            Text(word.word)
                            Spacer()
                            Text("\(word.weight)")
                        }
                    }
                }
                if let note = model.note { ScrollView { Text(note).textSelection(.enabled) }.frame(maxHeight: 200) }
                if let session = model.resultSession, !model.words.isEmpty || model.note != nil {
                    Button("Guardar no mural “\(session.title)”") { Task { await save() } }
                        .disabled(model.saving || model.savedMessage != nil)
                }
                if let saved = model.savedMessage { Text(saved).foregroundStyle(.secondary) }
                if let notice = model.notice { Text(notice).foregroundStyle(.secondary).textSelection(.enabled) }
                if let error = model.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                if let catalogError = catalog.error { Text(catalogError).foregroundStyle(.secondary).textSelection(.enabled) }
                Spacer()
            }
            .padding()
            .frame(minWidth: 310)
        }
        .task {
            catalog.start()
            await purchase.refresh()
            await purchase.loadProduct()
            // Abrir a janela é o pedido explícito que atualiza os comandos guardados das extensões de terceiros.
            await catalog.refreshAll()
        }
        .task(id: model.selected) { await model.loadCommands() }
        .alert(
            "Compartilhar texto com a extensão?",
            isPresented: Binding(
                get: { model.authorization != nil }, set: { if !$0 { model.authorization = nil } }
            ), presenting: model.authorization
        ) { authorization in
            Button("Compartilhar e executar") { model.start(authorization) }
            Button("Cancelar", role: .cancel) { model.authorization = nil }
        } message: { authorization in
            Text(authorization.message)
        }
    }

    private func save() async {
        guard !model.saving, model.savedMessage == nil else { return }
        guard let session = model.resultSession else {
            model.error = "Abra um mural antes de executar."
            return
        }
        model.saving = true
        defer { model.saving = false }
        if model.resultIsPaid {
            await purchase.refresh()
            guard purchase.unlocked else {
                model.error = "A compra não está disponível."
                return
            }
        }
        let words = model.words
        if words.isEmpty, let note = model.note {
            do {
                try MuralExtensionContext(tabs: model.tabs).save(note: note, in: session)
                model.savedMessage = "Guardado no mural “\(session.title)”."
            } catch {
                model.error = error.localizedDescription
            }
            return
        }
        let note = model.note ?? words.map { "\($0.word): \($0.weight)" }.joined(separator: "\n")
        let renderer = ImageRenderer(content: WordCloudImage(words: words))
        guard let image = renderer.nsImage, let data = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:])
        else {
            model.error = "Não foi possível gerar a imagem."
            return
        }
        do {
            try await MuralExtensionContext(tabs: model.tabs).save(png: png, note: note, in: session)
            model.savedMessage = "Guardado no mural “\(session.title)”."
        } catch {
            model.error = error.localizedDescription
        }
    }

    private func buy() async {
        do { try await purchase.purchase() } catch { model.error = error.localizedDescription }
    }

    private func restore() async {
        do { try await purchase.restore() } catch { model.error = error.localizedDescription }
    }
}

/// Compra da Nuvem de Palavras: preço vindo da loja, nova tentativa quando o produto não carrega e "Restaurar compras" sempre
/// à vista, mesmo antes de escolher a extensão.
private struct PurchaseSection: View {
    let purchase: WordCloudPurchase
    let buy: () -> Void
    let restore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if purchase.unlocked {
                Label("Nuvem de Palavras comprada", systemImage: "checkmark.seal")
            } else if let product = purchase.product {
                Button("Comprar a Nuvem de Palavras por \(product.displayPrice)", action: buy)
            } else {
                Text(purchase.productError ?? "Carregando o preço…").foregroundStyle(.secondary)
                Button("Tentar de novo") { Task { await purchase.loadProduct() } }
            }
            Button("Restaurar compras", action: restore)
            if let notice = purchase.notice { Text(notice).foregroundStyle(.secondary) }
        }
    }
}

private struct WordCloudImage: View {
    let words: [WeightedWord]
    var body: some View {
        WordFlow(spacing: 10) {
            ForEach(WordCloudLayout.sizes(words)) { item in
                Text(item.word).font(.system(size: item.size, weight: .medium))
            }
        }
        .padding(24)
        .frame(width: 600)
        .background(.white)
        .foregroundStyle(.black)
    }
}

/// Conta do desenho da nuvem, separada da view para poder ser testada.
enum WordCloudLayout {
    struct Sized: Identifiable, Equatable {
        let word: String
        let size: CGFloat
        var id: String { word }
    }

    static let fontSizes: ClosedRange<CGFloat> = 12...44

    /// O contrato aceita pesos de 1 a 1 000 000 em qualquer ordem: confiar no primeiro como máximo dava fontes de milhões de
    /// pontos e congelava o app. O host ordena, acha o máximo real e prende o tamanho numa faixa fixa.
    static func sizes(_ words: [WeightedWord]) -> [Sized] {
        let maximum = CGFloat(max(1, words.map(\.weight).max() ?? 1))
        return ordered(words).prefix(60).map { word in
            let fraction = min(max(CGFloat(word.weight) / maximum, 0), 1)
            return Sized(word: word.word, size: fontSizes.lowerBound + (fontSizes.upperBound - fontSizes.lowerBound) * fraction)
        }
    }

    static func ordered(_ words: [WeightedWord]) -> [WeightedWord] {
        words.sorted { $0.weight == $1.weight ? $0.word < $1.word : $0.weight > $1.weight }
    }
}

private struct WordFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 552
        return CGSize(width: width, height: positions(subviews, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = positions(subviews, width: bounds.width)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + layout.points[index].x, y: bounds.minY + layout.points[index].y),
                proposal: .unspecified)
        }
    }

    private func positions(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (points, y + rowHeight)
    }
}
