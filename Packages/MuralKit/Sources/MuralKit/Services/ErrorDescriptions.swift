import Foundation

// Mensagens para erros do domínio, no idioma do app; detalhes técnicos ficam só no log privado de ErrorMessage.
// Em todas, «mural» é o quadro de cartões do app e «Buvard» é o nome do app.

extension BoardSessionError: PortugueseLocalizedError {
    public var errorDescription: String? {
        switch self {
        case .flushInProgress:
            String(
                localized: "O mural está sendo salvo. Tente de novo em instantes.", bundle: #bundle,
                comment: "Erro: o mural está em gravação.")
        case .generationMismatch:
            String(
                localized: "O mural mudou enquanto a alteração era aplicada. Tente de novo.", bundle: #bundle,
                comment: "Erro: o mural mudou durante uma alteração.")
        case .retired:
            String(
                localized: "Este mural foi fechado nesta janela e não aceita mais alterações.", bundle: #bundle,
                comment: "Erro: a sessão do mural já foi encerrada.")
        }
    }
}

extension BoardRepositoryError: PortugueseLocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidBoardID:
            String(
                localized: "O identificador do mural é inválido.", bundle: #bundle,
                comment: "Erro: o identificador interno do mural não vale.")
        case .boardNotFound:
            String(localized: "O mural não foi encontrado.", bundle: #bundle, comment: "Erro: o mural não existe no disco.")
        case .corruptedManifest:
            String(
                localized: "As informações do mural estão ilegíveis.", bundle: #bundle,
                comment: "Erro: o arquivo de informações do mural está danificado.")
        case .corruptedBoard:
            String(
                localized: "O conteúdo do mural está ilegível.", bundle: #bundle,
                comment: "Erro: o arquivo de conteúdo do mural está danificado.")
        case .futureManifestSchema(let version):
            String(
                localized: "Este mural foi salvo por uma versão mais nova do Buvard (formato \(version)).", bundle: #bundle,
                comment: "Erro: o mural vem de uma versão mais nova do app. O valor é o número do formato do arquivo.")
        case .futureBoardFormat(let version):
            String(
                localized: "Este mural foi salvo por uma versão mais nova do Buvard (formato \(version)). Nada foi alterado.",
                bundle: #bundle,
                comment: "Erro: o mural vem de uma versão mais nova do app. O valor é o número do formato do arquivo.")
        case .futureWorkspaceSchema(let version):
            String(
                localized: "O estado visual deste mural vem de uma versão mais nova do Buvard (formato \(version)).", bundle: #bundle,
                comment: "Erro: a posição e o zoom guardados vêm de uma versão mais nova do app. O valor é o número do formato do arquivo.")
        case .staleRevision:
            String(
                localized: "Uma versão mais nova deste mural já foi salva; a alteração antiga foi descartada.", bundle: #bundle,
                comment: "Erro: uma gravação atrasada foi recusada.")
        case .conflictingRevision:
            String(
                localized: "Duas versões diferentes do mural tentaram ser salvas ao mesmo tempo; nada foi sobrescrito.", bundle: #bundle,
                comment: "Erro: duas gravações colidiram.")
        case .identityMismatch:
            String(
                localized: "Os arquivos encontrados pertencem a outro mural.", bundle: #bundle,
                comment: "Erro: os arquivos lidos são de outro mural.")
        case .injectedFailure:
            String(localized: "Ocorreu uma falha simulada.", bundle: #bundle, comment: "Erro de teste, provocado de propósito.")
        case .missingAsset(let name):
            String(
                localized: "Um arquivo de mídia do mural está faltando (\(name)).", bundle: #bundle,
                comment: "Erro: falta uma foto, vídeo ou áudio de um cartão. O valor é o nome do arquivo.")
        case .fileSystem(let error):
            ErrorMessage.message(for: error)
        case .io(let detail):
            ErrorMessage.fixedMessage(
                String(
                    localized: "Não foi possível ler ou gravar os arquivos do mural.", bundle: #bundle,
                    comment: "Erro de leitura ou gravação dos arquivos de um mural."), logging: detail)
        }
    }
}

