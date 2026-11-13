import CoreGraphics

/// A conta de "levar o mural até o cartão que acabou de nascer": função pura, testável sem janela.
enum NewCardReveal {
    /// O ponto do mural a pôr no meio da janela, ou `nil` quando o quadro do cartão já está inteiro na área visível (ou quando
    /// não há área visível medida ainda). Um cartão maior que a janela nunca cabe: o mural o centraliza.
    static func center(of frame: CGRect, visible: CGRect) -> CGPoint? {
        guard !visible.isEmpty, !frame.isEmpty, !visible.contains(frame) else { return nil }
        return CGPoint(x: frame.midX, y: frame.midY)
    }
}
