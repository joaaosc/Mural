import Foundation

/// Retângulo no mural, em pontos do mural, independente de SwiftUI: canto de cima à esquerda e tamanho.
public struct BoardRect: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let zero = BoardRect(x: 0, y: 0, width: 0, height: 0)

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var area: Double { max(0, width) * max(0, height) }
    /// Sem área: largura ou altura zero (ou negativa).
    public var isEmpty: Bool { width <= 0 || height <= 0 }

    /// Área em comum com `other`; zero quando não se tocam ou só encostam pela borda.
    public func overlapArea(with other: BoardRect) -> Double {
        let width = min(maxX, other.maxX) - max(minX, other.minX)
        let height = min(maxY, other.maxY) - max(minY, other.minY)
        guard width > 0, height > 0 else { return 0 }
        return width * height
    }

    /// O mesmo retângulo deslocado.
    public func offsetBy(dx: Double, dy: Double) -> BoardRect {
        BoardRect(x: x + dx, y: y + dy, width: width, height: height)
    }
}
