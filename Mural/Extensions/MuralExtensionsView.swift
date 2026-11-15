import AppKit
import ExtensionFoundation
import MuralExtensions
import StoreKit
import SwiftUI

struct MuralExtensionsView: View {
    let tabs: MuralTabs
    let initialIdentity: AppExtensionIdentity?
    let initialCommand: ExtensionCommand?
    @State private var monitor: AppExtensionPoint.Monitor?
    @State private var selected: AppExtensionIdentity?
    @State private var commands: [ExtensionCommand] = []
    @State private var scope: MuralExtensionContext.Scope = .selection
    @State private var authorization: Authorization?
    @State private var words: [WeightedWord] = []
    @State private var note: String?
    @State private var error: String?
    @State private var running = false
    @State private var runTask: Task<Void, Never>?
    @State private var resultSession: BoardWindowSession?
    @State private var resultIsPaid = false
    @State private var purchase = WordCloudPurchase.shared
    private let catalog = MuralExtensionCatalog.shared

    var body: some View {
        HSplitView {
            ExtensionBrowser().frame(minWidth: 260)
            VStack(alignment: .leading, spacing: 12) {
                Text("Executar extensão").font(.headline)
                Picker("Extensão", selection: $selected) {
                    Text("Selecione").tag(nil as AppExtensionIdentity?)
                    ForEach(monitor?.identities ?? []) { identity in
                        Text(identity.localizedName).tag(identity as AppExtensionIdentity?)
                    }
                }
                .disabled(running)
                if selected.map(MuralExtensionConnection.isOwnWordCloud) == true && !purchase.unlocked {
                    if let product = purchase.product {
                        Button("Comprar por \(product.displayPrice)") { Task { await buy() } }
                    } else {
                        Text("Compra indisponível no momento.")
                    }
                    Button("Restaurar compras") { Task { await restore() } }
                } else {
                    Picker("Conteúdo", selection: $scope) {
                        ForEach(MuralExtensionContext.Scope.allCases) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }
                    .disabled(running)
                    ForEach(commands, id: \.id) { item in
                        Button(item.title, systemImage: item.displaySymbol) { requestAuthorization(item) }
                            .disabled(running || !supports(item, scope: scope))
                    }
                }
                if running {
                    ProgressView("Processando…")
                    Button("Cancelar") { runTask?.cancel() }
                }
                if !words.isEmpty {
                    ScrollView { WordCloudImage(words: words).accessibilityHidden(true) }
                        .frame(maxHeight: 200)
                    List(words, id: \.word) { word in
                        HStack {
                            Text(word.word)
                            Spacer()
                            Text("\(word.weight)")
                        }
                    }
                }
                if let note { ScrollView { Text(note).textSelection(.enabled) }.frame(maxHeight: 200) }
                if !words.isEmpty || note != nil { Button("Guardar no mural") { Task { await save() } } }
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                if let catalogError = catalog.error { Text(catalogError).foregroundStyle(.secondary).textSelection(.enabled) }
                Spacer()
            }
            .padding()
            .frame(minWidth: 310)
        }
        .task {
            do {
                let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .muralCommands)
                self.monitor = monitor
                if let initialIdentity, monitor.identities.contains(initialIdentity) { selected = initialIdentity }
            } catch {
                self.error = error.localizedDescription
            }
            await purchase.refresh()
            try? await purchase.loadProduct()
            // Abrir a janela é o pedido explícito que atualiza os comandos guardados das extensões de terceiros.
            await catalog.refreshAll()
        }
        .task(id: selected) { await loadCommands() }
        .onDisappear { runTask?.cancel() }
        .alert(
            "Compartilhar texto com a extensão?",
            isPresented: Binding(
                get: { authorization != nil }, set: { if !$0 { authorization = nil } }
            ), presenting: authorization
        ) { authorization in
            Button("Compartilhar e executar") {
                runTask = Task { await run(authorization) }
            }
            Button("Cancelar", role: .cancel) { self.authorization = nil }
        } message: { authorization in
            Text(
                "O texto de \(authorization.scope.rawValue.lowercased()) será enviado a \(authorization.identity.localizedName) nesta execução."
            )
        }
    }

    private struct Authorization {
        let identity: AppExtensionIdentity
        let command: ExtensionCommand
        let scope: MuralExtensionContext.Scope
        let session: BoardWindowSession?
    }

    private func requestAuthorization(_ command: ExtensionCommand) {
        guard !running, let selected, supports(command, scope: scope) else { return }
        authorization = Authorization(identity: selected, command: command, scope: scope, session: tabs.selected?.session)
    }

    private func supports(_ command: ExtensionCommand, scope: MuralExtensionContext.Scope) -> Bool {
        switch scope {
        case .selection: command.capabilities.contains(.selection)
        case .board: command.capabilities.contains(.board)
        case .library: command.capabilities.contains(.library)
        }
    }

    private func loadCommands() async {
        commands = []
        guard let selected else { return }
        do {
            let loaded = try await catalog.refresh(selected)
            guard self.selected == selected, !Task.isCancelled else { return }
            commands = loaded
            if self.selected == initialIdentity, let initialCommand,
                let current = commands.first(where: { $0 == initialCommand }), supports(current, scope: scope),
                !MuralExtensionConnection.isOwnWordCloud(selected) || purchase.unlocked
            {
                requestAuthorization(current)
            }
        } catch { self.error = error.localizedDescription }
    }

    private func run(_ authorization: Authorization) async {
        guard !running, supports(authorization.command, scope: authorization.scope) else { return }
        if authorization.scope != .library, tabs.selected?.session !== authorization.session {
            error = "O mural mudou. Confirme novamente o conteúdo a compartilhar."
            return
        }
        let selected = authorization.identity
        guard monitor?.identities.contains(selected) == true else {
            error = "A extensão não está mais disponível."
            return
        }
        let paid = MuralExtensionConnection.isOwnWordCloud(selected)
        if paid {
            await purchase.refresh()
            // A compra pode ter sido revogada entre a autorização e a execução: sem aviso, o botão pareceria não fazer nada.
            guard purchase.unlocked else {
                error = "A Nuvem de Palavras precisa ser comprada antes de executar."
                return
            }
        }
        running = true
        defer { running = false }
        words = []
        note = nil
        error = nil
        let runID = UUID()
        let availability = monitor
        do {
            let connection = try await MuralExtensionConnection(identity: selected)
            do {
                _ = try await connection.send(ExtensionRequest(action: .begin, runID: runID, commandID: authorization.command.id))
                if authorization.scope != .library, tabs.selected?.session !== authorization.session {
                    throw MuralExtensionContext.Failure.changed
                }
                let report = try await MuralExtensionContext(tabs: tabs).collect(scope: authorization.scope) { texts in
                    guard availability?.identities.contains(selected) == true else {
                        throw MuralExtensionConnection.Failure.invalidResponse
                    }
                    _ = try await connection.send(ExtensionRequest(action: .append, runID: runID, texts: texts))
                } progress: { _, _ in
                }
                let result = try await connection.send(ExtensionRequest(action: .finish, runID: runID))
                await connection.close()
                words = WordCloudLayout.ordered(result.words)
                note = result.note
                resultSession = authorization.session
                resultIsPaid = paid
                if !report.exclusions.isEmpty { error = report.exclusions.joined(separator: "\n") }
            } catch {
                await connection.close()
                throw error
            }
        } catch { self.error = error.localizedDescription }
    }

    private func save() async {
        guard let session = resultSession else {
            error = "Abra um mural antes de executar."
            return
        }
        if resultIsPaid {
            await purchase.refresh()
            guard purchase.unlocked else {
                error = "A compra não está disponível."
                return
            }
        }
        if words.isEmpty, let note {
            do { try MuralExtensionContext(tabs: tabs).save(note: note, in: session) } catch { self.error = error.localizedDescription }
            return
        }
        let note = note ?? words.map { "\($0.word): \($0.weight)" }.joined(separator: "\n")
        let renderer = ImageRenderer(content: WordCloudImage(words: words))
        guard let image = renderer.nsImage, let data = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:])
        else {
            error = "Não foi possível gerar a imagem."
            return
        }
        do { try await MuralExtensionContext(tabs: tabs).save(png: png, note: note, in: session) } catch {
            self.error = error.localizedDescription
        }
    }

    private func buy() async {
        do { try await purchase.purchase() } catch { self.error = error.localizedDescription }
    }

    private func restore() async {
        do { try await purchase.restore() } catch { self.error = error.localizedDescription }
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
