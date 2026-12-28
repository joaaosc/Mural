/// O único lugar que diz se o pacote de gráficos está liberado para CRIAR. Ver, ler o valor sob o ponteiro e copiar o que já existe é
/// sempre livre. As ações do mural conferem ao COMEÇAR, nunca ao gravar: perder a compra no meio não descarta o que já foi feito.
enum NumberKitAccess {
    // shortcut: liberado só nas compilações de teste, até a compra existir (etapa 9).
    #if DEBUG
    /// Por tarefa, e não global: um teste fecha a trava só para si, com os outros correndo ao lado.
    @TaskLocal static var isUnlocked = true
    #else
    static let isUnlocked = false
    #endif
}
