import Foundation

/// Formas de onda já calculadas, só em memória: cada gravação é lida uma vez, não a cada vez que o cartão reaparece. A chave é o
/// arquivo mais a data de modificação, então um arquivo trocado no mesmo endereço é recalculado. O `NSCache` se esvazia sozinho
/// quando a memória do Mac aperta; nesse caso a forma de onda é refeita quando o cartão voltar.
@MainActor
final class AudioWaveformCache {
    static let shared = AudioWaveformCache()

    private final class Entry {
        let modified: Date?
        let peaks: [Float]

        init(modified: Date?, peaks: [Float]) {
            self.modified = modified
            self.peaks = peaks
        }
    }

    private let cache = NSCache<NSURL, Entry>()

    /// Resposta imediata, sem tocar o disco, para o cartão que reaparece não piscar; `nil` quando é preciso calcular. Não confere
    /// a data de modificação: quem chama confirma depois com `peaks(for:)`.
    func cachedPeaks(for url: URL) -> [Float]? {
        cache.object(forKey: url as NSURL)?.peaks
    }

    /// Os picos do arquivo: os do cache, se ele não mudou desde o cálculo, ou lidos agora (fora do ator principal). `nil` se o
    /// arquivo não abre, não é áudio legível ou a tarefa foi cancelada; nada disso é guardado, então a próxima tentativa lê de novo.
    func peaks(for url: URL) async -> [Float]? {
        let modified = await AudioWaveform.modificationDate(of: url)
        if let entry = cache.object(forKey: url as NSURL), entry.modified == modified { return entry.peaks }
        guard let peaks = await AudioWaveform.load(url) else { return nil }
        cache.setObject(Entry(modified: modified, peaks: peaks), forKey: url as NSURL)
        return peaks
    }
}
