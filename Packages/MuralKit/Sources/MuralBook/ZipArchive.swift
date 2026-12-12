import Compression
import Foundation

/// Erros do leitor e do gravador de zip. Cada recusa de segurança tem o seu caso, para o chamador (e o teste) saber o porquê.
public enum ZipError: Error, Equatable, Sendable {
    /// O arquivo não existe ou não pôde ser lido.
    case unreadable(String)
    /// Não tem o fim de um zip (arquivo vazio, curto demais ou de outro formato).
    case notAZip
    /// O diretório central acaba antes do que o cabeçalho promete, ou tem uma entrada com assinatura errada.
    case truncatedDirectory
    /// O diretório central aponta para fora do arquivo.
    case directoryOutOfBounds
    case tooManyEntries
    case entryTooLarge(String)
    case totalTooLarge
    /// Entrada grande que "encolhe" mais de `Limits.maxCompressionRatio` vezes: assinatura de bomba de descompressão.
    case suspiciousCompressionRatio(String)
    case zip64Unsupported
    case encrypted(String)
    case unsupportedMethod(name: String, method: Int)
    /// Nome vazio, absoluto, com barra invertida, com `..` ou com caractere de controle. No gravador, também a pasta de
    /// entrada que é atalho simbólico.
    case unsafeName(String)
    /// Cabeçalho local inválido ou dados da entrada fora do arquivo.
    case entryOutOfBounds(String)
    /// O tamanho que o diretório declara não bate com o que a entrada realmente tem.
    case sizeMismatch(String)
    case crcMismatch(String)
    case corruptEntry(String)
    case entryNotFound(String)
    /// `writeStored`: o destino está dentro da pasta que está sendo empacotada.
    case destinationInsideFolder
}

/// Leitor de zip para um arquivo que vem de fora (fronteira de confiança): lê o diretório central, recusa o que não for
/// seguro e devolve os bytes de uma entrada conferindo o CRC-32.
///
/// O arquivo é mapeado em memória (não é carregado inteiro). Só entende zip comum: métodos 0 (guardado) e 8 (deflate),
/// sem zip64 e sem criptografia. Os tetos de `Limits` valem já na abertura, sobre o que o diretório declara; na extração,
/// o buffer nunca passa do tamanho declarado (mais 1 byte, para perceber um fluxo maior que o declarado), então um
/// cabeçalho que mente não consegue fazer o leitor alocar mais que o teto.
public struct ZipArchive: Sendable {
    public enum Limits {
        public static let maxEntries = 10_000
        /// Tamanho real máximo de uma entrada.
        public static let maxEntrySize = 64 * 1024 * 1024
        /// Soma dos tamanhos reais de todas as entradas.
        public static let maxTotalSize = 512 * 1024 * 1024
        /// A razão real/comprimido só é conferida em entradas com mais que isto (as pequenas não machucam).
        public static let ratioCheckThreshold = 1024 * 1024
        public static let maxCompressionRatio = 100
    }

    public enum Method: Int, Sendable {
        case stored = 0
        case deflate = 8
    }

    public struct Entry: Equatable, Sendable {
        public let name: String
        public let compressedSize: Int
        /// Tamanho real (descomprimido) declarado pelo diretório.
        public let size: Int
        public let method: Method
        public let crc32: UInt32
        public var isDirectory: Bool { name.hasSuffix("/") }
        fileprivate let localHeaderOffset: Int
    }

    public let entries: [Entry]

    private let bytes: Data
    private let centralDirectoryOffset: Int
    /// Nome → posição em `entries`. Com nomes repetidos vale o primeiro, de forma determinística. A chave é um `String`,
    /// que compara por equivalência canônica do Unicode: "é" composto (NFC) e "e" + acento combinante (NFD) são o mesmo
    /// nome, então o segundo fica em `entries` mas não é alcançável por nome. É o desejado: um nome só, sem ambiguidade.
    private let indexByName: [String: Int]

    public init(url: URL) throws {
        let mapped: Data
        do {
            mapped = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw ZipError.unreadable(url.lastPathComponent)
        }
        try self.init(data: mapped)
    }

    public init(data: Data) throws {
        // Os deslocamentos abaixo supõem `startIndex == 0`; uma fatia de outro `Data` é copiada.
        let bytes = data.startIndex == 0 ? data : Data(data)
        let end = try Self.locateEndOfCentralDirectory(in: bytes)

        // Zip64 e vários discos: recusados cedo, antes de confiar em qualquer número do fim do arquivo.
        let diskNumber = bytes.le16(end + 4)
        let directoryDisk = bytes.le16(end + 6)
        let entriesOnDisk = bytes.le16(end + 8)
        let entryCount = bytes.le16(end + 10)
        let directorySize = bytes.le32(end + 12)
        let directoryOffset = bytes.le32(end + 16)
        let hasZip64Locator = end >= 20 && bytes.le32(end - 20) == 0x0706_4b50
        if hasZip64Locator || entryCount == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
            throw ZipError.zip64Unsupported
        }
        guard diskNumber == 0, directoryDisk == 0, entriesOnDisk == entryCount else { throw ZipError.notAZip }
        guard entryCount <= Limits.maxEntries else { throw ZipError.tooManyEntries }
        // O diretório vem sempre antes do registro de fim; se não couber ali, aponta para fora (ou para dentro do próprio fim).
        guard directoryOffset + directorySize <= end else { throw ZipError.directoryOutOfBounds }

