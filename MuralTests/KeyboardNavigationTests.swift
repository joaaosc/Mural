import AppKit
import Carbon.HIToolbox
import Testing

@testable import Mural

@Suite("Navegação pelo teclado")
@MainActor
struct KeyboardNavigationTests {
    @Test("Tab liga e clique desliga")
    func tabAndClick() throws {
        let navigation = KeyboardNavigation()
        #expect(!navigation.isActive)

        navigation.observe(try key(kVK_Tab))
        #expect(navigation.isActive)

        navigation.observe(try mouse(.leftMouseDown))
        #expect(!navigation.isActive)
    }

    @Test("Outras teclas não ligam nem desligam", arguments: [kVK_Escape, kVK_LeftArrow, kVK_Space, kVK_Return])
    func otherKeys(keyCode: Int) throws {
        let navigation = KeyboardNavigation()
        navigation.observe(try key(keyCode))
        #expect(!navigation.isActive)

        navigation.observe(try key(kVK_Tab))
        navigation.observe(try key(keyCode))
        #expect(navigation.isActive)
    }

    @Test("Tab dentro de um texto é digitação")
    func tabInsideText() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        window.contentView = text
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        #expect(window.makeFirstResponder(text))

        let navigation = KeyboardNavigation()
        navigation.observe(try key(kVK_Tab, in: window))
        #expect(!navigation.isActive)
    }

    private func key(_ code: Int, in window: NSWindow? = nil) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))
    }

    private func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
    }
}
