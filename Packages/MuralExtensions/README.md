# MuralExtensions

Contrato Swift para extensões locais do Mural no macOS 27. A extensão roda em processo separado e usa XPC. O Mural apresenta os comandos e pede consentimento antes de enviar texto; a extensão não apresenta interface própria.

Declare o ponto `MuralCommands` do aplicativo `com.joaocosta.Mural` em um alvo Generic Extension configurado como Enhanced Security Extension. Ative `EX_ENABLE_EXTENSION_POINT_GENERATION` e inclua este pacote no alvo. Exponha um `ConnectionHandler` que aceite uma sessão XPC e retorne um `XPCPeerHandler` para `ExtensionRequest`. Cada resposta deve repetir `runID` e a versão da solicitação.

O host envia `commands` para descobrir comandos, só quando a pessoa abre a janela de Extensões ou escolhe a extensão nela (abrir o app não abre o processo de extensões de terceiros); os comandos ficam guardados para os menus até a próxima atualização. Cada comando declara identificador único, título, símbolo SF e suas zonas e capacidades.

O host valida cada lista de comandos (`ExtensionValidation.commands`): no máximo 32 comandos, identificador não vazio, único e com até 128 bytes; título com até 256 bytes, numa linha só, sem caracteres de controle nem de formato (como U+202E); símbolo só com `a`–`z`, `0`–`9` e `.`, de 1 a 64 caracteres (símbolo que não existe no macOS aparece como `puzzlepiece.extension`); zonas e capacidades não vazias e sem repetição. Depois do consentimento, uma execução envia `begin`, zero ou mais lotes `append` e `finish`, usando o mesmo identificador de execução. O texto de cada lote soma no máximo 256 KiB em UTF-8 e a execução soma no máximo 16 MiB. `cancel` encerra o estado correspondente. O provedor deve tratar entrada inválida e limpar o estado ao terminar ou cancelar.

Na resposta a `finish`, forneça `note` para criar uma nova nota, `words` para apresentar palavras ponderadas, ou ambos. O host valida até 200 palavras únicas, peso de 1 a 1.000.000, cada palavra com até 256 bytes UTF-8, sem caracteres de controle nem de formato, e nota de até 256 KiB. O host ordena as palavras por peso e limita o tamanho do desenho, então a ordem enviada não importa. O conteúdo original permanece no mural. Uma resposta pode incluir `error` com mensagem curta (até 1 KiB, numa linha, com as mesmas regras do título) em vez de resultado; mensagem fora disso faz a resposta inteira ser recusada.

Cada pedido tem prazo de 30 s e a abertura do processo, de 15 s; se o processo da extensão cair, o pedido em curso falha na hora. Ao cancelar uma execução, o host envia `cancel` quando ainda consegue falar com a extensão; de todo modo, a sessão é encerrada e o estado dela deve ser descartado.

Um handler devolve o mesmo identificador em cada resposta:

```swift
func handleIncomingRequest(_ request: ExtensionRequest) -> (any Encodable)? {
    guard request.version == 1 else {
        return ExtensionResponse(runID: request.runID, error: "Versão incompatível")
    }
    // Encaminhe begin, append e finish ao estado isolado desta sessão.
    return ExtensionResponse(runID: request.runID)
}
```

## Exemplo

`Examples/TextStats/` é um projeto Xcode separado (não faz parte do app Mural) com um app mínimo, "TextStats", e uma extensão de segurança reforçada, "Estatísticas do Texto". A extensão se liga ao ponto `MuralCommands`, oferece um comando (`textstats`, zona `menu`, capacidades `selection` e `board`) e devolve uma nota com o número de textos, palavras e caracteres. O código de `TextStatsExtension/TextStatsExtension.swift` é a referência para começar uma extensão.

O projeto vem com assinatura local ("Sign to Run Locally", sem time). Para distribuir, troque pelo seu time e pelos seus identificadores.

Para ativar:
1. Compile o projeto (esquema `TextStats`) e abra o `TextStats.app` uma vez: é isso que registra a extensão no Mac. Quem distribui pela App Store faz o mesmo quando a pessoa instala o app.
2. Abra o Mural › Extensões › Gerenciar Extensões….
3. Em "Extensões instaladas", ative "Estatísticas do Texto". Até essa aprovação, o Mural só sabe que há uma extensão aguardando e não a mostra nos menus.
4. Escolha a extensão em "Executar" e o comando "Estatísticas do Texto"; o Mural pede o consentimento antes de enviar o texto.

O sistema exige aprovação para extensões externas. A instalação, ativação e comunicação de um provedor independente ainda precisam ser verificadas em uma instalação assinada; não há catálogo de parceiros nem instalação de código pelo Mural.
