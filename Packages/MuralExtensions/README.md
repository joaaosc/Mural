# MuralExtensions

Contrato Swift para extensões locais do Mural no macOS 27. A extensão roda em processo separado e usa XPC. O Mural apresenta os comandos e pede consentimento antes de enviar texto; a extensão não apresenta interface própria.

Declare o ponto `MuralCommands` do aplicativo `com.joaocosta.Mural` em um alvo Generic Extension configurado como Enhanced Security Extension. Ative `EX_ENABLE_EXTENSION_POINT_GENERATION` e inclua este pacote no alvo. Exponha um `ConnectionHandler` que aceite uma sessão XPC e retorne um `XPCPeerHandler` para `ExtensionRequest`. Cada resposta deve repetir `runID` e a versão da solicitação.

O host envia `commands` para descobrir comandos. Cada comando declara identificador único, título, símbolo SF e suas zonas e capacidades. Depois do consentimento, uma execução envia `begin`, zero ou mais lotes `append` e `finish`, usando o mesmo identificador de execução. O texto de cada lote soma no máximo 256 KiB em UTF-8 e a execução soma no máximo 16 MiB. `cancel` encerra o estado correspondente. O provedor deve tratar entrada inválida e limpar o estado ao terminar ou cancelar.

Na resposta a `finish`, forneça `note` para criar uma nova nota, `words` para apresentar palavras ponderadas, ou ambos. O host valida até 200 palavras únicas, peso de 1 a 1.000.000, cada palavra com até 256 bytes UTF-8 e nota de até 256 KiB. O conteúdo original permanece no mural. Uma resposta pode incluir `error` com mensagem curta em vez de resultado.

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

O sistema exige aprovação para extensões externas. A instalação, ativação e comunicação de um provedor independente ainda precisam ser verificadas em uma instalação assinada; não há catálogo de parceiros nem instalação de código pelo Mural.
