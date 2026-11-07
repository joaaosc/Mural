import AVFoundation
import MuralKit
import os

/// Forma de onda de uma gravação para o cartão de áudio: `barCount` picos entre 0 e 1, um por faixa do arquivo.
///
/// O custo não depende da duração: de cada faixa se leem, no máximo, `windowsPerBar` janelas curtas (`windowFrames` quadros),
/// espaçadas por igual, e a barra mostra o maior pico entre elas. O teto de uma gravação, de 5 min ou de 1 h, é de 44 × 6 = 264
/// leituras de 2 048 quadros (cerca de 540 mil quadros, 12 s de áudio a 44,1 kHz): ela não é decodificada inteira. O preço é enxergar
/// uma amostra de cada faixa, não toda ela, o que basta para um desenho de poucas dezenas de barras. Em arquivos curtos (a faixa
/// cabe nas janelas) a faixa é lida inteira.
nonisolated enum AudioWaveform {
    /// Quantas barras o cartão desenha.
    static let barCount = 44

    /// Quadros de cada janela lida (cerca de 46 ms a 44,1 kHz).
    static let windowFrames: AVAudioFrameCount = 2_048

    /// Janelas lidas por faixa, no máximo. Com uma só (a do começo da faixa), uma fala ou uma batida no meio da faixa passava
    /// despercebida e a barra ficava no piso; com seis espaçadas, qualquer trecho forte de pelo menos um quinto da faixa é visto.
    static let windowsPerBar = 6

    /// Maior arquivo de que se calcula a forma de onda (2 GiB): acima disso o cartão fica com o símbolo. Abrir um arquivo assim pode
    /// custar muito tempo e memória, e o cartão não vale esse preço.
    static let maximumFileSize: Int64 = 2 * 1_024 * 1_024 * 1_024

    /// Menor altura de uma barra (fração da altura cheia): o silêncio dá barras baixas, não zero, e o cartão nunca fica vazio.
    private static let minimumBar: Float = 0.08

    /// O pico que vira altura cheia não é menor que isto (cerca de -26 dBFS): uma gravação só de ruído de fundo não vira uma
    /// onda cheia por causa da normalização.
    private static let quietReference: Float = 0.05

    /// Teto de quadros considerados e de canais lidos. O arquivo pode vir de um mural alheio: um cabeçalho que declara um tamanho
    /// absurdo não pode estourar a conta das faixas, nem pedir um buffer de gigabytes.
    private static let maximumFrames: AVAudioFramePosition = 1 << 40
    private static let maximumChannels = 8

    /// Os picos (0…1) de uma lista de amostras, uma por faixa (as de todas as janelas lidas nela). Cada pico é o máximo absoluto das
    /// amostras dividido pelo maior de todos (no mínimo `quietReference`), com piso em `minimumBar`.
    static func peaks(ofWindows windows: [[Float]]) -> [Float] {
        let raw = windows.map(peak(of:))
        let reference = max(raw.max() ?? 0, quietReference)
        return raw.map { max($0 / reference, minimumBar) }
    }

    /// Maior valor absoluto das amostras, limitado a 1: NaN é ignorado e infinito ou estouro valem 1, então uma amostra
    /// inválida não contamina as outras faixas.
    private static func peak(of samples: [Float]) -> Float {
        samples.reduce(0) { max($0, min(abs($1), 1)) }
    }

    /// Onde começam as janelas lidas numa faixa de `span` quadros que começa em `start`: espaçadas por igual, a primeira no começo e a
    /// última acabando no fim da faixa. São no máximo `windowsPerBar`, e não mais do que as necessárias para cobri-la; uma faixa que
    /// cabe numa janela tem uma só (lida inteira).
    static func windowStarts(from start: AVAudioFramePosition, span: AVAudioFramePosition) -> [AVAudioFramePosition] {
        let length = AVAudioFramePosition(windowFrames)
        guard span > length else { return [start] }
        let count = Int(min((span + length - 1) / length, AVAudioFramePosition(windowsPerBar)))
        return (0..<count).map { start + (span - length) * AVAudioFramePosition($0) / AVAudioFramePosition(count - 1) }
    }

    /// Lê o arquivo e devolve os picos de `bars` faixas; `nil` se ele passa de `fileSizeLimit` bytes, não abre, não é áudio legível,
    /// nenhuma janela pôde ser lida ou a tarefa foi cancelada. Um erro de leitura em algumas janelas não derruba a onda toda: a
    /// janela vale como vazia.
    /// Roda fora do ator principal e herda o cancelamento de quem chama: ao sair da tela, o cartão interrompe a leitura entre
    /// uma faixa e outra.
    @concurrent
    static func load(_ url: URL, bars: Int = barCount, fileSizeLimit: Int64 = maximumFileSize) async -> [Float]? {
        let signpost = MuralSignposts.media.beginInterval("Forma de onda")
        defer { MuralSignposts.media.endInterval("Forma de onda", signpost) }
        guard bars > 0, fileSize(of: url) <= fileSizeLimit, let file = try? AVAudioFile(forReading: url) else { return nil }
        let total = min(file.length, maximumFrames)
        let format = file.processingFormat
        guard total > 0, (1...maximumChannels).contains(Int(format.channelCount)),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: windowFrames)
        else { return nil }

        let count = AVAudioFramePosition(bars)
        var windows: [[Float]] = []
        windows.reserveCapacity(bars)
        var didRead = false
        for bar in 0..<bars {
            if Task.isCancelled { return nil }
            // A faixa vai de `start` a `end`; as janelas nunca passam do fim dela (nem do arquivo) e cada uma tem ao menos um quadro,
            // mesmo quando o arquivo tem menos quadros que barras.
            let start = total * AVAudioFramePosition(bar) / count
            let span = max(total * AVAudioFramePosition(bar + 1) / count - start, 1)
            let frames = AVAudioFrameCount(min(span, AVAudioFramePosition(windowFrames)))
            var barSamples: [Float] = []
            for position in windowStarts(from: start, span: span) {
                file.framePosition = position
                // Erro numa janela (um trecho danificado do arquivo) vale como janela vazia: a barra cai ao piso e as outras seguem.
                do { try file.read(into: buffer, frameCount: frames) } catch { continue }
                didRead = true
                barSamples += samples(in: buffer)
            }
            windows.append(barSamples)
        }
        // Nenhuma janela legível: não há o que mostrar, e o cartão fica com o símbolo em vez de uma onda inteira no piso.
        return didRead ? peaks(ofWindows: windows) : nil
    }

    /// Tamanho do arquivo em bytes; 0 se ele não existe (quem falha, logo depois, é a abertura).
    private static func fileSize(of url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
    }

    /// Data de modificação do arquivo, que com o endereço forma a chave do cache; `nil` se ele não existe. Consulta o disco a cada
    /// chamada: `URL.resourceValues` guarda o valor na própria URL e devolveria a data antiga de um arquivo trocado.
    @concurrent
    static func modificationDate(of url: URL) async -> Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    /// As amostras lidas de todos os canais, uma depois da outra: o pico da faixa vale para o canal mais forte.
    private static func samples(in buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channels = buffer.floatChannelData else { return [] }
        let frames = Int(buffer.frameLength)
        return (0..<Int(buffer.format.channelCount)).flatMap { Array(UnsafeBufferPointer(start: channels[$0], count: frames)) }
    }
}
