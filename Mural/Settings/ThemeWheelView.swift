import Foundation
import SwiftUI

/// A roda de matiz e saturação do tema próprio. O matiz é o ângulo (0 graus no alto, no sentido horário) e a saturação, a
/// distância ao centro; o desenho vem de um shader (`muralThemeWheel`), que pinta o tom que o mural teria em cada ponto.
///
/// Os números são os da receita (`PaletteRecipe`): matiz em graus inteiros e saturação em centésimos, de 0 até o teto do
/// tema próprio. A roda não grava nada: quem a usa ouve `onEditingChanged` (o ponteiro começou ou terminou o ajuste) e
/// decide quando gravar.
///
/// Acessível sem ponteiro: com o foco, as setas mudam o matiz (esquerda e direita) e a saturação (para cima e para baixo),
/// de 5 em 5, ou de 1 em 1 com Option; para o VoiceOver é um ajustável (matiz) com duas ações nomeadas (saturação).
struct ThemeWheelView: View {
    @Binding var hue: Double
    @Binding var saturation: Double
    let identifier: String
    var onEditingChanged: @MainActor (Bool) -> Void = { _ in }

    @FocusState private var isFocused: Bool
    @State private var isDragging = false

    static let diameter: CGFloat = 156
    /// A luminosidade HSL fixa da roda: um tom médio-claro, parecido com o do mural no claro.
    static let lightness = 0.72
    private static let maximumSaturation = PaletteRecipe.customSaturationRange.upperBound
    /// Quanto uma seta (graus ou pontos de saturação) e uma seta com Option mexem.
    private static let coarseStep = 5.0
    private static let fineStep = 1.0

    var body: some View {
        Rectangle()
            .fill(.white)
            .frame(width: Self.diameter, height: Self.diameter)
            .colorEffect(
                ShaderLibrary.default.muralThemeWheel(
                    .float2(Self.diameter, Self.diameter), .float(Float(Self.lightness)),
                    .float(Float(Self.maximumSaturation)))
            )
            .overlay { Circle().strokeBorder(.separator) }
            .overlay { thumb }
            .overlay {
                if isFocused { Circle().strokeBorder(.tint, lineWidth: 2).padding(-4) }
            }
            .contentShape(.circle)
            .gesture(drag)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(phases: [.down, .repeat]) { handle($0) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Roda de cor")
            .accessibilityValue(spokenValue)
            .accessibilityHint("Mude o matiz e a saturação do tema")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: nudgeHue(by: Self.coarseStep)
                case .decrement: nudgeHue(by: -Self.coarseStep)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Aumentar a saturação") { nudgeSaturation(by: Self.coarseStep) }
            .accessibilityAction(named: "Diminuir a saturação") { nudgeSaturation(by: -Self.coarseStep) }
            .accessibilityIdentifier(identifier)
    }

    /// A bolinha na cor escolhida, no ponto do matiz e da saturação atuais.
    private var thumb: some View {
        let reach = Self.diameter / 2 * min(saturation / Self.maximumSaturation, 1)
        let angle = Angle.degrees(hue).radians
        return Circle()
            .fill(PaletteRGB.hsl(hue: hue, saturation: saturation, lightness: Self.lightness).color())
            .frame(width: 16, height: 16)
            .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
            .offset(x: reach * sin(angle), y: -reach * cos(angle))
            .allowsHitTesting(false)
    }

    /// O que o VoiceOver fala como valor.
    private var spokenValue: String {
        String(
            localized: "matiz \(Int(hue.rounded())) graus, saturação \(Int((saturation * 100).rounded())) por cento",
            comment: "Valor falado da roda de cor; matiz é dado em graus e saturação em porcentagem."
        )
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    onEditingChanged(true)
                }
                move(to: value.location)
            }
            .onEnded { value in
                move(to: value.location)
                isDragging = false
                onEditingChanged(false)
            }
    }

    /// Leva o matiz e a saturação ao ponto tocado. No centro o ângulo não existe: o matiz fica como estava e só a
    /// saturação vai a zero. Fora do círculo, vale a borda.
    private func move(to point: CGPoint) {
        let radius = Self.diameter / 2
        let dx = point.x - radius
        let dy = point.y - radius
        let distance = hypot(dx, dy)
        if distance > 1 {
            let degrees = atan2(dx, -dy) * 180 / .pi
            hue = (degrees.rounded() + 360).truncatingRemainder(dividingBy: 360)
        }
        saturation = Self.rounded(min(distance / radius, 1) * Self.maximumSaturation)
    }

    private func nudgeHue(by degrees: Double) {
        hue = (hue + degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// `points` em pontos percentuais de saturação.
    private func nudgeSaturation(by points: Double) {
        saturation = Self.rounded(min(max(saturation + points / 100, 0), Self.maximumSaturation))
    }

    private static func rounded(_ saturation: Double) -> Double {
        (saturation * 100).rounded() / 100
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        let step = press.modifiers.contains(.option) ? Self.fineStep : Self.coarseStep
        switch press.key {
        case .leftArrow: nudgeHue(by: -step)
        case .rightArrow: nudgeHue(by: step)
        case .upArrow: nudgeSaturation(by: step)
        case .downArrow: nudgeSaturation(by: -step)
        default: return .ignored
        }
        return .handled
    }
}

#if DEBUG
#Preview("Roda do tema próprio") {
    @Previewable @State var recipe = PaletteRecipe.customDefault
    ThemeWheelView(hue: $recipe.hue, saturation: $recipe.saturation, identifier: "preview-wheel")
        .padding(24)
}
#endif
