/// O único lugar que diz se o pacote de gráficos está liberado para CRIAR. Ver, ler o valor sob o ponteiro e copiar o que já existe é
/// sempre livre. As ações do mural conferem ao COMEÇAR, nunca ao gravar: perder a compra no meio não descarta o que já foi feito.
enum NumberKitAccess {
    #if DEBUG
    /// Por tarefa, e não global: um teste fecha a trava só para si, com os outros correndo ao lado.
    @TaskLocal static var isUnlocked = true
    #else
    @MainActor static var isUnlocked: Bool {
        allows(isForSale: StoreProduct.mathPackage.isForSale, ownership: AppPurchases.shared.ownership(of: .mathPackage))
    }
    #endif

    /// A regra de Release. "Ainda não sei" fica fechado e abre sozinho quando a StoreKit responde.
    static func allows(isForSale: Bool, ownership: AppPurchases.Ownership) -> Bool { isForSale && ownership == .owned }
}
