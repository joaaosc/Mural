import Foundation

extension ZipArchive {
    /// Empacota uma pasta num zip SEM compressão (o Livros guarda o `.epub` como pasta; o leitor trabalha com o arquivo zip).
    ///
    /// - A entrada `mimetype` (se existir na raiz) vai primeiro, como o formato EPUB exige; o resto em ordem alfabética,
    ///   para o resultado ser sempre o mesmo para a mesma pasta.
    /// - Atalhos simbólicos não são seguidos nem incluídos (um atalho para fora da pasta vazaria arquivos alheios), e a
    ///   própria pasta de entrada não pode ser um atalho; só arquivos comuns entram, e `.DS_Store` é ignorado.
    /// - Valem os mesmos tetos do leitor (número de entradas, tamanho por entrada e total), então o resultado sempre abre
    ///   em `ZipArchive`. Se algo falhar, o arquivo parcial é apagado.
    public static func writeStored(folder: URL, to destination: URL) throws {
        let root = folder.standardizedFileURL.path
        guard !destination.standardizedFileURL.path.hasPrefix(root + "/") else { throw ZipError.destinationInsideFolder }
        // A própria pasta de entrada também não pode ser um atalho: ele levaria para fora de onde a pessoa apontou.
        // (`attributesOfItem` usa `lstat`, então não segue o atalho; `path` já vem sem a barra final.)
        let rootType = (try? FileManager.default.attributesOfItem(atPath: folder.path))?[.type] as? FileAttributeType
        if rootType == .typeSymbolicLink { throw ZipError.unsafeName(folder.lastPathComponent) }

        var files: [(name: String, url: URL)] = []
        var total = 0
        try collectFiles(in: folder, prefix: "", depth: 0, into: &files, total: &total)
        files.sort { lhs, rhs in
            if (lhs.name == "mimetype") != (rhs.name == "mimetype") { return lhs.name == "mimetype" }
            return lhs.name < rhs.name
        }

        let fileManager = FileManager.default
        guard fileManager.createFile(atPath: destination.path, contents: nil) else {
            throw ZipError.unreadable(destination.lastPathComponent)
        }
        do {
            let handle = try FileHandle(forWritingTo: destination)
            defer { try? handle.close() }
            var directory = Data()
            var offset = 0
            var totalRead = 0
            for file in files {
                let content = try Data(contentsOf: file.url, options: .mappedIfSafe)
                // O arquivo pode ter crescido depois da medição: o teto vale também para o que foi lido de fato.
                guard content.count <= Limits.maxEntrySize else { throw ZipError.entryTooLarge(file.name) }
                totalRead += content.count
                guard totalRead <= Limits.maxTotalSize else { throw ZipError.totalTooLarge }
                let crc = CRC32.checksum(content)
                let nameBytes = Data(file.name.utf8)
                guard nameBytes.count <= Int(UInt16.max) else { throw ZipError.unsafeName(file.name) }

                var local = Data()
                local.appendLE32(0x0403_4b50)
                local.appendLE16(20)  // versão necessária
                local.appendLE16(0x0800)  // bit 11: nome em UTF-8
                local.appendLE16(0)  // método: guardado
                local.appendLE16(0)  // hora fixa (resultado reprodutível)
                local.appendLE16(0x21)  // data fixa: 1980-01-01
                local.appendLE32(UInt32(crc))
                local.appendLE32(UInt32(content.count))
                local.appendLE32(UInt32(content.count))
                local.appendLE16(UInt16(nameBytes.count))
                local.appendLE16(0)  // sem campo extra
                local.append(nameBytes)

                directory.appendLE32(0x0201_4b50)
                directory.appendLE16(20)  // versão que criou
                directory.appendLE16(20)  // versão necessária
                directory.appendLE16(0x0800)
                directory.appendLE16(0)
                directory.appendLE16(0)
                directory.appendLE16(0x21)
                directory.appendLE32(UInt32(crc))
                directory.appendLE32(UInt32(content.count))
                directory.appendLE32(UInt32(content.count))
                directory.appendLE16(UInt16(nameBytes.count))
                directory.appendLE16(0)  // extra
                directory.appendLE16(0)  // comentário
                directory.appendLE16(0)  // disco
                directory.appendLE16(0)  // atributos internos
                directory.appendLE32(0)  // atributos externos
                directory.appendLE32(UInt32(offset))
                directory.append(nameBytes)

                try handle.write(contentsOf: local)
                try handle.write(contentsOf: content)
                offset += local.count + content.count
            }

            var end = Data()
            end.appendLE32(0x0605_4b50)
            end.appendLE16(0)
            end.appendLE16(0)
            end.appendLE16(UInt16(files.count))
            end.appendLE16(UInt16(files.count))
            end.appendLE32(UInt32(directory.count))
            end.appendLE32(UInt32(offset))
            end.appendLE16(0)
            try handle.write(contentsOf: directory)
            try handle.write(contentsOf: end)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    /// Percorre a pasta sem seguir atalhos e confere os tetos ANTES de ler qualquer conteúdo.
    private static func collectFiles(
        in directory: URL, prefix: String, depth: Int, into files: inout [(name: String, url: URL)], total: inout Int
    ) throws {
        guard depth <= 64 else { throw ZipError.tooManyEntries }
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: [])
        } catch {
            throw ZipError.unreadable(directory.lastPathComponent)
        }
        for child in children {
            let name = prefix + child.lastPathComponent
            let values = try child.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true || child.lastPathComponent == ".DS_Store" { continue }
            if values.isDirectory == true {
                try collectFiles(in: child, prefix: name + "/", depth: depth + 1, into: &files, total: &total)
                continue
            }
            guard values.isRegularFile == true else { continue }
            guard isSafe(name: name), name.utf8.count <= Int(UInt16.max) else { throw ZipError.unsafeName(name) }
            let size = values.fileSize ?? 0
            guard size <= Limits.maxEntrySize else { throw ZipError.entryTooLarge(name) }
            total += size
            guard total <= Limits.maxTotalSize else { throw ZipError.totalTooLarge }
            guard files.count < Limits.maxEntries else { throw ZipError.tooManyEntries }
            files.append((name, child))
        }
    }
}

extension Data {
    fileprivate mutating func appendLE16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    fileprivate mutating func appendLE32(_ value: UInt32) {
        appendLE16(UInt16(value & 0xFFFF))
        appendLE16(UInt16(value >> 16))
    }
}
