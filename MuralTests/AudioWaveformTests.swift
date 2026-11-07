import AVFoundation
import Foundation
import Testing

@testable import Mural

@Suite("Forma de onda do cartão de áudio")
@MainActor
struct AudioWaveformTests {
    // MARK: Função pura

    @Test("O trecho mais forte vira 1, os outros ficam proporcionais e o silêncio fica no piso")
    func normalization() {
        let peaks = AudioWaveform.peaks(ofWindows: [[0, 0], [0.5, -0.25], [-1, 0.1], [0.25]])
        #expect(peaks.count == 4)
        #expect(peaks[0] > 0 && peaks[0] < 0.2)
        #expect(Array(peaks[1...]) == [0.5, 1, 0.25])
    }

    @Test("Silêncio total dá barras baixas, não zero")
    func silenceIsNotZero() {
        let peaks = AudioWaveform.peaks(ofWindows: Array(repeating: [0, 0, 0], count: 5))
        #expect(peaks.count == 5)
        #expect(peaks.allSatisfy { $0 > 0 && $0 < 0.2 })
        #expect(AudioWaveform.peaks(ofWindows: []).isEmpty)
    }

    @Test("Só ruído de fundo não é aumentado até virar uma onda cheia")
    func backgroundNoiseStaysLow() {
        let peaks = AudioWaveform.peaks(ofWindows: [[0.01], [-0.02], [0]])
        #expect(peaks.count == 3)
        #expect(abs(peaks[0] - 0.2) < 0.001)
        #expect(abs(peaks[1] - 0.4) < 0.001)
        #expect(peaks[2] > 0 && peaks[2] < 0.2)
    }

    @Test("NaN, infinito e estouro não contaminam as outras faixas")
    func invalidSamples() {
        let peaks = AudioWaveform.peaks(ofWindows: [[.nan, 0.2], [.infinity], [-.infinity, 0.5], [0.4]])
        #expect(peaks.allSatisfy { $0.isFinite && (0...1).contains($0) })
        #expect(peaks == [0.2, 1, 1, 0.4])
    }

    @Test("Faixa longa: seis janelas espaçadas por igual, a primeira no começo e a última acabando no fim da faixa")
    func windowsAreSpreadAcrossALongBand() {
        let length = Int64(AudioWaveform.windowFrames)
        let starts = AudioWaveform.windowStarts(from: 1_000, span: 60_000)
        #expect(starts.count == AudioWaveform.windowsPerBar)
        #expect(starts.first == 1_000)
        #expect(starts.last == 1_000 + 60_000 - length)
        let steps = zip(starts, starts.dropFirst()).map { $1 - $0 }
        #expect(steps.allSatisfy { abs($0 - (60_000 - length) / 5) <= 1 })
    }

    @Test("Faixa curta: só as janelas que bastam para cobri-la, e a que cabe numa janela é lida de uma vez")
    func shortBandsNeedFewerWindows() {
        #expect(AudioWaveform.windowStarts(from: 500, span: 1) == [500])
        #expect(AudioWaveform.windowStarts(from: 500, span: 2_048) == [500])
        #expect(AudioWaveform.windowStarts(from: 0, span: 4_000) == [0, 1_952])
        #expect(AudioWaveform.windowStarts(from: 0, span: 6_000).count == 3)
    }

    @Test("Em qualquer tamanho de faixa as janelas ficam dentro dela, em ordem, e nunca passam do teto de leituras")
    func windowsStayInsideTheBandAndUnderTheCap() {
        let length = Int64(AudioWaveform.windowFrames)
        for span: Int64 in [1, 2_047, 2_048, 2_049, 4_096, 12_288, 12_289, 60_000, 300_681, 1 << 33] {
            let starts = AudioWaveform.windowStarts(from: 7, span: span)
            #expect(!starts.isEmpty && starts.count <= AudioWaveform.windowsPerBar)
            #expect(starts.allSatisfy { $0 >= 7 && $0 + min(span, length) <= 7 + span })
            #expect(starts == starts.sorted())
        }
    }

    // MARK: Arquivo de verdade

