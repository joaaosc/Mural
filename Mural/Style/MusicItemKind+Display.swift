import MuralKit
import SwiftUI

extension MusicItemKind {
    /// Nome do tipo, para a linha do cartão e para a acessibilidade.
    var displayName: String {
        switch self {
        case .album: String(localized: "Álbum", comment: "Tipo de item do Apple Music")
        case .song: String(localized: "Música", comment: "Tipo de item do Apple Music: uma faixa")
        case .playlist: String(localized: "Playlist", comment: "Tipo de item do Apple Music")
        case .station: String(localized: "Estação", comment: "Tipo de item do Apple Music: estação de rádio")
        }
    }

    /// Símbolo do tipo, usado na linha do cartão e no lugar da capa que falta.
    var symbol: String {
        switch self {
        case .album: "square.stack"
        case .song: "music.note"
        case .playlist: "music.note.list"
        case .station: "dot.radiowaves.left.and.right"
        }
    }
}

extension MusicSnapshot {
    /// Linha curta sob o título: "Álbum · 12 faixas", "Música · 3:33", "Playlist" ou "Estação".
    var detailLine: String {
        detailValue.map {
            String(
                localized: "\(kind.displayName) · \($0)",
                comment: "Linha do cartão de música. Os valores são o tipo e o detalhe, como Álbum · 12 faixas.")
        } ?? kind.displayName
    }

    /// A parte de valor de `detailLine`, sem o nome do tipo: "12 faixas" ou "3:33"; `nil` quando não há.
    var detailValue: String? {
        switch kind {
        case .album:
            guard let trackCount, trackCount >= 0 else { return nil }
            return String(localized: "\(trackCount) faixas", comment: "Quantas faixas tem o álbum; o valor é a quantidade")
        case .song:
            // Acima do teto a conversão para inteiro poderia travar; mostra só o nome, como para valor inválido.
            guard let duration, duration >= 0, duration <= Self.maxDisplayedDuration else { return nil }
            return Self.clock(duration)
        case .playlist, .station:
            return nil
        }
    }

    /// Teto (em segundos) da duração exibida; comparação falsa para NaN, então valor inválido também cai fora.
    static let maxDisplayedDuration: TimeInterval = 10_000_000

    /// Duração como "m:ss" ou, a partir de uma hora, "h:mm:ss".
    static func clock(_ duration: TimeInterval) -> String {
        let total = Int(min(max(duration, 0), maxDisplayedDuration).rounded())
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let seconds = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Ano de lançamento (os quatro primeiros dígitos de `releaseDate`), se houver.
    var releaseYear: String? {
        guard let prefix = releaseDate?.prefix(4), prefix.count == 4, prefix.allSatisfy(\.isASCII), prefix.allSatisfy(\.isNumber)
        else { return nil }
        return String(prefix)
    }
}

extension PaletteRGB {
    fileprivate init?(muralHex text: String?) {
        guard let hex = MusicSnapshot.normalizedHex(text), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}

extension Color {
    /// A cor da capa só vale se houver contraste para texto pequeno.
    static func readable(_ preferred: String?, onHex background: String?) -> Color? {
        guard let paper = PaletteRGB(muralHex: background) else { return nil }
        if let ink = PaletteRGB(muralHex: preferred), PaletteRGB.contrastRatio(ink, paper) >= 4.5 {
            return ink.color()
        }
        return PaletteRGB.contrastRatio(.black, paper) >= PaletteRGB.contrastRatio(.white, paper) ? .black : .white
    }

    init?(muralHex text: String?) {
        guard let rgb = PaletteRGB(muralHex: text) else { return nil }
        self = rgb.color()
    }
}
