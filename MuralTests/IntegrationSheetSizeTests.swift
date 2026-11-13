import AppKit
import SwiftUI
import Testing

@testable import Mural

/// As folhas de "adicionar por app" (Livros, Lugares, Atalhos, Gravador, Calendário e Lembretes) passam todas por
/// `integrationSheetSize`. No macOS 27.3 só `.fitted` deixa a folha redimensionável pela pessoa: `.form` a prende no tamanho ideal
/// mesmo com mínimo e máximo no `frame`. A prova olha a folha de verdade (janela fora da tela), não o modificador.
@Suite("Tamanho das folhas de integração")
@MainActor
struct IntegrationSheetSizeTests {
    private struct Host: View {
        var body: some View {
            Color.clear.frame(width: 700, height: 500)
                .sheet(isPresented: .constant(true)) { Text("folha").integrationSheetSize() }
        }
    }

    private final class OffscreenWindow: NSWindow {
        // Sem isto o AppKit puxaria a janela de volta para dentro da tela.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    @Test("A folha abre redimensionável, com mínimo 440 × 320 e máximo 1 100 × 900")
    func sheetIsResizableWithinLimits() async throws {
        let window = OffscreenWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: 700, height: 500), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host())
        window.orderFront(nil)
        defer { window.close() }

        // A folha anexa-se depois de alguns ciclos do laço de eventos: espera pela condição, com prazo folgado.
        for _ in 0..<100 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(50)) }
        let sheet = try #require(window.attachedSheet)
        #expect(sheet.styleMask.contains(.resizable))
        #expect(sheet.contentMinSize == NSSize(width: 440, height: 320))
        #expect(sheet.contentMaxSize == NSSize(width: 1_100, height: 900))
    }
}