        var reader = ByteReader(data: bytes, offset: directoryOffset, end: directoryOffset + directorySize)
        var entries: [Entry] = []
        entries.reserveCapacity(entryCount)
        var total = 0
        var compressedTotal = 0
        for _ in 0..<entryCount {
            let entry = try Self.readEntry(&reader, directoryOffset: directoryOffset)
            total += entry.size
            compressedTotal += entry.compressedSize
            guard total <= Limits.maxTotalSize else { throw ZipError.totalTooLarge }
            entries.append(entry)
        }
        if total > Limits.ratioCheckThreshold,
            Double(total) / Double(max(1, compressedTotal)) > Double(Limits.maxCompressionRatio)
        {
            throw ZipError.suspiciousCompressionRatio(entries.last?.name ?? "")
        }

        let ranges = try entries.map { entry -> Range<Int> in
            let header = entry.localHeaderOffset
            guard header + 30 <= directoryOffset, bytes.le32(header) == 0x0403_4b50 else {
                throw ZipError.entryOutOfBounds(entry.name)
            }
            let start = header + 30 + bytes.le16(header + 26) + bytes.le16(header + 28)
            let end = start + entry.compressedSize
            guard end <= directoryOffset else { throw ZipError.entryOutOfBounds(entry.name) }
            return header..<end
        }.sorted { $0.lowerBound < $1.lowerBound }
        for pair in zip(ranges, ranges.dropFirst()) where pair.0.overlaps(pair.1) {
            throw ZipError.corruptEntry("local entries overlap")
        }

