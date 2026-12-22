import AppKit
import Darwin
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Referência a um arquivo ou pasta do Mac: ícone do tipo, nome, caminho abreviado e tamanho. Horizontal (240 × 120), como a
/// ficha de um arquivo; o estado "não encontrado" esmaece o cartão e reserva embaixo o espaço da faixa que o `CardButton` põe por cima.
struct FileReferenceCard: View {
    let reference: FileReferenceInfo

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: Self.icon(for: reference))
                .resizable()
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(reference.displayName)
                    .font(CardType.title)
                    .lineLimit(2)
                    .layoutPriority(1)
                    .truncationMode(.middle)
                if let path = reference.path {
                    Text(Self.displayPath(path))
                        .font(CardType.caption)
                        .foregroundStyle(Theme.cardMetadata)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                // Com a faixa de aviso embaixo, a linha de tamanho não cabe (e o aviso já diz o essencial).
                if !reference.isMissing {
                    Text(Self.sizeText(for: reference))
                        .font(CardType.caption)
                        .foregroundStyle(Theme.cardMetadata)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        // A faixa tem `MissingTargetStrip.height`; o `paperSheet` já deixa 10 pt de margem.
        .padding(.bottom, reference.isMissing ? MissingTargetStrip.height - 10 : 0)
        .paperSheet()
        .dimmedWhenMissing(reference.isMissing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reference.displayName)
    }

    /// O ícone do tipo guardado: não toca o disco (o alvo pode estar fora do alcance ou sem acesso nesta sandbox).
    /// Memorizado por tipo: o `body` roda a cada mudança e `NSWorkspace.icon(for:)` não é de graça.
    static func icon(for reference: FileReferenceInfo) -> NSImage {
        let key = reference.isDirectory ? "public.folder" : (reference.typeIdentifier ?? "public.data")
        if let cached = iconCache[key] { return cached }
        let type: UTType = reference.isDirectory ? .folder : (reference.typeIdentifier.flatMap { UTType($0) } ?? .data)
        let icon = NSWorkspace.shared.icon(for: type)
        iconCache[key] = icon
        return icon
    }

    private static var iconCache: [String: NSImage] = [:]

    /// A casa REAL da pessoa: na sandbox `NSHomeDirectory()` é o contêiner do app, então o `~` abreviado não aparece.
    private static let realHome: String? = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) }

    /// O caminho com `~` no lugar da pasta pessoal.
    static func displayPath(_ path: String, home: String? = realHome) -> String {
        guard let home, !home.isEmpty else { return path }
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// "2,3 MB" ou "Pasta".
    static func sizeText(for reference: FileReferenceInfo) -> String {
        if reference.isDirectory { return String(localized: "Pasta", comment: "Tipo de uma referência a pasta do Mac, no cartão") }
        guard let byteCount = reference.byteCount else {
            return String(localized: "Arquivo", comment: "Tipo de uma referência a arquivo do Mac, quando o tamanho é desconhecido")
        }
        return byteFormatter.string(fromByteCount: byteCount)
    }

    /// Mensagem da faixa quando o alvo sumiu; `nil` quando está ao alcance.
    static func missingMessage(for reference: FileReferenceInfo) -> String? {
        guard reference.isMissing else { return nil }
        return reference.isDirectory
            ? String(localized: "Pasta não encontrada", comment: "Faixa do cartão: a pasta sumiu do Mac")
            : String(localized: "Arquivo não encontrado", comment: "Faixa do cartão: o arquivo sumiu do Mac")
    }
}

#if DEBUG
#Preview("Referência a arquivo", traits: .fixedLayout(width: 320, height: 110)) {
    FileReferenceCard(
        reference: FileReferenceInfo(
            displayName: "Relatório anual com um nome bem comprido.pdf", byteCount: 2_400_000,
            typeIdentifier: "com.adobe.pdf", path: NSHomeDirectory() + "/Documents/Relatórios/2026")
    )
    .frame(width: 240, height: 120)
    .padding(20)
}
#endif
