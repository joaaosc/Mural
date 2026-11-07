import Foundation

/// Formas de onda já calculadas, só em memória: cada gravação é lida uma vez, não a cada vez que o cartão reaparece. A chave é o
/// arquivo mais a data de modificação, então um arquivo trocado no mesmo endereço é recalculado. O `NSCache` se esvazia sozinho
/// quando a memória do Mac aperta; nesse caso a forma de onda é refeita quando o cartão voltar. O arquivo que não deu forma de onda
/// também é lembrado (pelo mesmo endereço e data), para não ser lido de novo a cada vez que o cartão aparece. Só o mural do próprio
/// usuário gera forma de onda, e no máximo `maximumReads` arquivos são lidos ao mesmo tempo.
@MainActor
final class AudioWaveformCache {
    static let shared = AudioWaveformCache()

    /// Como a forma de onda de um arquivo é calculada; os testes trocam por uma versão contada ou controlada.
    typealias Loader = @Sendable (URL) async -> [Float]?

    /// Quantos arquivos ilegíveis são lembrados de uma vez; passando disso, os mais antigos são esquecidos.
    static let maximumFailures = 128

    /// Quantas leituras de arquivo correm ao mesmo tempo; as outras esperam a vez, em ordem.
    static let maximumReads = 2

    /// Um arquivo numa data de modificação: trocar o arquivo muda a chave e libera uma nova tentativa.
    private struct Version: Hashable {
        let url: URL
        let modified: Date?
    }

    private final class Entry {
        let modified: Date?
        let peaks: [Float]

        init(modified: Date?, peaks: [Float]) {
            self.modified = modified
            self.peaks = peaks
        }
    }

    private let cache = NSCache<NSURL, Entry>()
    /// Os arquivos que não deram forma de onda, do mais antigo ao mais novo. Um arquivo que não abre continuaria sem abrir.
    private var failures: [Version] = []
    private let load: Loader
    private let reads = DecodeLimiter(limit: AudioWaveformCache.maximumReads)

    init(load: @escaping Loader = { await AudioWaveform.load($0) }) {
        self.load = load
    }

    /// Quantos arquivos ilegíveis estão lembrados agora (para o teste do teto).
    var rememberedFailures: Int { failures.count }

    /// Resposta imediata, sem tocar o disco, para o cartão que reaparece não piscar; `nil` quando é preciso calcular ou o mural é de
    /// outra pessoa. Não confere a data de modificação: quem chama confirma depois com `peaks(for:isOwnBoard:)`.
    func cachedPeaks(for url: URL, isOwnBoard: Bool) -> [Float]? {
        guard isOwnBoard else { return nil }
        return cache.object(forKey: url as NSURL)?.peaks
    }

    /// Os picos do arquivo: os do cache, se ele não mudou desde o cálculo, ou lidos agora (fora do ator principal, na fila de
    /// leituras). `nil` se o mural é de outra pessoa (o arquivo nem é aberto), se o arquivo não abre, não é áudio legível ou passa do
    /// teto de tamanho, ou se a tarefa foi cancelada. O arquivo ilegível fica lembrado até a data de modificação mudar; a leitura
    /// cancelada não conta como falha (o arquivo pode estar bom), então a próxima tentativa lê de novo.
    func peaks(for url: URL, isOwnBoard: Bool) async -> [Float]? {
        // Mural de outra pessoa (zona compartilhada, arquivo importado): o áudio não é decodificado só por estar na tela.
        guard isOwnBoard else { return nil }
        let modified = await AudioWaveform.modificationDate(of: url)
        if let entry = cache.object(forKey: url as NSURL), entry.modified == modified { return entry.peaks }
        let version = Version(url: url, modified: modified)
        if failures.contains(version) { return nil }
        // `false` é o cartão que saiu da tela enquanto esperava na fila: não lê o arquivo e não ocupa vaga.
        guard await reads.acquire() else { return nil }
        let loaded = await load(url)
        await reads.release()
        guard let peaks = loaded else {
            if !Task.isCancelled { remember(failure: version) }
            return nil
        }
        cache.setObject(Entry(modified: modified, peaks: peaks), forKey: url as NSURL)
        return peaks
    }

    private func remember(failure version: Version) {
        failures.removeAll { $0 == version }
        failures.append(version)
        if failures.count > Self.maximumFailures { failures.removeFirst() }
    }
}