        var index: [String: Int] = [:]
        for (position, entry) in entries.enumerated() where index[entry.name] == nil { index[entry.name] = position }
        self.entries = entries
        self.bytes = bytes
        self.centralDirectoryOffset = directoryOffset
        self.indexByName = index
    }

    public func entry(named name: String) -> Entry? {
        indexByName[name].map { entries[$0] }
    }

    /// Bytes da entrada, já conferidos contra o tamanho e o CRC-32 do diretório.
    public func data(for entry: Entry) throws -> Data {
        let header = entry.localHeaderOffset
        guard header + 30 <= centralDirectoryOffset, bytes.le32(header) == 0x0403_4b50 else {
            throw ZipError.entryOutOfBounds(entry.name)
        }
        // O nome e o extra do cabeçalho local podem diferir dos do diretório; só os comprimentos importam, para achar os dados.
        let start = header + 30 + bytes.le16(header + 26) + bytes.le16(header + 28)
        let end = start + entry.compressedSize
        guard end <= centralDirectoryOffset else { throw ZipError.entryOutOfBounds(entry.name) }

        let payload: Data
        switch entry.method {
        case .stored:
            payload = Data(bytes[start..<end])
        case .deflate:
            payload = try inflate(start..<end, expectedSize: entry.size, name: entry.name)
        }
        guard payload.count == entry.size else { throw ZipError.sizeMismatch(entry.name) }
        guard CRC32.checksum(payload) == entry.crc32 else { throw ZipError.crcMismatch(entry.name) }
        return payload
    }

    public func data(named name: String) throws -> Data {
        guard let entry = entry(named: name) else { throw ZipError.entryNotFound(name) }
        return try data(for: entry)
    }

    // MARK: Abertura

    /// Acha o registro de fim do diretório central varrendo de trás para a frente (ele pode ter um comentário de até 64 KiB).
    private static func locateEndOfCentralDirectory(in bytes: Data) throws -> Int {
        let minimumSize = 22
        guard bytes.count >= minimumSize else { throw ZipError.notAZip }
        let lowest = max(0, bytes.count - minimumSize - 0xFFFF)
        var offset = bytes.count - minimumSize
        while offset >= lowest {
            // O comentário declarado tem de caber no arquivo: assim uma assinatura solta dentro de um comentário não engana.
            if bytes[offset] == 0x50, bytes.le32(offset) == 0x0605_4b50, offset + minimumSize + bytes.le16(offset + 20) <= bytes.count {
                return offset
            }
            offset -= 1
        }
        throw ZipError.notAZip
    }

    private static func readEntry(_ reader: inout ByteReader, directoryOffset: Int) throws -> Entry {
        guard try reader.u32() == 0x0201_4b50 else { throw ZipError.truncatedDirectory }
        try reader.skip(4)  // versões
        let flags = try reader.u16()
        let rawMethod = try reader.u16()
        try reader.skip(4)  // hora e data
        let crc = try reader.u32()
        let compressedSize = try reader.u32()
        let size = try reader.u32()
        let nameLength = try reader.u16()
        let extraLength = try reader.u16()
        let commentLength = try reader.u16()
        try reader.skip(8)  // disco, atributos internos e externos
        let localOffset = try reader.u32()
        let nameBytes = try reader.take(nameLength)
        let extra = try reader.take(extraLength)
        try reader.skip(commentLength)

        guard let name = String(data: nameBytes, encoding: .utf8), isSafe(name: name) else {
            throw ZipError.unsafeName(String(decoding: nameBytes, as: UTF8.self))
        }
        // Bit 0 = cifrada; bit 6 = cifragem forte. Antes do método, pois a cifragem AES usa um método próprio.
        guard flags & 0x41 == 0 else { throw ZipError.encrypted(name) }
        if compressedSize == 0xFFFF_FFFF || size == 0xFFFF_FFFF || localOffset == 0xFFFF_FFFF || hasZip64ExtraField(extra) {
            throw ZipError.zip64Unsupported
        }
        guard let method = Method(rawValue: rawMethod) else { throw ZipError.unsupportedMethod(name: name, method: rawMethod) }
        guard size <= Limits.maxEntrySize else { throw ZipError.entryTooLarge(name) }
        if size > Limits.ratioCheckThreshold, size > compressedSize * Limits.maxCompressionRatio {
            throw ZipError.suspiciousCompressionRatio(name)
        }
        // Guardado não muda o tamanho; se o diretório diz o contrário, algum dos dois números mente.
        if method == .stored, compressedSize != size { throw ZipError.sizeMismatch(name) }
        // Dados e cabeçalho local ficam antes do diretório central.
        guard localOffset + 30 + compressedSize <= directoryOffset else { throw ZipError.entryOutOfBounds(name) }
        return Entry(
            name: name, compressedSize: compressedSize, size: size, method: method, crc32: UInt32(crc), localHeaderOffset: localOffset)
    }

    private static func hasZip64ExtraField(_ extra: Data) -> Bool {
        var position = 0
        while position + 4 <= extra.count {
            let id = extra.le16(position)
            if id == 0x0001 { return true }
            position += 4 + extra.le16(position + 2)
        }
        return false
    }

    /// Regra única para nomes de entrada, também usada pelo gravador: nada de caminho absoluto, `..`, barra invertida,
    /// nome vazio ou caractere de controle (o nome vira chave de busca e caminho de recurso em quem consome o zip).
    static func isSafe(name: String) -> Bool {
        guard !name.isEmpty, !name.hasPrefix("/") else { return false }
        for scalar in name.unicodeScalars where scalar.value < 0x20 || scalar.value == 0x7F || scalar == "\\" { return false }
        return !name.split(separator: "/", omittingEmptySubsequences: false).contains("..")
    }

    // MARK: Extração

    private func inflate(_ range: Range<Int>, expectedSize: Int, name: String) throws -> Data {
        // Um byte a mais que o declarado: se o fluxo preencher esse byte, ele é maior que o cabeçalho disse.
        let capacity = expectedSize + 1
        var output = Data(count: capacity)
        let written = bytes.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
            output.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) -> Int in
                guard let destinationBase = destination.baseAddress, let sourceBase = source.baseAddress else { return 0 }
                return compression_decode_buffer(
                    destinationBase.assumingMemoryBound(to: UInt8.self), capacity,
                    sourceBase.advanced(by: range.lowerBound).assumingMemoryBound(to: UInt8.self), range.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        if written == 0, expectedSize > 0 { throw ZipError.corruptEntry(name) }
        guard written == expectedSize else { throw ZipError.sizeMismatch(name) }
        output.count = written
        return output
    }
}

// MARK: - Leitura de bytes

/// Leitor sequencial dentro de uma faixa; ler além do fim da faixa é diretório truncado.
private struct ByteReader {
    let data: Data
    var offset: Int
    let end: Int

    mutating func u16() throws -> Int {
        guard offset + 2 <= end else { throw ZipError.truncatedDirectory }
        defer { offset += 2 }
        return data.le16(offset)
    }

    mutating func u32() throws -> Int {
        guard offset + 4 <= end else { throw ZipError.truncatedDirectory }
        defer { offset += 4 }
        return data.le32(offset)
    }

    mutating func skip(_ count: Int) throws {
        guard offset + count <= end else { throw ZipError.truncatedDirectory }
        offset += count
    }

    mutating func take(_ count: Int) throws -> Data {
        guard offset + count <= end else { throw ZipError.truncatedDirectory }
        defer { offset += count }
        return Data(data[offset..<offset + count])
    }
}

extension Data {
    /// Inteiros little-endian. Quem chama garante que o deslocamento cabe (sem checagem aqui, por velocidade);
    /// supõe `startIndex == 0`.
    fileprivate func le16(_ offset: Int) -> Int {
        Int(self[offset]) | Int(self[offset + 1]) << 8
    }

    fileprivate func le32(_ offset: Int) -> Int {
        le16(offset) | le16(offset + 2) << 16
    }
}

// MARK: - CRC-32

/// CRC-32 (polinômio 0xEDB88320) do zip. O Compression não oferece CRC e o `zlib` não é garantido como módulo do Swift.
enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { buffer in
            table.withUnsafeBufferPointer { table in
                var crc: UInt32 = 0xFFFF_FFFF
                for byte in buffer { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
                return ~crc
            }
        }
    }
}
