import CoreGraphics
import SwiftUI

@testable import Mural

extension CanvasZoomController {
    /// Põe o controlador na geometria que o `ScrollView` relataria: área útil `viewport`, rolagem `offset`, sem recuos e com a área
    /// rolável ainda sem medida, a não ser que o teste a dê.
    func place(viewport: CGSize, offset: CGPoint = .zero, contentSize: CGSize = .zero, insets: EdgeInsets = EdgeInsets()) {
        apply(CanvasScrollMetrics(contentOffset: offset, containerSize: viewport, contentSize: contentSize, contentInsets: insets))
    }
}
