import Foundation

/// Um traço de tinta desenhado à mão livre diretamente no mural, como uma camada por cima do fundo (`Board.ink`).
///
/// A unidade é o traço inteiro: o apagador tira traços, nunca pedaços de um traço, e desfazer devolve o traço como era. Por isso
/// o traço não tem campos editáveis depois de desenhado: ele existe ou não existe.
///
/// No arquivo, os pontos vão como uma lista simples de números (`[x0, y0, x1, y1, ...]`) em vez de um objeto por ponto: um
/// mural com centenas de traços tem dezenas de milhares de pontos, e a forma compacta deixa o `board.json` com cerca de metade
/// do tamanho.
public struct InkStroke: Codable, Identifiable, Hashable, Sendable {
    /// Teto de pontos de um traço. Um gesto deve ser simplificado antes (`InkGeometry.simplified`); o teto protege o arquivo de um
    /// traço gigante vindo de fora ou de um gesto sem simplificação.
    public static let maximumPoints = 20_000
    /// Larguras aceitas, em pontos do mural.
    public static let widthRange: ClosedRange<Double> = 0.5...64
    /// Teto de coordenadas que a leitura de um traço aceita: o dobro de `maximumPoints` pontos (cada ponto tem x e y). Um traço
    /// de fora com pontos demais ainda é lido e reduzido pela normalização; um arquivo adulterado com milhões de números falha
    /// antes de o app reservar memória para todos.
    static let maximumDecodedCoordinates = 4 * maximumPoints
    /// Os pontos são guardados com um décimo de ponto de precisão: a diferença não aparece nem com zoom, e o número curto
    /// economiza espaço no arquivo.
    static let coordinateScale = 10.0

    public var id: UUID
    /// Os pontos da linha central, na ordem em que foram desenhados, em pontos do mural (o mesmo sistema de `BoardItem.position`).
    public var points: [BoardPoint]
    /// Largura da linha, em pontos do mural.
    public var width: Double
    public var color: InkColor
    public var tool: InkTool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        points: [BoardPoint],
        width: Double,
        color: InkColor,
        tool: InkTool,
        createdAt: Date = .now
    ) {
        self.id = id
        self.points = points
        self.width = width
        self.color = color
        self.tool = tool
        self.createdAt = createdAt
    }

    /// O traço como o mural o guarda, sempre gravável e desenhável:
    /// - pontos com coordenada inválida (NaN, infinito) ou fora de ±`BoardLayout.maximumCoordinate` saem: ligar a linha até
    ///   a origem, ou até a borda da faixa, riscaria o mural com um traço que ninguém desenhou;
    /// - coordenadas negativas ficam como estão, porque o mural tem folga à esquerda e acima da origem;
    /// - cada coordenada fica com um décimo de ponto de precisão (`coordinateScale`);
    /// - mais de `maximumPoints` pontos são reduzidos de modo uniforme, sem cortar o fim do traço (`InkGeometry.downsampled`);
    /// - a largura fica em `widthRange`; uma largura inválida vira a padrão da ferramenta.
    ///
    /// Um traço sem nenhum ponto válido volta vazio: quem guarda (`Board.addStroke`, a importação) o descarta.
    public func normalized() -> InkStroke {
        var copy = self
        var cleaned: [BoardPoint] = []
        cleaned.reserveCapacity(points.count)
        for point in points {
            guard let x = Self.storedCoordinate(point.x), let y = Self.storedCoordinate(point.y) else { continue }
            cleaned.append(BoardPoint(x: x, y: y))
        }
        copy.points = InkGeometry.downsampled(cleaned, toAtMost: Self.maximumPoints)
        copy.width = width.isFinite ? min(max(width, Self.widthRange.lowerBound), Self.widthRange.upperBound) : tool.defaultWidth
        return copy
    }

    /// A coordenada como é guardada, com um décimo de ponto; `nil` se é inválida ou passa de ±`BoardLayout.maximumCoordinate`
    /// (o ponto sai). Um -0 vira 0, para o arquivo nunca gravar "-0".
    private static func storedCoordinate(_ value: Double) -> Double? {
        guard value.isFinite, abs(value) <= BoardLayout.maximumCoordinate else { return nil }
        let rounded = (value * coordinateScale).rounded() / coordinateScale
        return rounded == 0 ? 0 : rounded
    }

    // MARK: Codable

    private enum CodingKeys: String, CodingKey {
        case id, points, width, color, tool, createdAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Número a número, com o teto conferido antes de crescer a lista: um traço gigante falha sem ocupar a memória toda.
        var coordinates = try container.nestedUnkeyedContainer(forKey: .points)
        let tooMany = DecodingError.dataCorruptedError(
            forKey: .points, in: container,
            debugDescription: "Um traço tem no máximo \(Self.maximumDecodedCoordinates) coordenadas.")
        if let count = coordinates.count, count > Self.maximumDecodedCoordinates { throw tooMany }
        var points: [BoardPoint] = []
        points.reserveCapacity(min(coordinates.count ?? 0, Self.maximumDecodedCoordinates) / 2)
        while !coordinates.isAtEnd {
            guard points.count * 2 < Self.maximumDecodedCoordinates else { throw tooMany }
            let x = try coordinates.decode(Double.self)
            guard !coordinates.isAtEnd else {
                throw DecodingError.dataCorruptedError(
                    forKey: .points, in: container, debugDescription: "Os pontos de um traço vêm em pares de x e y.")
            }
            let y = try coordinates.decode(Double.self)
            points.append(BoardPoint(x: x, y: y))
        }
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            points: points,
            width: try container.decode(Double.self, forKey: .width),
            color: try container.decode(InkColor.self, forKey: .color),
            tool: try container.decode(InkTool.self, forKey: .tool),
            createdAt: try container.decode(Date.self, forKey: .createdAt))
    }

    /// Grava o traço. O mural só guarda traços normalizados, mas um valor não finito faria o `JSONEncoder` lançar e o mural
    /// inteiro deixaria de ser gravado: por segurança, um ponto com NaN ou infinito fica de fora e uma largura inválida vira a
    /// padrão da ferramenta.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        var coordinates: [Double] = []
        coordinates.reserveCapacity(points.count * 2)
        for point in points where point.x.isFinite && point.y.isFinite {
            coordinates.append(point.x)
            coordinates.append(point.y)
        }
        try container.encode(coordinates, forKey: .points)
        try container.encode(width.isFinite ? width : tool.defaultWidth, forKey: .width)
        try container.encode(color, forKey: .color)
        try container.encode(tool, forKey: .tool)
        try container.encode(createdAt, forKey: .createdAt)
    }
}

