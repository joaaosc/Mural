import AppKit
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Delegado do mural para o que o `URL` não cobre: os tipos privados do app Música (ponto real da soltura incluído) e o
/// áudio prometido do Gravador (promessa de arquivo, sem `public.file-url`). Arquivo de áudio do Finder segue pela URL.
struct MusicDropDelegate: DropDelegate {
    static let acceptedTypeIdentifiers = MusicPasteboardReader.dropTypeIdentifiers + [UTType.audio.identifier]

    let receive: ([MusicDraft], CGPoint) -> Bool
    let receiveAudio: ([NSItemProvider], CGPoint) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: MusicPasteboardReader.dropTypeIdentifiers)
            || PromisedAudioReceiver.shouldAcceptPromisedAudio(
                hasAudio: info.hasItemsConforming(to: [UTType.audio.identifier]),
                hasFileURL: info.hasItemsConforming(to: [UTType.fileURL.identifier]))
    }

    func performDrop(info: DropInfo) -> Bool {
        let drafts = MusicPasteboardReader.drafts(from: NSPasteboard(name: .drag))
        if !drafts.isEmpty { return receive(drafts, info.location) }
        guard !info.hasItemsConforming(to: [UTType.fileURL.identifier]) else { return false }
        let providers = info.itemProviders(for: [UTType.audio.identifier])
        return !providers.isEmpty && receiveAudio(providers, info.location)
    }
}
