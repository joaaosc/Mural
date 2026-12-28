#if DEBUG
import Foundation
import MuralKit

/// Os nomes que o Buvard usa no iCloud: tipos de registro, zona de cada mural e chaves dos campos.
///
/// Tudo aqui já está gravado nos murais de quem sincroniza. Renomear um nome ou uma chave faz os Macs não se entenderem, então
/// só se acrescenta; os testes fixam os valores atuais.
public enum CloudSchema {
    /// Os tipos de registro de uma zona de mural.
    public enum RecordType: String, CaseIterable, Sendable {
        /// Um por zona: o nome e a versão do formato do mural.
        case mural = "Mural"
        /// Um por cartão, com o nome igual ao `id` do cartão.
        case card = "Card"
        /// Um por texto livre, com o nome igual ao `id` dele.
        case freeText = "FreeText"
        /// Um por arquivo de `Items/`, com o nome igual ao nome do arquivo.
        case mediaFile = "MediaFile"
        /// Uma por ligação entre dois cartões (desde o formato 17), com o nome igual ao `id` dela. Como o texto livre, é gravada e
        /// apagada inteira.
        case connector = "Connector"
        case diagram = "Diagram"
    }

    /// O nome do registro do mural: há um só por zona.
    public static let muralRecordName = "mural"

    /// O começo do nome da zona de cada mural.
    private static let zonePrefix = "mural-"

    /// O nome da zona do mural no iCloud: uma zona por mural, para compartilhar um mural sem expor os outros.
    public static func zoneName(for id: BoardID) -> String {
        zonePrefix + id.rawValue.uuidString
    }

    /// O mural de uma zona, ou `nil` se o nome não é de zona de mural. Só vale o nome que `zoneName(for:)` produz: um nome com o
    /// mesmo UUID em outra caixa não volta para a mesma zona, então não é aceito.
    public static func boardID(fromZoneName name: String) -> BoardID? {
        guard name.hasPrefix(zonePrefix) else { return nil }
        let suffix = String(name.dropFirst(zonePrefix.count))
        guard let uuid = UUID(uuidString: suffix), uuid.uuidString == suffix else { return nil }
        return BoardID(rawValue: uuid)
    }

    /// As chaves dos campos dos registros; o valor de texto é o nome do campo no iCloud.
    public enum Key: String, CaseIterable, Sendable {
        // Cartão (o texto livre também usa `createdAt`, `x`, `y`, `width`, `height` e `text`).
        case kind, title, createdAt, parentID, x, y, layer, folderX, folderY, fileName, text, caption
        case stickyColor, colorTag, tag, checklist, imageMetadata, link, reminder, music, contact, attachments
        case width, height
        // Cartão, texto livre, ligação e mural.
        case formatVersion
        // Mural.
        case name
        // Arquivo de mídia.
        case file, cardID
        // Cartão, desde o formato 16: as etiquetas com nome (lista em JSON).
        case tags
        // Ligação (desde o formato 17; ela também usa `createdAt` e `formatVersion`): os ids dos dois cartões, em texto; a ponta da
        // seta (`BoardConnector.Head`, pelo nome); e a cor da linha (`#RRGGBBAA`), que fica de fora quando é a padrão.
        case fromID, toID, head, color
        // Cartão, desde o formato 18: a referência a arquivo, em JSON de `FileReferenceInfo` já sem as partes locais (marcador,
        // caminho e "não encontrado"). O cartão de áudio não tem chave própria: o arquivo vai num registro `MediaFile`, como o vídeo.
        case fileReference
        // Cartão, desde o formato 18: o cartão de app, em JSON de `AppLinkSnapshot` já sem o "não encontrado" do evento.
        case appLink
        // Cartão, desde o formato 24: a tabela e o gráfico, em JSON de `TableSnapshot` já sem o marcador e o caminho do arquivo de origem.
        case table
        // Cartão, desde o formato 25: as funções e os controles, em JSON de `PlotSnapshot`.
        case plot
        // Cartão de PDF, desde o formato 19: os destaques de texto, em JSON de `[PDFHighlight]`. Fica de fora quando não há nenhum.
        case highlights
        // Diagrama, desde o formato 20: o `BoardDiagram` inteiro, em JSON (ele também usa `formatVersion`).
        case diagram
        // Cartão: o título foi dado pela pessoa (`1`). Fica de fora quando é automático. Não sobe o formato: um app que não conhece a
        // chave não a lê nem a apaga ao regravar o cartão (`CloudRecord.makeCKRecord` só apaga as chaves que conhece).
        case titleSetByUser
        // Texto livre, desde o formato 21: o alinhamento das linhas (`BoardFreeText.Alignment`, pelo nome). Fica de fora no centro.
        case alignment
    }
}
#endif