/// A ferramenta que desenhou o traço. Guardada pelo nome (`"pen"`, `"marker"`, `"highlighter"`).
public enum InkTool: String, Codable, Sendable, CaseIterable {
    /// Caneta: linha fina e opaca.
    case pen
    /// Marcador: linha mais grossa.
    case marker
    /// Marca-texto: linha larga, em geral com cor translúcida, para destacar o que está embaixo.
    case highlighter

    /// A largura inicial da ferramenta, em pontos do mural; também é a que um traço com largura inválida recebe.
    public var defaultWidth: Double {
        switch self {
        case .pen: 2
        case .marker: 6
        case .highlighter: 16
        }
    }
}

/// A cor de um traço, em vermelho, verde, azul e opacidade de 0 a 255. Guardada como texto `"#RRGGBBAA"`, que qualquer pessoa
/// lê no arquivo e que não depende do espaço de cor de cada tela.
public struct InkColor: Codable, Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let black = InkColor(red: 0, green: 0, blue: 0)

    /// Lê `"#RRGGBB"` (opaca) ou `"#RRGGBBAA"`, com letras maiúsculas ou minúsculas.
    /// - Returns: `nil` sem o `#`, com outro tamanho ou com algo que não é dígito hexadecimal (inclusive sinais, que a conversão
    ///   de inteiros do Swift aceitaria).
    public init?(hex: String) {
        let bytes = Array(hex.utf8)
        guard bytes.first == UInt8(ascii: "#"), bytes.count == 7 || bytes.count == 9 else { return nil }
        var values: [UInt8] = []
        values.reserveCapacity(4)
        var index = 1
        while index < bytes.count {
            guard let high = Self.hexValue(bytes[index]), let low = Self.hexValue(bytes[index + 1]) else { return nil }
            values.append(high << 4 | low)
            index += 2
        }
        self.init(red: values[0], green: values[1], blue: values[2], alpha: values.count == 4 ? values[3] : 255)
    }

    /// A cor como é guardada: `"#RRGGBBAA"`, com letras maiúsculas.
    public var hex: String {
        let digits = Array("0123456789ABCDEF".utf8)
        var bytes: [UInt8] = [UInt8(ascii: "#")]
        for component in [red, green, blue, alpha] {
            bytes.append(digits[Int(component >> 4)])
            bytes.append(digits[Int(component & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let color = InkColor(hex: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Cor de traço inválida: \(text)")
        }
        self = color
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}