extension BoardLibraryError: PortugueseLocalizedError {
    public var errorDescription: String? {
        switch self {
        case .welcomeDraftTransitionInProgress:
            String(
                localized: "O rascunho está sendo atualizado. Tente novamente em instantes.", bundle: #bundle,
                comment: "Erro ao tentar salvar ou descartar um rascunho durante outra alteração.")
        case .futureSchema(let version):
            String(
                localized: "A biblioteca foi salva por uma versão mais nova do Buvard (formato \(version)).", bundle: #bundle,
                comment: "Erro: a lista de murais vem de uma versão mais nova do app. O valor é o número do formato do arquivo.")
        case .unavailableRoute:
            String(
                localized: "Este mural não está mais disponível. Ele pode ter sido renomeado, promovido ou apagado.", bundle: #bundle,
                comment:
                    "Erro: o mural que se tentou abrir não existe mais. «Promovido» é um rascunho que virou mural salvo.")
        case .invalidPackage(let url):
            String(
                localized: "O mural “\(url.deletingPathExtension().lastPathComponent)” está incompleto ou danificado.", bundle: #bundle,
                comment: "Erro: o pacote de um mural não pode ser lido. O valor é o nome do mural.")
        case .corruptedLibraryState:
            String(
                localized: "O estado da biblioteca de murais está ilegível.", bundle: #bundle,
                comment: "Erro: o arquivo da biblioteca de murais está danificado.")
        case .migrationRequiredButUnavailable:
            String(
                localized: "Não foi possível migrar o mural antigo.", bundle: #bundle,
                comment: "Erro: um mural de formato antigo não pôde ser convertido.")
        case .injectedFailure:
            String(localized: "Ocorreu uma falha simulada.", bundle: #bundle, comment: "Erro de teste, provocado de propósito.")
        case .portable(let error):
            error.errorDescription
        case .invalidName(let issue):
            issue.message
        case .videoLocationNotRemoved(let name):
            String(
                localized:
                    "Não foi possível tirar a localização do vídeo “\(name)”. Marque “Incluir a localização” para salvar mesmo assim.",
                bundle: #bundle,
                comment:
                    "Erro ao salvar uma cópia: a localização do vídeo não saiu. O valor é o nome do vídeo. «Incluir a localização» é o nome de uma opção na tela de salvar; use o mesmo texto dela."
            )
        case .imageMetadataNotRemoved(let name):
            String(
                localized: "Não foi possível tirar os dados da câmera ou a localização da imagem “\(name)”.", bundle: #bundle,
                comment: "Erro ao salvar uma cópia: os dados de câmera e localização da imagem não saíram. O valor é o nome da imagem.")
        case .fileSystem(let error):
            ErrorMessage.message(for: error)
        case .io(let detail):
            ErrorMessage.fixedMessage(
                String(
                    localized: "Não foi possível ler ou gravar a biblioteca de murais.", bundle: #bundle,
                    comment: "Erro de leitura ou gravação da lista de murais."), logging: detail)
        }
    }
}

extension BoardPortablePackageError: PortugueseLocalizedError {
    public var errorDescription: String? {
        switch self {
        case .packageNotDirectory:
            String(
                localized: "O arquivo escolhido não é um pacote de mural.", bundle: #bundle,
                comment: "Erro ao importar: o arquivo escolhido não é um mural.")
        case .unexpectedEntry(let name):
            String(
                localized: "O pacote está incompleto ou contém um item inesperado (\(name)).", bundle: #bundle,
                comment: "Erro ao importar: falta um item ou sobra um item que não pertence ao mural. O valor é o nome do item.")
        case .symlink:
            String(
                localized: "O pacote contém um atalho (link simbólico), o que não é permitido.", bundle: #bundle,
                comment: "Erro ao importar: o pacote tem um atalho de arquivo, que o app recusa por segurança.")
        case .nestedDirectory:
            String(
                localized: "O pacote contém pastas dentro de Items, o que não é permitido.", bundle: #bundle,
                comment: "Erro ao importar: «Items» é o nome de uma pasta interna do pacote e não se traduz.")
        case .fileTooLarge(let url, let limit):
            String(
                localized: "O arquivo \(url.lastPathComponent) é grande demais (limite de \(ErrorDetail.bytes(limit))).", bundle: #bundle,
                comment:
                    "Erro ao importar: arquivo acima do tamanho aceito. Os valores são o nome do arquivo e o limite, com a unidade (por exemplo, 50 MB)."
            )
        case .packageTooLarge(let limit):
            String(
                localized: "O pacote é grande demais (limite de \(ErrorDetail.bytes(limit))).", bundle: #bundle,
                comment:
                    "Erro ao importar: o mural inteiro passa do tamanho aceito. O valor é o limite, com a unidade (por exemplo, 500 MB).")
        case .invalidManifest:
            String(
                localized: "As informações do pacote estão ilegíveis.", bundle: #bundle,
                comment: "Erro ao importar: o arquivo de informações do pacote está danificado.")
        case .futureManifestSchema(let version), .futureBoardSchema(let version),
            .futureWorkspaceSchema(let version):
            String(
                localized: "O pacote foi criado por uma versão mais nova do Buvard (formato \(version)).", bundle: #bundle,
                comment: "Erro ao importar: o pacote vem de uma versão mais nova do app. O valor é o número do formato do arquivo.")
        case .invalidBoard:
            String(
                localized: "O conteúdo do pacote está ilegível.", bundle: #bundle,
                comment: "Erro ao importar: o conteúdo do mural está danificado.")
        case .tooManyItems(let limit):
            String(
                localized: "O pacote tem cartões demais (limite de \(String(limit))).", bundle: #bundle,
                comment: "Erro ao importar: mais cartões que o aceito. O valor é o máximo de cartões.")
        case .tooManyFreeTexts(let limit):
            String(
                localized: "O pacote tem textos soltos demais (limite de \(String(limit))).", bundle: #bundle,
                comment: "Erro ao importar: mais textos soltos (fora de cartões) que o aceito. O valor é o máximo.")
        case .textTooLarge:
            String(
                localized: "O pacote tem um cartão com texto grande demais.", bundle: #bundle,
                comment: "Erro ao importar: um cartão tem texto acima do tamanho aceito.")
        case .duplicateItemID:
            String(
                localized: "O pacote tem cartões repetidos.", bundle: #bundle,
                comment: "Erro ao importar: dois cartões com o mesmo identificador.")
        case .invalidItemParent:
            String(
                localized: "O pacote tem um cartão dentro de uma pasta que não existe.", bundle: #bundle,
                comment: "Erro ao importar: um cartão aponta para uma pasta que não está no mural.")
        case .invalidItemPosition:
            String(
                localized: "O pacote tem um cartão com posição inválida.", bundle: #bundle,
                comment: "Erro ao importar: a posição de um cartão está fora do que o app aceita.")
        case .invalidFileName:
            String(
                localized: "O pacote tem um nome de arquivo inválido.", bundle: #bundle,
                comment: "Erro ao importar: o nome de um arquivo do pacote não é aceito.")
        case .invalidReminder:
            String(
                localized: "O pacote tem um cartão de lembrete inválido.", bundle: #bundle,
                comment: "Erro ao importar: um cartão de lembrete está danificado.")
        case .invalidMusic:
            String(
                localized: "O pacote tem um cartão de música inválido.", bundle: #bundle,
                comment: "Erro ao importar: um cartão de música está danificado.")
        case .invalidContact:
            String(
                localized: "O pacote tem um cartão de contato inválido.", bundle: #bundle,
                comment: "Erro ao importar: um cartão de contato está danificado.")
        case .invalidFileReference:
            String(
                localized: "O pacote tem um cartão de referência a arquivo inválido.", bundle: #bundle,
                comment: "Erro ao importar: um cartão que aponta para um arquivo do Mac está danificado.")
        case .invalidAppLink:
            String(
                localized: "O pacote tem um cartão de app inválido.", bundle: #bundle,
                comment: "Erro ao importar: um cartão que abre um app da Apple está danificado.")
        case .invalidTable:
            String(
                localized: "O pacote tem um cartão de tabela inválido.", bundle: #bundle,
                comment: "Erro ao importar: um cartão de tabela está danificado.")
        case .invalidPlot:
            String(
                localized: "O pacote tem um cartão de função inválido.", bundle: #bundle,
                comment: "Erro ao importar: um cartão de gráfico de função está danificado.")
        case .missingAsset(let name):
            String(
                localized: "Falta um arquivo de mídia no pacote (\(name)).", bundle: #bundle,
                comment: "Erro ao importar: falta uma foto, vídeo ou áudio. O valor é o nome do arquivo.")
        case .duplicateAsset(let name):
            String(
                localized: "Dois cartões do pacote usam o mesmo arquivo (\(name)).", bundle: #bundle,
                comment: "Erro ao importar: dois cartões apontam para o mesmo arquivo. O valor é o nome do arquivo.")
        case .unreferencedAsset(let name):
            String(
                localized: "O pacote tem um arquivo que nenhum cartão usa (\(name)).", bundle: #bundle,
                comment: "Erro ao importar: sobrou um arquivo sem cartão. O valor é o nome do arquivo.")
        case .assetKindMismatch:
            String(
                localized: "O tipo de um arquivo do pacote não combina com o cartão.", bundle: #bundle,
                comment: "Erro ao importar: por exemplo, uma foto num cartão de vídeo.")
        case .notDescendant:
            String(
                localized: "O caminho escolhido está fora da área permitida.", bundle: #bundle,
                comment: "Erro ao importar: o arquivo está fora da pasta que o app pode ler.")
        case .destinationExists:
            String(localized: "Já existe um item nesse destino.", bundle: #bundle, comment: "Erro ao gravar: o destino já está ocupado.")
        case .io(let detail):
            ErrorMessage.fixedMessage(
                String(
                    localized: "Não foi possível ler ou gravar o pacote.", bundle: #bundle,
                    comment: "Erro de leitura ou gravação de um pacote de mural."), logging: detail)
        }
    }
}

enum ErrorDetail {
    static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .file)
    }
}

