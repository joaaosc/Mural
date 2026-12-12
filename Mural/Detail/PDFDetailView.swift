import MuralKit
import SwiftUI

/// Documento PDF com rolagem contínua e ajuste automático de tamanho.
struct PDFDetailView: View {
    let itemID: UUID
    let url: URL?
    let session: BoardWindowSession?

    @State private var loadState: PDFLoadState = .loading
    @State private var retryID = UUID()
    @Environment(\.readingLayout) private var layout
    @Environment(DetailZoomController.self) private var zoom: DetailZoomController?
    @Environment(ReadingTools.self) private var reading: ReadingTools?
    @Environment(MuralTabs.self) private var tabs: MuralTabs?
    @AppStorage(ReadingTools.twoPagesKey) private var twoPages = false

    var body: some View {
        Group {
            if let url {
                ZStack {
                    PDFKitView(
                        itemID: itemID, url: url, session: session, zoom: zoom, reading: reading,
                        twoPages: twoPages, highlights: session?.model?.item(id: itemID)?.highlights ?? [],
                        onLoadStateChange: { loadState = $0 }
                    )
                    .id(retryID)
                    .id(itemID)
                    switch loadState {
                    case .loading:
                        ProgressView("Carregando PDF…")
                            .padding(12)
                            .glassEffect(.regular, in: .rect(cornerRadius: 16))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Carregando PDF…")
                            .allowsHitTesting(false)
                    case .loaded:
                        EmptyView()
                    case .failed:
                        ContentUnavailableView {
                            Label("Não foi possível abrir este PDF", systemImage: "doc.text.magnifyingglass")
                        } description: {
                            Text("O arquivo pode estar indisponível ou inválido.")
                        } actions: {
                            Button("Tentar novamente", systemImage: "arrow.clockwise") {
                                loadState = .loading
                                retryID = UUID()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("PDF não encontrado", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("O arquivo deste item não está disponível.")
                }
            }
        }
        // Zoom manual: a largura útil toda, para o PDF ampliado não ficar numa janela estreita com rolagem lateral.
        .frame(maxWidth: layout.pdfWidth(isFitted: zoom?.pdfIsFitted ?? true, twoPages: twoPages))
        // A página começa abaixo da faixa dos controles flutuantes (Voltar e pílula de zoom, a partir de 64 pt): sem a página
        // por baixo deles, o vidro lê igual no claro e no escuro, mesmo com a página sempre branca (medido em 10/11).
        .padding(.top, 64 + FloatingToolbar.compactControlHeight + 12)
        .padding(.bottom, 70)
        // Resultado da busca de conteúdo que veio do texto deste PDF: vai à página e liga a busca interna no termo.
        .task(id: tabs?.search?.pendingPDFSearch?.id) {
            guard let search = tabs?.search, let request = search.pendingPDFSearch, request.itemID == itemID, let reading
            else { return }
            await reading.startSearch(for: request.term, onPage: request.pageIndex)
            search.consumePDFSearch(request.id)
        }
    }
}