    @Test("Meio segundo de silêncio e meio de seno forte: barras baixas no começo, altas no fim, e o número de barras é respeitado")
    func silenceThenSine() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("voz.wav")
        try writeAudio(to: url, silence: 0.5, tone: 0.5)

        let peaks = try #require(await AudioWaveform.load(url))
        #expect(peaks.count == AudioWaveform.barCount)
        #expect(peaks.prefix(20).allSatisfy { $0 < 0.2 })
        #expect(peaks.suffix(20).allSatisfy { $0 > 0.8 })

        let fewer = try #require(await AudioWaveform.load(url, bars: 10))
        #expect(fewer.count == 10)
    }

    @Test("Gravação longa: a janela curta de cada faixa acha o trecho forte sem ler o arquivo inteiro")
    func longRecording() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("longa.wav")
        // Dois minutos a 8 kHz: cada faixa tem cerca de 21 800 quadros e só algumas janelas de 2 048 são lidas nela. Sem posicionar a
        // leitura em cada faixa, tudo o que se enxergaria seriam os primeiros 90 mil quadros, só de silêncio.
        try writeAudio(to: url, silence: 60, tone: 60, sampleRate: 8_000)

        let peaks = try #require(await AudioWaveform.load(url))
        #expect(peaks.count == AudioWaveform.barCount)
        #expect(peaks.prefix(20).allSatisfy { $0 < 0.2 })
        #expect(peaks.suffix(20).allSatisfy { $0 > 0.8 })
    }

    @Test("Rajada curta no meio de uma faixa: a barra dela sobe, mesmo longe dos quadros do começo da faixa")
    func burstInTheMiddleOfABand() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("rajada.wav")
        // 44 faixas de 60 000 quadros (7,5 s a 8 kHz; 5 min 30 s no total). A rajada de 1,5 s ocupa o meio da faixa 22 (20 % dela):
        // lendo só os 2 048 quadros do começo de cada faixa, ela passava despercebida e a barra ficava no piso.
        let band = 60_000
        let burst = (22 * band + 24_000)..<(22 * band + 36_000)
        try writeAudio(to: url, frames: AudioWaveform.barCount * band, sampleRate: 8_000) { frame in
            burst.contains(frame) ? Self.tone(at: frame, sampleRate: 8_000) : 0
        }

        let peaks = try #require(await AudioWaveform.load(url))
        #expect(peaks.count == AudioWaveform.barCount)
        #expect(peaks[22] > 0.8)
        #expect(peaks.enumerated().allSatisfy { $0.offset == 22 || $0.element < 0.2 })
    }

    @Test("Trecho danificado no meio do arquivo: a onda sai, com o trecho no piso e o resto como era")
    func damagedMiddleKeepsTheRest() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("danificado.m4a")
        try writeAudio(to: url, silence: 0, tone: 30, compressed: true)
        // O terço do meio vira bytes inválidos: o decodificador dá erro em toda leitura que cai lá (as faixas 9 a 25 de 44).
        var bytes = try Data(contentsOf: url)
        let damaged = (bytes.count / 3)..<(bytes.count * 2 / 3)
        bytes.replaceSubrange(damaged, with: Data(repeating: 0xFF, count: damaged.count))
        try bytes.write(to: url)

        let peaks = try #require(await AudioWaveform.load(url))
        #expect(peaks.count == AudioWaveform.barCount)
        #expect(peaks.prefix(8).allSatisfy { $0 > 0.8 })
        #expect(peaks.suffix(16).allSatisfy { $0 > 0.8 })
        #expect(peaks[10...24].allSatisfy { $0 < 0.2 })
    }

    @Test("Arquivo AAC (m4a), o formato das gravações do Gravador")
    func compressedRecording() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("voz.m4a")
        try writeAudio(to: url, silence: 0.5, tone: 0.5, compressed: true)

        let peaks = try #require(await AudioWaveform.load(url))
        #expect(peaks.count == AudioWaveform.barCount)
        // O codificador espalha um pouco o ataque para antes do trecho forte: margem maior que a do arquivo sem compressão.
        #expect(peaks.prefix(16).allSatisfy { $0 < 0.2 })
        #expect(peaks.suffix(16).allSatisfy { $0 > 0.8 })
    }

    @Test("Arquivo que não é áudio, mesmo com nome de áudio, ou que não existe dá nil")
    func unreadableFile() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = folder.appendingPathComponent("falso.m4a")
        try Data("isto não é áudio".utf8).write(to: fake)

        #expect(await AudioWaveform.load(fake) == nil)
        #expect(await AudioWaveform.load(folder.appendingPathComponent("nao-existe.m4a")) == nil)
    }

    @Test("Arquivo com menos quadros que barras ainda dá todas as barras")
    func fileShorterThanBarCount() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("minusculo.wav")
        try writeAudio(to: url, silence: 0, tone: 10.5 / 44_100)

        let peaks = try #require(await AudioWaveform.load(url))
        #expect(peaks.count == AudioWaveform.barCount)
        #expect(peaks.allSatisfy { $0 > 0 && $0 <= 1 })
    }

    @Test("Arquivo acima do teto de tamanho (2 GiB) não é lido; no teto, ainda é")
    func fileAboveTheSizeCapIsSkipped() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("grande.wav")
        try writeAudio(to: url, silence: 0.2, tone: 0.2)
        // O teto real é de 2 GiB; o mesmo arquivo, com o teto trocado, mostra os dois lados da regra sem gravar nada enorme.
        let size = try #require(FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64)

        #expect(AudioWaveform.maximumFileSize == 2_147_483_648)
        #expect(await AudioWaveform.load(url, fileSizeLimit: size) != nil)
        #expect(await AudioWaveform.load(url, fileSizeLimit: size - 1) == nil)
    }

    // MARK: Cache

    @Test("Arquivo trocado no mesmo endereço é recalculado pela data de modificação")
    func cacheFollowsModificationDate() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("troca.wav")
        try writeAudio(to: url, silence: 1, tone: 0)
        let cache = AudioWaveformCache()

        let quiet = try #require(await cache.peaks(for: url, isOwnBoard: true))
        #expect(quiet.allSatisfy { $0 > 0 && $0 < 0.2 })

        // O mesmo endereço com outro conteúdo; a data é adiantada à mão porque o sistema pode gravar no mesmo instante.
        try FileManager.default.removeItem(at: url)
        try writeAudio(to: url, silence: 0, tone: 1)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: url.path)
        let loud = try #require(await cache.peaks(for: url, isOwnBoard: true))
        #expect(loud.allSatisfy { $0 > 0.8 })
    }

    // MARK: Apoio

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralTests-Waveform-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// O seno forte (amplitude 0,8, 440 Hz) dos arquivos de teste.
    private static func tone(at frame: Int, sampleRate: Double) -> Float {
        0.8 * Float(sin(2 * Double.pi * 440 * Double(frame) / sampleRate))
    }

    /// Escreve um arquivo mono com `silence` segundos de silêncio e depois `tone` segundos de um seno forte (amplitude 0,8).
    /// Sem compressão é um .wav de 16 bits; com, AAC num .m4a.
    private func writeAudio(
        to url: URL, silence: Double, tone: Double, sampleRate: Double = 44_100, compressed: Bool = false
    ) throws {
        let silentFrames = Int(silence * sampleRate)
        try writeAudio(to: url, frames: silentFrames + Int(tone * sampleRate), sampleRate: sampleRate, compressed: compressed) {
            $0 < silentFrames ? 0 : Self.tone(at: $0, sampleRate: sampleRate)
        }
    }

    /// Escreve um arquivo mono de `frames` quadros em que o quadro `n` vale `sample(n)`.
    private func writeAudio(
        to url: URL, frames: Int, sampleRate: Double = 44_100, compressed: Bool = false, sample: (Int) -> Float
    ) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let samples = try #require(buffer.floatChannelData)[0]
        for frame in 0..<frames { samples[frame] = sample(frame) }
        let settings: [String: Any] =
            compressed
            ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
            : [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: buffer)
        file.close()
    }
}
