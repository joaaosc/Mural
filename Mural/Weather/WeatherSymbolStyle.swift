import AppKit
import SwiftUI

/// Degradês do cartão do Tempo por tipo de tempo e dia ou noite. O texto é sempre branco: os tons são escuros o bastante para isso.
enum WeatherSymbolStyle {
    /// Cores (sRGB, 0...1) do alto e do pé do degradê.
    static func stops(_ kind: WeatherKind, isDaylight: Bool) -> (top: [Double], bottom: [Double]) {
        switch (kind, isDaylight) {
        case (.clear, true): ([0.16, 0.42, 0.80], [0.10, 0.27, 0.58])
        case (.clear, false): ([0.07, 0.10, 0.28], [0.03, 0.04, 0.14])
        case (.cloudy, true): ([0.36, 0.43, 0.52], [0.25, 0.31, 0.39])
        case (.cloudy, false): ([0.20, 0.24, 0.31], [0.11, 0.14, 0.19])
        case (.rain, true): ([0.26, 0.36, 0.50], [0.16, 0.24, 0.36])
        case (.rain, false): ([0.14, 0.20, 0.31], [0.07, 0.11, 0.19])
        case (.snow, true): ([0.34, 0.46, 0.58], [0.24, 0.35, 0.47])
        case (.snow, false): ([0.20, 0.28, 0.40], [0.11, 0.17, 0.26])
        case (.storm, true): ([0.28, 0.27, 0.45], [0.17, 0.16, 0.31])
        case (.storm, false): ([0.15, 0.14, 0.28], [0.08, 0.07, 0.17])
        case (.mist, true): ([0.43, 0.46, 0.50], [0.30, 0.33, 0.37])
        case (.mist, false): ([0.23, 0.25, 0.29], [0.13, 0.14, 0.17])
        }
    }

    /// O símbolo que o serviço mandou, só se o nome tem a forma de um símbolo SF (`[a-z0-9.]{1,64}`) e o sistema o conhece; senão
    /// `cloud.fill`. O nome vem da rede: não vai direto para a interface.
    static func safeSymbolName(_ name: String) -> String {
        let valid =
            (1...64).contains(name.utf8.count) && name.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) || $0 == 46 }
        guard valid, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil else { return "cloud.fill" }
        return name
    }

    static func gradient(_ kind: WeatherKind, isDaylight: Bool) -> LinearGradient {
        let s = stops(kind, isDaylight: isDaylight)
        return LinearGradient(
            colors: [
                Color(red: s.top[0], green: s.top[1], blue: s.top[2]), Color(red: s.bottom[0], green: s.bottom[1], blue: s.bottom[2]),
            ],
            startPoint: .top, endPoint: .bottom)
    }

    /// Contraste do branco sobre um tom (fórmula da WCAG).
    static func whiteContrast(_ rgb: [Double]) -> Double {
        func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * channel(rgb[0]) + 0.7152 * channel(rgb[1]) + 0.0722 * channel(rgb[2])
        return 1.05 / (luminance + 0.05)
    }
}
