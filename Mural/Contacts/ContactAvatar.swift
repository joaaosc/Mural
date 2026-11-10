import MuralKit
import SwiftUI

extension Color {
    /// A cor sRGB de um `ContactTint.RGB`.
    init(_ rgb: ContactTint.RGB) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

/// Círculo da pessoa: a foto reduzida, se o arquivo está na pasta de prévias; sem ela, o monograma (as iniciais, ou um prédio para
/// uma empresa) em branco sobre um degradê suave da cor do nome (`ContactTint`), legível no claro e no escuro. Um contorno fino
/// separa o círculo do papel.
struct ContactAvatar: View {
    let contact: ContactSnapshot
    var diameter: CGFloat
    var maxPixelSize = ContactAvatar.thumbnailMaxPixelSize

    /// Tamanho em pixels em que a foto é decodificada; o mesmo que o renderizador de capas pré-aquece.
    static let thumbnailMaxPixelSize = 160

    @Environment(\.linkPreviewFiles) private var files
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if let name = contact.thumbnailFile, let url = files?.existingURL(for: name) {
                ThumbnailView(url: url, kind: .image, maxPixelSize: maxPixelSize)
            } else {
                monogram
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(Color.primary.opacity(contrast == .increased ? 0.35 : 0.12), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }

    private var monogram: some View {
        let colors = ContactTint(name: contact.displayName).monogram(dark: colorScheme == .dark)
        return LinearGradient(colors: [Color(colors.top), Color(colors.bottom)], startPoint: .top, endPoint: .bottom)
            .overlay {
                if isCompany {
                    Image(systemName: "building.2.fill")
                        .font(.system(size: diameter * 0.42, weight: .medium))
                        .foregroundStyle(.white)
                } else if contact.initials.isEmpty {
                    Image(systemName: "person.fill")
                        .font(.system(size: diameter * 0.46, weight: .medium))
                        .foregroundStyle(.white)
                } else {
                    Text(contact.initials)
                        .font(.system(size: diameter * 0.40, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                }
            }
    }

    /// Sem nome de pessoa, só a empresa: o prédio, como o app Contatos faz.
    private var isCompany: Bool {
        contact.givenName.trimmingCharacters(in: .whitespaces).isEmpty
            && contact.familyName.trimmingCharacters(in: .whitespaces).isEmpty && !(contact.organization ?? "").isEmpty
    }
}
