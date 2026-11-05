import AppKit
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Referência a um arquivo ou pasta do Mac: ícone do tipo, nome, caminho abreviado e tamanho. Horizontal (280 × 72), como a
/// ficha de um arquivo; o estado "não encontrado" (esmaecido, com faixa) vem do `CardButton`, que também lê o rótulo.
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
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let path = reference.path {
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(Self.sizeText(for: reference))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .paperSheet()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reference.displayName)
    }

    /// O ícone do tipo guardado: não toca o disco (o alvo pode estar fora do alcance ou sem acesso nesta sandbox).
    static func icon(for reference: FileReferenceInfo) -> NSImage {
        if reference.isDirectory { return NSWorkspace.shared.icon(for: .folder) }
        let type = reference.typeIdentifier.flatMap { UTType($0) } ?? .data
        return NSWorkspace.shared.icon(for: type)
    }

    /// "2,3 MB" ou "Pasta".
    static func sizeText(for reference: FileReferenceInfo) -> String {
        if reference.isDirectory { return "Pasta" }
        guard let byteCount = reference.byteCount else { return "Arquivo" }
        return ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }

    /// Mensagem da faixa quando o alvo sumiu; `nil` quando está ao alcance.
    static func missingMessage(for reference: FileReferenceInfo) -> String? {
        guard reference.isMissing else { return nil }
        return reference.isDirectory ? "Pasta não encontrada" : "Arquivo não encontrado"
    }
}

#if DEBUG
#Preview("Referência a arquivo", traits: .fixedLayout(width: 320, height: 110)) {
    FileReferenceCard(
        reference: FileReferenceInfo(
            displayName: "Relatório anual com um nome bem comprido.pdf", byteCount: 2_400_000,
            typeIdentifier: "com.adobe.pdf", path: NSHomeDirectory() + "/Documents/Relatórios/2026")
    )
    .frame(width: 280, height: 72)
    .padding(20)
}
#endif
