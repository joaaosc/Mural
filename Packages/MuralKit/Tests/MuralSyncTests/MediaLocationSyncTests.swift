import AVFoundation
import CoreVideo
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MuralKit
@testable import MuralSync

/// O que sobe ao iCloud vai sem a localização das fotos e dos vídeos; o arquivo de `Items/` fica como estava.
@Suite("Mídia sem localização no iCloud")
struct MediaLocationSyncTests {
    private static let user = "ana"

    /// Um Mac com o mural de um cartão só, acompanhado no banco privado e com tudo pendente. `write` grava o arquivo em `Items/`.
    private func makeMac(
        _ item: BoardItem, alongside others: [BoardItem] = [], write: (URL) async throws -> Void
    ) async throws -> (mac: TestMac, cloud: InMemoryCloud) {
        let cloud = InMemoryCloud()
        let boardID = BoardID()
        var board = Board()
        for item in [item] + others { board.add(item) }
        let mac = try await TestMac.make(user: Self.user, scope: .private, cloud: cloud, boardID: boardID, name: "Casa", board: board)
        try await write(mac.items.appendingPathComponent(try #require(item.fileName)))
        try await mac.engine.startZone(for: boardID)
        let info = BoardCloudInfo(
            database: .private, zoneName: CloudSchema.zoneName(for: boardID), zoneOwnerName: CloudZoneID.defaultOwnerName,
            permission: .owner)
        await mac.engine.add(try await mac.coordinator.startTracking(boardID, cloud: info))
        return (mac, cloud)
    }

    private func cloudFile(_ name: String, of mac: TestMac, in cloud: InMemoryCloud) async -> URL? {
        let records = await cloud.records(inZone: CloudSchema.zoneName(for: mac.boardID), owner: Self.user)
        guard let record = records.first(where: { $0.id.name == name }) else { return nil }
        return CardRecordMapping.mediaFile(from: record)?.url
    }

    private func recordID(_ name: String, of mac: TestMac) -> CloudRecordID {
        CloudRecordID(zone: CloudZoneID(name: CloudSchema.zoneName(for: mac.boardID)), name: name)
    }

    /// As cópias do arquivo deste Mac que estão fora de `Items/` (a pasta de preparo do envio fica dentro de `root`).
    private func copies(named name: String, of mac: TestMac) -> [URL] {
        let items = mac.items.resolvingSymlinksInPath()
        let files = FileManager.default.enumerator(at: mac.root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.filter { $0.lastPathComponent == name && $0.deletingLastPathComponent().resolvingSymlinksInPath() != items }
    }

    @Test("Foto com GPS: o iCloud recebe sem o GPS, Items/ continua igual e nada é reenviado", arguments: [UTType.jpeg, .heic])
    func photoGoesWithoutLocation(_ type: UTType) async throws {
        let name = "foto.\(try #require(type.preferredFilenameExtension))"
        let item = BoardItem(
            kind: .image, title: "Foto", createdAt: SyncFixtures.thirdFractionalDate, position: BoardPoint(x: 50, y: 50), fileName: name)
        let (mac, cloud) = try await makeMac(item) { try writeImage($0, type: type) }
        defer { try? FileManager.default.removeItem(at: mac.root) }
        let local = mac.items.appendingPathComponent(name)
        let original = try Data(contentsOf: local)

        try await mac.engine.sendChanges()

        let sent = try #require(await cloudFile(name, of: mac, in: cloud), "a foto não subiu")
        #expect(try !hasGPS(sent), "a foto subiu com o GPS")
        #expect(try hasGPS(local), "o arquivo de Items/ perdeu o GPS")
        #expect(try Data(contentsOf: local) == original, "o arquivo de Items/ mudou")
        // A cópia limpa não vira mudança nova: a foto não volta à fila nem sobe de novo.
        #expect(await mac.engine.pending.isEmpty)
        #expect(!(try await mac.coordinator.pendingChanges(for: mac.boardID)).contains(.save(recordID(name, of: mac))))
        #expect(try await mac.engine.sendChanges() == 0)
    }

    @Test("Vídeo com localização: o iCloud recebe sem a localização e Items/ continua com ela")
    func movieGoesWithoutLocation() async throws {
        let name = "filme.mov"
        let item = BoardItem(
            kind: .video, title: "Filme", createdAt: SyncFixtures.thirdFractionalDate, position: BoardPoint(x: 50, y: 50), fileName: name)
        let (mac, cloud) = try await makeMac(item) { try await writeMovie($0) }
        defer { try? FileManager.default.removeItem(at: mac.root) }
        let local = mac.items.appendingPathComponent(name)
        #expect(try await hasLocation(local), "o vídeo de teste nasceu sem localização")

        try await mac.engine.sendChanges()

        let sent = try #require(await cloudFile(name, of: mac, in: cloud), "o vídeo não subiu")
        #expect(try await !hasLocation(sent), "o vídeo subiu com a localização")
        #expect(try await hasLocation(local), "o arquivo de Items/ perdeu a localização")
    }

    @Test("Vídeo sem localização que a regravação recusa (.avi) sobe como está, direto de Items/, sem cópia")
    func videoWithoutLocationGoesAsIs() async throws {
        let name = "filme.avi"
        let item = BoardItem(
            kind: .video, title: "Filme", createdAt: SyncFixtures.thirdFractionalDate, position: BoardPoint(x: 50, y: 50), fileName: name)
        let (mac, cloud) = try await makeMac(item) { try Data("vídeo que o sistema não regrava".utf8).write(to: $0) }
        defer { try? FileManager.default.removeItem(at: mac.root) }
        let local = mac.items.appendingPathComponent(name)

        let record = try #require(try await mac.coordinator.record(for: recordID(name, of: mac)))
        #expect(CardRecordMapping.mediaFile(from: record)?.url == local, "o registro não aponta para o arquivo de Items/")
        try await mac.engine.sendChanges()

        let sent = try #require(await cloudFile(name, of: mac, in: cloud), "o vídeo não subiu")
        #expect(try Data(contentsOf: sent) == Data(contentsOf: local))
        #expect(copies(named: name, of: mac).isEmpty, "sobrou cópia fora de Items/")
        #expect(await mac.coordinator.issues().isEmpty)
    }

    @Test("Localização que não sai: o arquivo fica fora, o resto do lote sobe, nada volta à fila e o mural ganha aviso")
    func unremovableLocationStaysOffWithWarning() async throws {
        // Um .mov com localização chamado de .m4b (audiolivro, da mesma família MPEG-4): o sistema lê a localização, mas a
        // regravação sem recompressão não grava esse tipo.
        let name = "viagem.m4b"
        let item = BoardItem(
            kind: .video, title: "Viagem", createdAt: SyncFixtures.thirdFractionalDate, position: BoardPoint(x: 50, y: 50), fileName: name)
        let note = BoardItem(
            kind: .sticky, title: "Lembrete", createdAt: SyncFixtures.thirdFractionalDate, position: BoardPoint(x: 10, y: 20),
            text: "Lembrete", stickyColor: .yellow)
        let (mac, cloud) = try await makeMac(item, alongside: [note]) { url in
            let movie = url.deletingPathExtension().appendingPathExtension("mov")
            try await writeMovie(movie)
            try FileManager.default.moveItem(at: movie, to: url)
        }
        defer { try? FileManager.default.removeItem(at: mac.root) }
        #expect(try await hasLocation(mac.items.appendingPathComponent(name)), "o vídeo de teste sem localização lida")

        try await mac.engine.sendChanges()

        #expect(await cloudFile(name, of: mac, in: cloud) == nil, "o vídeo subiu com a localização")
        let records = await cloud.records(inZone: CloudSchema.zoneName(for: mac.boardID), owner: Self.user)
        #expect(records.contains { $0.id.name == note.id.uuidString }, "o resto do lote não subiu")
        #expect(!(try await mac.coordinator.pendingChanges(for: mac.boardID)).contains(.save(recordID(name, of: mac))))
        #expect(try await mac.engine.sendChanges() == 0, "o vídeo voltou à fila")
        #expect(
            await mac.coordinator.issues()[mac.boardID]
                == .other("“Viagem” não foi para o iCloud: não foi possível tirar a localização do arquivo."))
        #expect(copies(named: name, of: mac).isEmpty, "sobrou cópia crua fora de Items/")
        // O motor de verdade tira da fila o que não se monta de vez, como o cartão grande demais.
        let error = await #expect(throws: (any Error).self) { try await mac.coordinator.record(for: recordID(name, of: mac)) }
        #expect(error.map { CloudKitMapping.dropsPendingSave(after: $0) } == true, "o motor de verdade adiaria o vídeo sem fim")
    }

    @Test("A cópia de envio some quando o iCloud confirma o envio")
    func outgoingCopyIsRemovedAfterSend() async throws {
        let name = "foto.jpg"
        let item = BoardItem(
            kind: .image, title: "Foto", createdAt: SyncFixtures.thirdFractionalDate, position: BoardPoint(x: 50, y: 50), fileName: name)
        let (mac, cloud) = try await makeMac(item) { try writeImage($0, type: .jpeg) }
        defer { try? FileManager.default.removeItem(at: mac.root) }

        try await mac.engine.sendChanges()

        #expect(await cloudFile(name, of: mac, in: cloud) != nil, "a foto não subiu")
        #expect(copies(named: name, of: mac).isEmpty, "a cópia de envio ficou depois da confirmação")
    }

    @Test("Ao iniciar, o coordenador apaga as cópias de envio que sobraram do seu banco")
    func leftoverOutgoingCopiesAreRemovedAtStart() async throws {
        let item = BoardItem(
            kind: .image, title: "Foto", createdAt: SyncFixtures.thirdFractionalDate, position: BoardPoint(x: 50, y: 50),
            fileName: "foto.jpg")
        let (mac, _) = try await makeMac(item) { try writeImage($0, type: .jpeg) }
        defer { try? FileManager.default.removeItem(at: mac.root) }
        let zone = mac.store.outgoingMediaDirectory(for: .private).appendingPathComponent(CloudSchema.zoneName(for: mac.boardID))
        try FileManager.default.createDirectory(at: zone, withIntermediateDirectories: true)
        let leftover = zone.appendingPathComponent("sobra.jpg")
        try Data("cópia de uma execução que caiu".utf8).write(to: leftover)

        _ = BoardSyncCoordinator(scope: .private, store: mac.store, host: mac.host)

        #expect(!FileManager.default.fileExists(atPath: leftover.path), "a sobra continuou na pasta de preparo")
    }
}

// MARK: Apoio

/// Uma imagem de verdade com GPS.
private func writeImage(_ url: URL, type: UTType) throws {
    let context = try #require(
        CGContext(
            data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    let image = try #require(context.makeImage())
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    let properties: [CFString: Any] = [
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 10.5, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 20.5, kCGImagePropertyGPSLongitudeRef: "E",
        ]
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    #expect(try hasGPS(url), "a imagem de teste nasceu sem GPS")
}

private func hasGPS(_ url: URL) throws -> Bool {
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    return properties[kCGImagePropertyGPSDictionary] != nil
}

/// Um .mov pequeno com localização nos metadados do contêiner (o mesmo dos testes da cópia para outras pessoas).
private func writeMovie(_ url: URL) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let item = AVMutableMetadataItem()
    item.identifier = .quickTimeMetadataLocationISO6709
    item.dataType = kCMMetadataBaseDataType_UTF8 as String
    item.value = "+10.5000+020.5000/" as NSString
    writer.metadata = [item]
    let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 48])
    let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
    try writer.start()
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<6 {
        guard let pixels = solidFrame(shade: Int32(frame * 30)) else { throw CocoaError(.fileWriteUnknown) }
        try await receiver.append(
            CVReadOnlyPixelBuffer(unsafeBuffer: pixels), with: CMTime(value: CMTimeValue(frame), timescale: 10))
    }
    receiver.finish()
    await writer.finishWriting()
    #expect(writer.status == .completed, "\(String(describing: writer.error))")
}

/// Um quadro 64 × 48 de uma cor só. Criado aqui dentro, sai sem outra referência: o receptor exige um buffer só dele.
private func solidFrame(shade: Int32) -> sending CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, 64, 48, kCVPixelFormatType_32BGRA, nil, &buffer)
    guard let pixels = buffer else { return nil }
    CVPixelBufferLockBaseAddress(pixels, [])
    if let base = CVPixelBufferGetBaseAddress(pixels) { memset(base, shade, CVPixelBufferGetDataSize(pixels)) }
    CVPixelBufferUnlockBaseAddress(pixels, [])
    return pixels
}

private func hasLocation(_ url: URL) async throws -> Bool {
    let asset = AVURLAsset(url: url)
    var items = try await asset.load(.metadata)
    for format in try await asset.load(.availableMetadataFormats) { items += try await asset.loadMetadata(for: format) }
    return items.contains { item in
        guard let identifier = item.identifier?.rawValue.lowercased() else { return false }
        return identifier.contains("location") || identifier.contains("xyz") || identifier.contains("loci")
    }
}
