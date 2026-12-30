import AppKit
import Carbon.HIToolbox
import MuralEditorKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@MainActor
struct NoteBodyEditorTests {
    @Test func pasteShortcutRespectsModifiersAndKeyboardLayout() {
        let code = UInt16(kVK_ANSI_V)
        #expect(NoteEditorView.isPasteKey(code, characters: "V", flags: [.command, .capsLock]))
        #expect(NoteEditorView.isPasteKey(code, characters: "м", flags: .command))
        #expect(!NoteEditorView.isPasteKey(code, characters: "k", flags: .command))
        #expect(!NoteEditorView.isPasteKey(code, characters: "v", flags: [.command, .shift]))
    }

    /// Texto do corpo dentro de uma janela fora da tela, para ter o gerenciador de desfazer.
    private func makeEditor(text: String = "") -> (MarkdownSourceTextView, NoteBodyEditorController, NSWindow) {
        let textView = MarkdownSourceTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.string = text
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 300, height: 200), styleMask: [.titled],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = textView
        let controller = NoteBodyEditorController()
        controller.attach(textView)
        return (textView, controller, window)
    }

    private func privatePasteboard() -> NSPasteboard {
        NSPasteboard(name: .init("mural-teste-\(UUID().uuidString)"))
    }

    @Test("Células do Excel coladas na nota viram tabela em Markdown, sem a imagem delas, e um ⌘Z devolve o texto")
    func pastingCellsInsertsMarkdownTable() {
        let (textView, controller, window) = makeEditor(text: "antes")
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        textView.onPasteImages = { _ = controller.insert($0) }
        let pasteboard = privatePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("Mês\tDias\r\nJaneiro\t31", forType: .string)
        pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == "antes\n\n| Mês     | Dias |\n| ------- | ---: |\n| Janeiro |   31 |")
        window.undoManager?.undo()
        #expect(textView.string == "antes")
    }

    @Test("Num bloco de código as células entram como foram copiadas; depois dele voltam a virar tabela")
    func pastingCellsInsideCodeBlock() {
        let (textView, _, window) = makeEditor(text: "```\n\n```")
        defer { window.close() }
        textView.onPasteImages = { _ in Issue.record("As células não são uma imagem") }
        let pasteboard = privatePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("a\tb\nc\td", forType: .string)
        pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
        textView.setSelectedRange(NSRange(location: 4, length: 0))
        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == "```\na\tb\nc\td\n```")
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string.hasSuffix("```\n\n| a   | b   |\n| --- | --- |\n| c   | d   |"))
    }

    @Test func pastingPNGInsertsPendingLineAndReportsSource() throws {
        let (textView, controller, _) = makeEditor(text: "antes")
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        var received: [(token: UUID, source: NoteImagePaste.Source)] = []
        textView.onPasteImages = { received = controller.insert($0) }
        let pasteboard = privatePasteboard()
        pasteboard.clearContents()
        pasteboard.setData(try TestImage.png(width: 8, height: 8), forType: .png)

        #expect(textView.readSelection(from: pasteboard))
        #expect(received.count == 1)
        let token = try #require(received.first?.token)
        #expect(textView.string == "antes\n\n" + NoteImageMarkup.pendingLine(token: token))
    }

    @Test func rejectedImageInsertionReturnsNoTokens() throws {
        let (textView, controller, _) = makeEditor(text: "nota")
        textView.isEditable = false
        textView.setSelectedRange(NSRange(location: 4, length: 0))

        let inserted = controller.insert([.image(.data(try TestImage.png(width: 8, height: 8), fileExtension: "png"))])

        #expect(inserted.isEmpty)
        #expect(textView.string == "nota")
    }

    @Test func pastingOnlyTextPastesNormally() {
        let (textView, controller, _) = makeEditor()
        var called = false
        textView.onPasteImages = { pieces in
            called = true
            _ = controller.insert(pieces)
        }
        let pasteboard = privatePasteboard()
        pasteboard.clearContents()
        pasteboard.setString("só texto", forType: .string)

        #expect(textView.readSelection(from: pasteboard, type: .string))
        #expect(!called)
        #expect(textView.string == "só texto")
    }

    @Test func toggleBoldWrapsSelectionAndUndoRestores() throws {
        let (textView, controller, _) = makeEditor(text: "olá mundo")
        textView.setSelectedRange(NSRange(location: 4, length: 5))

        controller.perform(.inline(.bold))
        #expect(textView.string == "olá **mundo**")
        #expect(textView.selectedRange() == NSRange(location: 6, length: 5))

        try #require(textView.undoManager).undo()
        #expect(textView.string == "olá mundo")
    }

    /// Cada formatação é um passo próprio do ⌘Z, mesmo logo depois de digitar.
    @Test func formattingAfterTypingUndoesInOneStep() throws {
        let (textView, controller, _) = makeEditor()
        let undo = try #require(textView.undoManager)
        // Os grupos à mão, um por "evento": no teste não há laço de eventos para fechá-los.
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        textView.insertText("compras", replacementRange: NSRange(location: 0, length: 0))
        undo.endUndoGrouping()
        textView.setSelectedRange(NSRange(location: 0, length: 7))
        undo.beginUndoGrouping()
        controller.perform(.list(.task))
        undo.endUndoGrouping()
        #expect(textView.string == "- [ ] compras")

        undo.undo()
        #expect(textView.string == "compras", "o ⌘Z tira só a lista, não o que foi digitado")
    }

    /// Enter num item continua a lista; num item vazio, sai dela. Fora de lista, a tecla segue com o campo.
    @Test func newlineContinuesTheList() {
        let (textView, controller, _) = makeEditor(text: "- leite")
        textView.setSelectedRange(NSRange(location: 7, length: 0))
        #expect(controller.handle(#selector(NSResponder.insertNewline(_:)), in: textView))
        #expect(textView.string == "- leite\n- ")
        #expect(controller.handle(#selector(NSResponder.insertNewline(_:)), in: textView))
        #expect(textView.string == "- leite\n")

        textView.string = "texto"
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        #expect(!controller.handle(#selector(NSResponder.insertNewline(_:)), in: textView))
    }

    /// O código aparece em mono e o título em negrito, sem mudar o texto.
    @Test func codeShowsInMonoAndHeadingsInBold() throws {
        let (textView, _, _) = makeEditor(text: "# Título\ntexto `x`")
        let fonts = EditorFonts(design: .serif, size: .medium)
        MarkdownSourceStyler.apply(fonts, to: textView)
        let storage = try #require(textView.textStorage)
        func font(at location: Int) -> NSFont? { storage.attribute(.font, at: location, effectiveRange: nil) as? NSFont }
        #expect(font(at: 0) == fonts.heading)
        #expect(font(at: 10) == fonts.body)
        #expect(font(at: 16) == fonts.code)
        #expect(textView.string == "# Título\ntexto `x`")
    }

    /// O zoom da letra troca só a fonte do campo: texto, seleção e desfazer ficam como estavam.
    @Test func scaleChangesFontButNotTextSelectionOrUndo() throws {
        let (textView, _, _) = makeEditor(text: "# Título\ntexto")
        textView.setSelectedRange(NSRange(location: 3, length: 4))
        let regular = EditorFonts(design: .system, size: .medium)
        let zoomed = EditorFonts(design: .system, size: .medium, scale: 1.5)
        #expect(zoomed.body.pointSize == regular.body.pointSize * 1.5)
        MarkdownSourceStyler.apply(regular, to: textView)
        let canUndo = textView.undoManager?.canUndo
        MarkdownSourceStyler.apply(zoomed, to: textView)
        let storage = try #require(textView.textStorage)
        #expect((storage.attribute(.font, at: 12, effectiveRange: nil) as? NSFont) == zoomed.body)
        #expect(textView.string == "# Título\ntexto")
        #expect(textView.selectedRange() == NSRange(location: 3, length: 4))
        #expect(textView.undoManager?.canUndo == canUndo)
    }

    /// O zoom pelo `updateNSView` de verdade: com o cursor no meio de um texto longo, a linha dele continua visível e texto,
    /// seleção e desfazer ficam como estavam.
    @Test(arguments: [true, false])
    func zoomThroughUpdateKeepsReadingPosition(editing: Bool) throws {
        let text = (0..<300).map { "linha \($0) com algum texto para ocupar espaço" }.joined(separator: "\n")
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let textView = MarkdownSourceTextView(usingTextLayoutManager: true)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.allowsUndo = true
        textView.isRichText = false
        scrollView.documentView = textView
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 300, height: 200), styleMask: [.titled],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        if editing { window.makeFirstResponder(textView) }
        let regular = EditorFonts(design: .system, size: .medium)
        let zoomed = EditorFonts(design: .system, size: .medium, scale: 2)
        textView.string = text
        MarkdownSourceStyler.apply(regular, to: textView)
        func editor(_ fonts: EditorFonts) -> NoteBodyEditor {
            NoteBodyEditor(text: .constant(text), controller: NoteBodyEditorController(), fonts: fonts, onImages: { _ in }, onEscape: {})
        }
        let coordinator = NoteBodyEditor.Coordinator(editor(regular))
        editor(regular).sync(scrollView, coordinator: coordinator)

        let cursor = (text as NSString).range(of: "linha 150 ")
        textView.setSelectedRange(cursor)
        textView.scrollRangeToVisible(cursor)
        // Sem edição, o trecho do alto é o que estava no alto antes do zoom.
        let topBefore = textView.characterIndexForInsertion(at: textView.visibleRect.origin)
        let canUndo = textView.undoManager?.canUndo
        editor(zoomed).sync(scrollView, coordinator: coordinator)

        #expect(textView.string == text)
        #expect(textView.selectedRange() == cursor)
        #expect(textView.undoManager?.canUndo == canUndo)
        #expect(coordinator.appliedFonts == zoomed)
        let layout = try #require(textView.textLayoutManager)
        let content = try #require(layout.textContentManager)
        let location = try #require(content.location(content.documentRange.location, offsetBy: cursor.location))
        let fragment = try #require(layout.textLayoutFragment(for: location))
        let line = fragment.layoutFragmentFrame.offsetBy(dx: 0, dy: textView.textContainerOrigin.y)
        if editing {
            #expect(textView.visibleRect.intersects(line), "a linha do cursor saiu da área visível")
        } else {
            let top = textView.characterIndexForInsertion(at: textView.visibleRect.origin)
            #expect(abs(top - topBefore) < 60, "o trecho do alto mudou de \(topBefore) para \(top)")
        }
    }

    /// O zoom de uma nota longa lida do começo: a letra nova chega ao texto todo e a diagramação vai só até o trecho do alto,
    /// sem diagramar o documento inteiro.
    @Test func zoomOfALongNoteTouchesOnlyWhatItNeeds() throws {
        let text = (0..<3_000).map { "linha \($0) com algum texto para ocupar espaço" }.joined(separator: "\n")
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let textView = MarkdownSourceTextView(usingTextLayoutManager: true)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.isRichText = false
        scrollView.documentView = textView
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 300, height: 200), styleMask: [.titled],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        func editor(_ fonts: EditorFonts) -> NoteBodyEditor {
            NoteBodyEditor(text: .constant(text), controller: NoteBodyEditorController(), fonts: fonts, onImages: { _ in }, onEscape: {})
        }
        let coordinator = NoteBodyEditor.Coordinator(editor(EditorFonts(design: .system, size: .medium)))
        editor(EditorFonts(design: .system, size: .medium)).sync(scrollView, coordinator: coordinator)
        let zoomed = EditorFonts(design: .system, size: .medium, scale: 2)

        editor(zoomed).sync(scrollView, coordinator: coordinator)

        // A letra nova chega ao texto todo pelo estilizador, sem a fonte base posta antes por cima de tudo.
        let storage = try #require(textView.textStorage)
        #expect((storage.attribute(.font, at: storage.length - 1, effectiveRange: nil) as? NSFont) == zoomed.body)
        #expect(textView.typingAttributes[.font] as? NSFont == zoomed.body)
        let layout = try #require(textView.textLayoutManager)
        var last: NSTextLayoutFragment?
        layout.enumerateTextLayoutFragments(from: layout.documentRange.endLocation, options: [.reverse]) { fragment in
            last = fragment
            return false
        }
        #expect(last?.state != .layoutAvailable, "o fim da nota foi diagramado no zoom")
    }

    @Test func replacePendingSwapsMarkerAndMissingTokenFails() {
        let (textView, controller, _) = makeEditor()
        let token = UUID()
        textView.string = "a\n\n" + NoteImageMarkup.pendingLine(token: token) + "\n\nb"

        #expect(controller.replacePending(token, with: "![x](f.png)"))
        #expect(textView.string == "a\n\n![x](f.png)\n\nb")
        #expect(!controller.replacePending(UUID(), with: "![x](f.png)"))
    }

    /// No app cada evento é um passo do desfazer; nos testes não há eventos, e colar e receber a imagem cairiam num passo só.
    private func undoStep<Value>(_ undoManager: UndoManager, _ change: () -> Value) -> Value {
        undoManager.beginUndoGrouping()
        defer { undoManager.endUndoGrouping() }
        return change()
    }

    @Test("Um ⌘Z desfaz a imagem colada inteira, sem parar na linha provisória, e um ⇧⌘Z a devolve")
    func undoSkipsSettledPendingLine() throws {
        let (textView, controller, window) = makeEditor(text: "antes")
        let undoManager = try #require(window.undoManager)
        undoManager.groupsByEvent = false
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        let source = NoteImagePaste.Piece.image(.data(try TestImage.png(width: 8, height: 8), fileExtension: "png"))
        let token = try #require(undoStep(undoManager) { controller.insert([source]).first?.token })
        #expect(undoStep(undoManager) { controller.replacePending(token, with: "![x](f.png)") })

        undoManager.undo()
        #expect(textView.string == "antes")
        undoManager.redo()
        #expect(textView.string == "antes\n\n![x](f.png)")
    }

    @Test("Imagem desfeita antes de chegar não volta como linha provisória ao refazer e limpa canRedo")
    func redoOfUnfinishedImageLeavesNoPendingLine() throws {
        let (textView, controller, window) = makeEditor(text: "antes")
        let undoManager = try #require(window.undoManager)
        undoManager.groupsByEvent = false
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        let source = NoteImagePaste.Piece.image(.data(try TestImage.png(width: 8, height: 8), fileExtension: "png"))
        let token = try #require(undoStep(undoManager) { controller.insert([source]).first?.token })
        undoManager.undo()
        #expect(!controller.replacePending(token, with: "![x](f.png)"))
        #expect(undoManager.canRedo == false)
        undoManager.redo()
        #expect(textView.string == "antes")
        #expect(undoManager.canRedo == false)
    }

    @Test("Desfazer depois de digitar durante colagem atrasada desfaz só a digitação")
    func undoPreservesInterleavedTyping() throws {
        let (textView, controller, window) = makeEditor(text: "antes")
        let undoManager = try #require(window.undoManager)
        undoManager.groupsByEvent = false
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        let sourceA = NoteImagePaste.Piece.image(.data(try TestImage.png(width: 8, height: 8), fileExtension: "png"))
        let tokenA = try #require(undoStep(undoManager) { controller.insert([sourceA]).first?.token })

        undoStep(undoManager) {
            let end = NSRange(location: (textView.string as NSString).length, length: 0)
            textView.insertText("\n\nparágrafo", replacementRange: end)
        }
        #expect(undoStep(undoManager) { controller.replacePending(tokenA, with: "![a](a.png)") })
        #expect(textView.string == "antes\n\n![a](a.png)\n\nparágrafo")

        undoManager.undo()
        #expect(textView.string == "antes\n\n![a](a.png)")
        undoManager.undo()
        #expect(textView.string == "antes")
        undoManager.redo()
        #expect(textView.string == "antes\n\n![a](a.png)")
        undoManager.redo()
        #expect(textView.string == "antes\n\n![a](a.png)\n\nparágrafo")
    }

    @Test("Duas colagens concluídas em ordem inversa desfazem uma por vez sem destruir a outra")
    func undoPreservesSecondPasteFinishedFirst() throws {
        let (textView, controller, window) = makeEditor(text: "antes")
        let undoManager = try #require(window.undoManager)
        undoManager.groupsByEvent = false
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        let sourceA = NoteImagePaste.Piece.image(.data(try TestImage.png(width: 8, height: 8), fileExtension: "png"))
        let sourceB = NoteImagePaste.Piece.image(.data(try TestImage.png(width: 6, height: 6), fileExtension: "png"))

        let tokenA = try #require(undoStep(undoManager) { controller.insert([sourceA]).first?.token })
        let tokenB = try #require(undoStep(undoManager) { controller.insert([sourceB]).first?.token })

        // B termina antes de A.
        #expect(undoStep(undoManager) { controller.replacePending(tokenB, with: "![b](b.png)") })
        #expect(undoStep(undoManager) { controller.replacePending(tokenA, with: "![a](a.png)") })
        #expect(textView.string == "antes\n\n![a](a.png)\n\n![b](b.png)")

        undoManager.undo()
        #expect(textView.string == "antes\n\n![a](a.png)")
        undoManager.undo()
        #expect(textView.string == "antes")
        undoManager.redo()
        #expect(textView.string == "antes\n\n![a](a.png)")
        undoManager.redo()
        #expect(textView.string == "antes\n\n![a](a.png)\n\n![b](b.png)")
    }

    @Test("Desfazer colagem antes de chegar mantém demais passos do histórico acessíveis")
    func cancelledPastePreservesEarlierUndoHistory() throws {
        let (textView, controller, window) = makeEditor(text: "zero")
        let undoManager = try #require(window.undoManager)
        undoManager.groupsByEvent = false
        undoStep(undoManager) {
            textView.insertText(" antes", replacementRange: NSRange(location: 4, length: 0))
        }
        #expect(textView.string == "zero antes")

        let source = NoteImagePaste.Piece.image(.data(try TestImage.png(width: 8, height: 8), fileExtension: "png"))
        let token = try #require(undoStep(undoManager) { controller.insert([source]).first?.token })
        undoManager.undo()
        #expect(textView.string == "zero antes")
        #expect(!controller.replacePending(token, with: "![x](f.png)"))
        #expect(undoManager.canRedo == false)
        #expect(undoManager.canUndo)

        undoManager.undo()
        #expect(textView.string == "zero")
        #expect(undoManager.canRedo)
        undoManager.redo()
        #expect(textView.string == "zero antes")
        #expect(undoManager.canRedo == false)
    }

    @Test func appendAtEndSeparatesImageWithBlankLine() throws {
        let (textView, controller, _) = makeEditor(text: "texto")
        textView.setSelectedRange(NSRange(location: 0, length: 0))

        let tokens = controller.appendAtEnd([.image(.data(try TestImage.png(width: 4, height: 4), fileExtension: "png"))])

        let token = try #require(tokens.first?.token)
        #expect(textView.string == "texto\n\n" + NoteImageMarkup.pendingLine(token: token))
    }

    @Test func cancelOperationCallsOnEscape() {
        let (textView, _, _) = makeEditor()
        var escaped = false
        textView.onEscape = { escaped = true }
        textView.cancelOperation(nil)
        #expect(escaped)
    }
}
