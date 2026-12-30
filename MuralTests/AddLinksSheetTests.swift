import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Inserção em lote de links")
@MainActor
struct AddLinksSheetTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralAddLinks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeReady(_ session: BoardWindowSession) async {
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        #expect(session.restorationPhase == .ready)
    }

    @Test("Adicionar vários links cria cartões na pasta certa com uma única entrada de desfazer")
    func addLinksCreatesBatchWithSingleUndoEntry() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Pesquisa")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await makeReady(session)

        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        session.undoManager = undoManager

        let model = try #require(session.model)
        let folder = model.createFolder(named: "Referências")
        let drafts = [
            LinkDraft(url: try #require(URL(string: "https://apple.com")), title: "Apple"),
            LinkDraft(url: try #require(URL(string: "https://swift.org")), title: "Swift"),
            LinkDraft(url: try #require(URL(string: "https://developer.apple.com"))),
        ]

        undoManager.beginUndoGrouping()
        let error = session.addLinks(drafts, into: folder.id, at: nil, animation: nil)
        undoManager.endUndoGrouping()
        #expect(error == nil)

        let created = model.board.items.filter { $0.kind == .link }
        #expect(created.count == 3)
        #expect(created.map(\.title) == ["Apple", "Swift", "developer.apple.com"])
        #expect(created.allSatisfy { $0.parentID == folder.id })

        // Uma única ação de desfazer remove o lote inteiro, e refazer devolve os três.
        #expect(undoManager.canUndo)
        undoManager.undo()
        #expect(model.board.items.filter { $0.kind == .link }.isEmpty)
        #expect(undoManager.canRedo)
        undoManager.redo()
        #expect(model.board.items.filter { $0.kind == .link }.count == 3)

        await session.flushAndPrepareToLeave()
        let reopened = try #require(try await library.open(route)).board.items.filter { $0.kind == .link }
        #expect(reopened.count == 3)
    }

    @Test("Mural somente leitura recusa a inserção em lote com erro claro sem alterar itens")
    func readOnlyBoardRefusesAddLinks() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Leitura")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await makeReady(session)

        let model = try #require(session.model)
        model.isReadOnly = true
        let draft = LinkDraft(url: try #require(URL(string: "https://apple.com")))

        let error = session.addLinks([draft], into: nil, at: nil, animation: nil)
        #expect(error == "Este mural é somente leitura.")
        #expect(model.board.items.filter { $0.kind == .link }.isEmpty)
    }

    @Test("Leitura da área de transferência preserva títulos ricos do Safari e cai no extrator em lote para texto misto")
    func draftsFromPasteboardSupportsSafariAndMixedText() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        // 1. Formato rico do Safari (`WebURLsWithTitlesPboardType`) com vários links e títulos.
        let safariType = NSPasteboard.PasteboardType("WebURLsWithTitlesPboardType")
        pasteboard.clearContents()
        pasteboard.declareTypes([safariType], owner: nil)
        pasteboard.setPropertyList(
            [["https://apple.com", "https://swift.org"], ["Apple", "Swift.org"]],
            forType: safariType
        )
        let rich = AddLinksSheet.draftsFromPasteboard(pasteboard)
        #expect(rich.map(\.url.absoluteString) == ["https://apple.com", "https://swift.org"])
        #expect(rich.map(\.title) == ["Apple", "Swift.org"])

        // 2. Texto simples misto com marcadores e Markdown (onde `WebLink.urls(inText:)` devolveria vazio).
        pasteboard.clearContents()
        pasteboard.setString("- Veja [Swift](https://swift.org) e www.apple.com", forType: .string)
        let mixed = AddLinksSheet.draftsFromPasteboard(pasteboard)
        #expect(mixed.map(\.url.absoluteString) == ["https://swift.org", "https://www.apple.com"])
        #expect(mixed.map(\.title) == ["Swift", nil])
    }

    @Test("Colar mais links que o teto leva todos ao campo, que corta com aviso em vez de perder o resto calado")
    func pastingMoreThanTheLimitKeepsEveryLink() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        // Um registro com muito texto entre os endereços: passa do teto de bytes do campo, mas os links não.
        let filler = String(repeating: "x", count: 2_000)
        pasteboard.setString((1...201).map { "\(filler) https://example.org/\($0)" }.joined(separator: "\n"), forType: .string)
        let drafts = AddLinksSheet.draftsFromPasteboard(pasteboard)
        #expect(drafts.count == 201)
        let field = WebLinkBatch.parse(WebLinkBatch.appending(drafts, to: "").text)
        #expect(field.drafts.count == 200 && field.exceededLimit && !field.inputTruncated)
    }

    @Test("Formatação do endereço exibido na prévia oculta www. e preserva o caminho")
    func displayAddressFormatsHostAndPath() throws {
        let root = try #require(URL(string: "https://www.apple.com/"))
        let article = try #require(URL(string: "https://www.swift.org/documentation/"))
        #expect(AddLinksSheet.displayAddress(of: root) == "apple.com")
        #expect(AddLinksSheet.displayAddress(of: article) == "swift.org/documentation/")
    }

    @Test("CreationBar e AddLinksSheet expõem controles acessíveis e renderizam em claro, escuro e alto contraste")
    func hostedAccessibilityAndCaptures() async throws {
        // 1. Barra de criação com o novo botão Links… em modo largo e estreito.
        for width in [CGFloat(1120), CGFloat(560)] {
            let host = OffscreenLinkHost(
                CreationBar(
                    onNewNote: {}, onNewSticky: {}, onNewFreeText: {}, onNewFolder: {}, onAddFiles: {}, onAddLinks: {}),
                size: CGSize(width: width, height: 80), dark: false)
            defer { host.close() }
            try await Task.sleep(for: .milliseconds(60))
            #expect(host.shows("create-links-button"), "botão Links… ausente com largura \(width)")
            #expect(host.shows("create-apps-button"), "botão Apps… ausente com largura \(width)")
        }

        // 2. Folha Adicionar links em claro, escuro e alto contraste, incluindo colagem via botão Colar e confirmação.
        let sampleDrafts = [
            LinkDraft(url: try #require(URL(string: "https://apple.com/mac")), title: "Mac — Apple"),
            LinkDraft(url: try #require(URL(string: "https://swift.org/documentation/")), title: "Swift Documentation"),
            LinkDraft(url: try #require(URL(string: "https://developer.apple.com/design/human-interface-guidelines/"))),
        ]
        let scenarios: [(name: String, dark: Bool, highContrast: Bool)] = [
            ("add-links-light", false, false),
            ("add-links-dark", true, false),
            ("add-links-hc", false, true),
        ]
        for scenario in scenarios {
            var submitted: [LinkDraft] = []
            let host = OffscreenLinkHost(
                AddLinksSheet(
                    request: AddLinksRequest(folderID: nil, anchor: nil),
                    onAdd: { drafts in
                        submitted = drafts
                        return nil
                    },
                    readPasteboard: { sampleDrafts }
                ),
                size: CGSize(width: 560, height: 440),
                dark: scenario.dark,
                highContrast: scenario.highContrast)
            defer { host.close() }
            try await Task.sleep(for: .milliseconds(80))
            #expect(host.shows("add-links-sheet"))
            #expect(host.shows("add-links-input"))
            #expect(host.shows("add-links-paste"))
            #expect(host.shows("add-links-confirm"))
            try host.capture("\(scenario.name)-empty")

            #expect(host.press("add-links-paste"))
            try await Task.sleep(for: .milliseconds(80))
            #expect(host.shows("add-links-status"))
            #expect(host.shows("add-links-preview"))
            #expect(host.shows("add-links-clear"))
            try host.capture("\(scenario.name)-filled")

            #expect(host.press("add-links-confirm"))
            try await Task.sleep(for: .milliseconds(60))
            #expect(submitted.map(\.url.absoluteString) == sampleDrafts.map(\.url.absoluteString))
            #expect(submitted.map(\.title) == sampleDrafts.map(\.title))
        }
    }
}

@MainActor
private final class OffscreenLinkHost {
    let window: NSWindow
    let host: NSView

    init<Content: View>(_ view: Content, size: CGSize, dark: Bool, highContrast: Bool = false) {
        let styled =
            view
            .environment(\.locale, Locale(identifier: "pt-BR"))
            .environment(\.colorScheme, dark ? .dark : .light)
            .frame(width: size.width, height: size.height)
        host = NSHostingView(rootView: styled)
        window = NSWindow(
            contentRect: CGRect(x: -10000, y: -10000, width: size.width, height: size.height),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let appearanceName: NSAppearance.Name =
            switch (dark, highContrast) {
            case (true, true): .accessibilityHighContrastDarkAqua
            case (true, false): .darkAqua
            case (false, true): .accessibilityHighContrastAqua
            case (false, false): .aqua
            }
        window.appearance = NSAppearance(named: appearanceName)
        window.contentView = host
        window.orderBack(nil)
        var windows: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &windows)
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
    }

    func node(_ id: String) -> NSObject? {
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        var queue: [Any] = [host]
        while !queue.isEmpty {
            guard let node = queue.removeFirst() as? NSObject else { continue }
            if Self.read(node, "accessibilityIdentifier") as? String == id { return node }
            queue += Self.read(node, "accessibilityChildren") as? [Any] ?? []
        }
        return nil
    }

    func shows(_ id: String) -> Bool {
        node(id) != nil
    }

    func press(_ id: String) -> Bool {
        let selector = NSSelectorFromString("accessibilityPerformPress")
        guard let element = node(id), element.responds(to: selector), let method = element.method(for: selector) else {
            return false
        }
        return unsafeBitCast(method, to: (@convention(c) (NSObject, Selector) -> Bool).self)(element, selector)
    }

    func capture(_ name: String) throws {
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "\(name).png")
    }

    private static func read(_ node: NSObject, _ getter: String) -> Any? {
        let selector = NSSelectorFromString(getter)
        return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() : nil
    }
}
