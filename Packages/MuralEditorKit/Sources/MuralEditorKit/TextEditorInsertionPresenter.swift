import CoreTransferable
import MuralKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct BoundedPickedPhoto: Transferable {
    enum Failure: Error { case unreadable, tooLarge }

    let data: Data
    let fileExtension: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try read(received.file)
        }
    }

    static func read(_ url: URL) throws -> Self {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0 else { throw Failure.unreadable }
        guard size <= TextEditorDraft.maximumImageBytes else { throw Failure.tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: TextEditorDraft.maximumImageBytes + 1) ?? Data()
        guard !data.isEmpty else { throw Failure.unreadable }
        guard data.count <= TextEditorDraft.maximumImageBytes else { throw Failure.tooLarge }
        return Self(data: data, fileExtension: url.pathExtension)
    }
}

/// Abre o que cada item do botão Inserir pede e põe o resultado no documento: a folha de música, de lembretes ou de link, o seletor
/// de fotos ou o painel do Finder. `request` é o item aberto; volta a `nil` quando ele fecha. A busca de música e a folha de lembretes
/// são do app (`services`).
struct TextEditorInsertionPresenter: ViewModifier {
    let document: TextEditorDocument
    let services: any EditorServices
    @Binding var request: TextEditorInsertion?

    @State private var photoItems: [PhotosPickerItem] = []
    @State private var insertionTask: Task<Void, Never>?
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .sheet(item: sheetRequest) { insertion in
                switch insertion {
                case .music:
                    if let catalog = services.musicCatalog {
                        MusicSearchSheet(catalog: catalog, services: services) { document.insertCards([.music($0)]) }
                    }
                case .reminder:
                    services.reminderPicker { snapshots in
                        document.insertCards(snapshots.map { .reminder($0) })
                    }
                case .link:
                    // Com texto selecionado, ele vira o texto do link no Markdown; sem seleção, links do Apple Music viram cartões
                    // de música (parsing local, sem MusicKit) e os demais viram cartões de link.
                    let wraps = document.wrapsSelectionInLink
                    LinkInsertSheet(title: wraps ? LinkInsertSheet.wrapTitle : LinkInsertSheet.insertTitle) { urls in
                        if wraps, let url = urls.first {
                            document.perform(.link(url))
                        } else {
                            let cards: [EmbeddedCard] = urls.compactMap { url in
                                if let music = AppleMusicLink.snapshot(from: url) { return .music(music) }
                                guard WebLink.isCredentialFreeWebAddress(url) else { return nil }
                                return .link(LinkInfo(url: url))
                            }
                            if !cards.isEmpty { document.insertCards(cards) }
                        }
                    }
                case .photos, .contact, .finder:
                    EmptyView()
                }
            }
            .photosPicker(
                isPresented: isPresented(.photos), selection: $photoItems, maxSelectionCount: TextEditorDraft.maximumImageCount,
                matching: .images
            )
            .onChange(of: photoItems) { _, items in insertPhotos(items) }
            .onDisappear {
                insertionTask?.cancel()
                insertionTask = nil
            }
            .fileImporter(
                isPresented: isPickingFile,
                allowedContentTypes: request == .contact ? TextEditorFileInsertion.contactTypes : TextEditorFileInsertion.allowedTypes,
                allowsMultipleSelection: true, onCompletion: insertFiles
            )
            .fileDialogMessage(
                request == .contact
                    ? String(
                        localized: "Escolha um contato em formato vCard (.vcf).", bundle: #bundle,
                        comment: "Mensagem do painel de arquivos ao inserir um contato: só arquivos vCard (.vcf) servem.")
                    : String(
                        localized: "Escolha imagens ou contatos (.vcf).", bundle: #bundle,
                        comment: "Mensagem do painel de arquivos ao inserir do Finder: aceita imagens e contatos em arquivos vCard (.vcf).")
            )
            .alert(
                String(
                    localized: "Não foi possível inserir", bundle: #bundle,
                    comment: "Título do aviso quando arquivos ou fotos não puderam ser inseridos no texto."),
                isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }),
                presenting: problem
            ) { _ in
                Button(String(localized: "OK", bundle: #bundle, comment: "Botão que fecha um aviso.")) {}
            } message: { problem in
                Text(problem)
            }
    }

    // MARK: Ligações

    private var sheetRequest: Binding<TextEditorInsertion?> {
        Binding(get: { request?.usesSheet == true ? request : nil }, set: { request = $0 })
    }

    private func isPresented(_ insertion: TextEditorInsertion) -> Binding<Bool> {
        Binding(get: { request == insertion }, set: { if !$0 { request = nil } })
    }

    private var isPickingFile: Binding<Bool> {
        Binding(get: { request == .contact || request == .finder }, set: { if !$0 { request = nil } })
    }

    // MARK: Inserir

    private func insertFiles(_ result: Result<[URL], any Error>) {
        let urls: [URL]
        switch result {
        case .success(let chosen):
            urls = chosen
        case .failure(let error):
            if !error.isFileImporterCancellation { problem = ErrorMessage.message(for: error) }
            return
        }
        guard !urls.isEmpty else { return }
        insertionTask?.cancel()
        insertionTask = Task {
            let reading = await TextEditorFileInsertion.read(urls)
            guard !Task.isCancelled else { return }
            document.insert(reading.pieces)
            if reading.failures > 0 { problem = Self.failureMessage(reading.failures) }
        }
    }

    private func insertPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        insertionTask?.cancel()
        photoItems = []
        insertionTask = Task {
            var failures = 0
            var totalBytes = 0
            var sources: [NoteImagePaste.Source] = []
            for item in items {
                guard !Task.isCancelled else { return }
                guard sources.count < TextEditorDraft.maximumImageCount,
                    let photo = try? await item.loadTransferable(type: BoundedPickedPhoto.self)
                else {
                    failures += 1
                    continue
                }
                guard !Task.isCancelled else { return }
                guard photo.data.count <= TextEditorDraft.maximumTotalImageBytes - totalBytes else {
                    failures += 1
                    continue
                }
                totalBytes += photo.data.count
                sources.append(NoteImagePaste.source(data: photo.data, fileExtension: photo.fileExtension))
            }
            guard !Task.isCancelled else { return }
            document.insertImages(sources)
            if failures > 0 { problem = Self.failureMessage(failures) }
        }
    }

    /// A frase do aviso, com o número de itens que ficaram de fora (o singular é a variação por plural da chave).
    static func failureMessage(_ count: Int) -> String {
        String(
            localized: "\(count) itens não puderam ser lidos.", bundle: #bundle,
            comment: "Aviso ao inserir arquivos ou fotos: quantos itens não puderam ser lidos. O valor é a quantidade.")
    }
}
