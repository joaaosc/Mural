import MuralKit
import SwiftUI

/// Página de uma referência a arquivo: a mesma ficha do cartão em tamanho de leitura, com "Mostrar no Finder" e "Abrir".
struct FileReferenceDetailView: View {
    let item: BoardItem
    let model: BoardModel

    var body: some View {
        if let reference = item.fileReference {
            let available = !reference.isMissing && reference.bookmark != nil
            VStack(spacing: 14) {
                Image(nsImage: FileReferenceCard.icon(for: reference))
                    .resizable()
                    .frame(width: 96, height: 96)
                    .opacity(reference.isMissing ? 0.5 : 1)
                    .accessibilityHidden(true)
                Text(reference.displayName)
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
                if let path = reference.path {
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                Text(FileReferenceCard.sizeText(for: reference)).foregroundStyle(.secondary)
                if let message = FileReferenceCard.missingMessage(for: reference) {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                }
                HStack {
                    Button("Mostrar no Finder") { FileReferenceOpener.reveal(item, in: model) }
                        .accessibilityIdentifier("file-reference-reveal")
                    Button("Abrir") { FileReferenceOpener.open(item, in: model) }
                        .accessibilityIdentifier("file-reference-open")
                }
                .disabled(!available)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 110)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(item.title)
        }
    }
}
