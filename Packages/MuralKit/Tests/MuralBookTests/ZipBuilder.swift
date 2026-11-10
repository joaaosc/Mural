import Compression
import Foundation

@testable import MuralBook

/// Monta zips dentro do teste (nada de arquivo binário no repositório). Cada campo do diretório central pode ser
/// sobrescrito para fabricar o arquivo hostil que um teste precisa: tamanho que mente, CRC errado, bit de cifrado etc.
struct ZipBuilder {
    struct Item {
        var name: String
        /// Bytes do nome quando o teste quer algo que não é UTF-8 válido.
        var rawName: Data?
        /// Conteúdo real: dele saem o CRC e o tamanho declarados (a menos que sejam sobrescritos).
        var content: Data
        var method: UInt16
        var flags: UInt16 = 0x0800
        var extra = Data()
        /// O que vai de fato para o arquivo: o próprio conteúdo (guardado) ou o fluxo deflate.
        var payload: Data
        var crc: UInt32?
        var size: UInt32?
        var compressedSize: UInt32?
    }

    var items: [Item] = []

    static func stored(_ name: String, _ content: Data = Data()) -> Item {
        Item(name: name, content: content, method: 0, payload: content)
    }

    static func stored(_ name: String, _ text: String) -> Item { stored(name, Data(text.utf8)) }

    static func deflated(_ name: String, _ content: Data) -> Item {
        Item(name: name, content: content, method: 8, payload: deflate(content))
    }

    static func deflated(_ name: String, _ text: String) -> Item { deflated(name, Data(text.utf8)) }

    /// Deflate cru, o mesmo formato que o zip guarda (`COMPRESSION_ZLIB` do Compression é deflate sem cabeçalho).
    static func deflate(_ data: Data) -> Data {
        if data.isEmpty { return Data([0x03, 0x00]) }
        let capacity = data.count + data.count / 8 + 64
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) -> Int in
            data.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
                compression_encode_buffer(
                    destination.bindMemory(to: UInt8.self).baseAddress!, capacity,
                    source.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        output.count = written
        return output
    }

    init(_ items: [Item] = []) { self.items = items }

    /// Tamanho do registro de fim sem comentário: os testes mexem nos campos dele por deslocamento.
    static let endRecordSize = 22

    func build(comment: Data = Data()) -> Data {
        var output = Data()
        var directory = Data()
        for item in items {
            let nameBytes = item.rawName ?? Data(item.name.utf8)
            let crc = item.crc ?? CRC32.checksum(item.content)
            let size = item.size ?? UInt32(item.content.count)
            let compressedSize = item.compressedSize ?? UInt32(item.payload.count)

            let localOffset = output.count
            output.appendLE32(0x0403_4b50)
            output.appendLE16(20)
            output.appendLE16(item.flags)
            output.appendLE16(item.method)
            output.appendLE16(0)
            output.appendLE16(0x21)
            output.appendLE32(crc)
            output.appendLE32(compressedSize)
            output.appendLE32(size)
            output.appendLE16(UInt16(nameBytes.count))
            output.appendLE16(0)
            output.append(nameBytes)
            output.append(item.payload)

            directory.appendLE32(0x0201_4b50)
            directory.appendLE16(20)
            directory.appendLE16(20)
            directory.appendLE16(item.flags)
            directory.appendLE16(item.method)
            directory.appendLE16(0)
            directory.appendLE16(0x21)
            directory.appendLE32(crc)
            directory.appendLE32(compressedSize)
            directory.appendLE32(size)
            directory.appendLE16(UInt16(nameBytes.count))
            directory.appendLE16(UInt16(item.extra.count))
            directory.appendLE16(0)
            directory.appendLE16(0)
            directory.appendLE16(0)
            directory.appendLE32(0)
            directory.appendLE32(UInt32(localOffset))
            directory.append(nameBytes)
            directory.append(item.extra)
        }
        let directoryOffset = output.count
        output.append(directory)
        output.appendLE32(0x0605_4b50)
        output.appendLE16(0)
        output.appendLE16(0)
        output.appendLE16(UInt16(truncatingIfNeeded: items.count))
        output.appendLE16(UInt16(truncatingIfNeeded: items.count))
        output.appendLE32(UInt32(directory.count))
        output.appendLE32(UInt32(directoryOffset))
        output.appendLE16(UInt16(comment.count))
        output.append(comment)
        return output
    }
}

// MARK: - Bytes

extension Data {
    mutating func appendLE16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func appendLE32(_ value: UInt32) {
        appendLE16(UInt16(value & 0xFFFF))
        appendLE16(UInt16(value >> 16))
    }

    mutating func patchLE16(at offset: Int, _ value: UInt16) {
        self[offset] = UInt8(value & 0xFF)
        self[offset + 1] = UInt8(value >> 8)
    }

    mutating func patchLE32(at offset: Int, _ value: UInt32) {
        patchLE16(at: offset, UInt16(value & 0xFFFF))
        patchLE16(at: offset + 2, UInt16(value >> 16))
    }

    func readLE32(at offset: Int) -> UInt32 {
        UInt32(self[offset]) | UInt32(self[offset + 1]) << 8 | UInt32(self[offset + 2]) << 16 | UInt32(self[offset + 3]) << 24
    }
}

// MARK: - Pasta temporária

/// Pasta nova e vazia para o teste, apagada ao fim (mesmo com falha).
@discardableResult
func withTemporaryDirectory<Result>(_ body: (URL) throws -> Result) throws -> Result {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralBookTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    return try body(directory)
}
