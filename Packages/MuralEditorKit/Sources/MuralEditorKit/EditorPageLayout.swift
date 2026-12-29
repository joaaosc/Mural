import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

struct EditorPageLayout: Equatable {
    var position: TextAlignment = .center
    var columnWidth = 720
    var imageWidth = 0

    var alignment: Alignment {
        switch position {
        case .leading: .topLeading
        case .center: .top
        case .trailing: .topTrailing
        }
    }
    var maxPixelWidth: Int? { imageWidth > 0 ? imageWidth : nil }
}

struct EditorPageControls: View {
    @Binding var page: EditorPageLayout

    var body: some View {
        Menu {
            Picker(String(localized: "Posição da coluna", bundle: #bundle), selection: $page.position) {
                Text("À esquerda", bundle: #bundle).tag(TextAlignment.leading)
                Text("Centralizada", bundle: #bundle).tag(TextAlignment.center)
                Text("À direita", bundle: #bundle).tag(TextAlignment.trailing)
            }
            Picker(String(localized: "Largura da coluna", bundle: #bundle), selection: $page.columnWidth) {
                ForEach([480, 720, 960], id: \.self) { width in
                    Text(verbatim: "\(width) pt").tag(width)
                }
            }
            Divider()
            Picker(String(localized: "Largura das imagens", bundle: #bundle), selection: $page.imageWidth) {
                Text("Original", bundle: #bundle).tag(0)
                ForEach([320, 640, 1024], id: \.self) { width in
                    Text(verbatim: "\(width) px").tag(width)
                }
            }
        } label: {
            Label(String(localized: "Ajustar a página", bundle: #bundle), systemImage: "text.alignleft")
                .labelStyle(.iconOnly)
        }
        .menuIndicator(.hidden)
        .help(String(localized: "A posição e a largura da coluna afetam apenas a visualização.", bundle: #bundle))
        .accessibilityIdentifier("editor-page-layout")
    }
}

/// Só a pausa da digitação refaz a prévia. O campo e o histórico de desfazer continuam montados.
struct EditorExportPreview: View {
    let document: TextEditorDocument
    let fonts: EditorFonts
    let page: EditorPageLayout
    @State private var rendered: String?
    @State private var failed = false

    var body: some View {
        ScrollView {
            if failed {
                Text("Prévia indisponível. Confira os anexos do texto.", bundle: #bundle).foregroundStyle(.secondary)
            } else if let rendered {
                MarkdownPreview(text: rendered)
                    .stretchMarkdownStyle(.editorPreview(fonts))
                    .mathFontMetrics(MathFontMetrics(body: fonts.body.pointSize, headings: [fonts.heading.pointSize]))
                    .stretchMarkdownImage { image in
                        if let photo = document.previewImage(path: image.source) {
                            Image(nsImage: photo)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: min(photo.size.width, CGFloat(page.maxPixelWidth ?? .max)))
                                .accessibilityLabel(image.alt)
                        } else {
                            Text(verbatim: image.alt)
                        }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .padding(.bottom, TextEditorWordCount.reservedHeight)
            }
        }
        .frame(maxWidth: CGFloat(page.columnWidth))
        .frame(maxWidth: .infinity, alignment: page.alignment)
        .accessibilityIdentifier("text-editor-preview")
        .task(id: document.text) {
            do {
                try await Task.sleep(for: .milliseconds(180))
                let draft = TextEditorDraft.Contents(document)
                let text = try await EditorMarkdownExport(contents: draft, maxPixelWidth: nil).preview()
                try Task.checkCancellation()
                rendered = text
                failed = false
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
