/// O único lugar que diz se o pacote de gráficos está liberado para CRIAR. Ver, ler o valor sob o ponteiro e copiar o que já existe é
/// sempre livre.
enum NumberKitAccess {
    // shortcut: liberado só nas compilações de teste, até a compra existir (etapa 9).
    #if DEBUG
    static let isUnlocked = true
    #else
    static let isUnlocked = false
    #endif
}
