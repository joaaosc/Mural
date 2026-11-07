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
        // Dois minutos a 8 kHz: cada faixa tem cerca de 21 800 quadros e só os 2 048 do começo dela são lidos. Sem posicionar a
        // leitura em cada faixa, tudo o que se enxergaria seriam os primeiros 90 mil quadros, só de silêncio.
        try writeAudio(to: url, silence: 60, tone: 60, sampleRate: 8_000)

        let peaks = try #require(await AudioWaveform.load(url))
        #expect(peaks.count == AudioWaveform.barCount)
        #expect(peaks.prefix(20).allSatisfy { $0 < 0.2 })
        #expect(peaks.suffix(20).allSatisfy { $0 > 0.8 })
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

    // MARK: Cache

    @Test("Arquivo trocado no mesmo endereço é recalculado pela data de modificação")
    func cacheFollowsModificationDate() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("troca.wav")
        try writeAudio(to: url, silence: 1, tone: 0)
        let cache = AudioWaveformCache()

        let quiet = try #require(await cache.peaks(for: url))
        #expect(quiet.allSatisfy { $0 > 0 && $0 < 0.2 })

        // O mesmo endereço com outro conteúdo; a data é adiantada à mão porque o sistema pode gravar no mesmo instante.
        try FileManager.default.removeItem(at: url)
        try writeAudio(to: url, silence: 0, tone: 1)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: url.path)
        let loud = try #require(await cache.peaks(for: url))
        #expect(loud.allSatisfy { $0 > 0.8 })
    }

    // MARK: Apoio

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralTests-Waveform-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Escreve um arquivo mono com `silence` segundos de silêncio e depois `tone` segundos de um seno forte (amplitude 0,8).
    /// Sem compressão é um .wav de 16 bits; com, AAC num .m4a.
    private func writeAudio(
        to url: URL, silence: Double, tone: Double, sampleRate: Double = 44_100, compressed: Bool = false
    ) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let silentFrames = Int(silence * sampleRate)
        let frames = silentFrames + Int(tone * sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let samples = try #require(buffer.floatChannelData)[0]
        for frame in 0..<frames {
            samples[frame] = frame < silentFrames ? 0 : 0.8 * Float(sin(2 * Double.pi * 440 * Double(frame) / sampleRate))
        }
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