extension TableImportError: PortugueseLocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unreadable:
            String(
                localized: "Não foi possível ler a tabela deste arquivo. Ele pode estar danificado ou não ser uma planilha.",
                bundle: #bundle, comment: "Erro ao abrir uma planilha ou CSV.")
        case .tooLarge:
            String(
                localized: "Este arquivo é grande demais para virar uma tabela no mural.", bundle: #bundle,
                comment: "Erro ao abrir uma planilha ou CSV.")
        case .empty:
            String(
                localized: "Não há nenhuma célula preenchida para mostrar.", bundle: #bundle,
                comment: "Erro ao abrir uma planilha ou CSV: a planilha escolhida está vazia.")
        case .allHidden:
            String(
                localized: "Todos os dados desta planilha estão em linhas ou colunas ocultas e não foram importados.",
                bundle: #bundle,
                comment: "Erro ao abrir um .xlsx cujas células preenchidas estão todas ocultas.")
        case .protectedOrLegacy:
            String(
                localized:
                    "O arquivo tem senha ou está no formato antigo do Excel (.xls). Abra-o no Excel, tire a senha e salve como .xlsx.",
                bundle: #bundle, comment: "Erro ao abrir uma planilha. Excel é o app da Microsoft.")
        case .numbersDocument:
            String(
                localized: "O Buvard não lê documentos do Numbers. No Numbers, use Arquivo › Exportar Para › Excel ou CSV.",
                bundle: #bundle,
                comment: "Erro ao abrir uma planilha. Numbers é o app da Apple: use os nomes de menu dele no seu idioma.")
        }
    }
}
