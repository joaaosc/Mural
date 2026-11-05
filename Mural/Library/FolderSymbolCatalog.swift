import AppKit
import MuralKit
import SwiftUI

/// Os símbolos que a folha de pasta oferece, em grupos com nome em português. A lista é curta de propósito (a grade cabe numa
/// folha pequena); cada nome foi conferido como SF Symbol existente.
enum FolderSymbolCatalog {
    struct Symbol: Identifiable {
        let name: String
        /// O nome falado pelo VoiceOver e usado como dica ao passar o mouse.
        let title: String
        var id: String { name }
    }

    struct Group: Identifiable {
        let title: String
        let symbols: [Symbol]
        var id: String { title }
    }

    static let groups: [Group] = [
        Group(
            title: "Geral",
            symbols: [
                Symbol(name: "folder.fill", title: "Pasta"), Symbol(name: "star.fill", title: "Estrela"),
                Symbol(name: "heart.fill", title: "Coração"), Symbol(name: "bookmark.fill", title: "Marcador"),
                Symbol(name: "flag.fill", title: "Bandeira"), Symbol(name: "tag.fill", title: "Etiqueta"),
                Symbol(name: "pin.fill", title: "Alfinete"), Symbol(name: "bolt.fill", title: "Raio"),
            ]),
        Group(
            title: "Trabalho e estudo",
            symbols: [
                Symbol(name: "briefcase.fill", title: "Maleta"), Symbol(name: "doc.text.fill", title: "Documento"),
                Symbol(name: "book.fill", title: "Livro"), Symbol(name: "graduationcap.fill", title: "Formatura"),
                Symbol(name: "pencil", title: "Lápis"), Symbol(name: "paperclip", title: "Clipe"),
                Symbol(name: "calendar", title: "Calendário"), Symbol(name: "tray.full.fill", title: "Caixa de entrada"),
            ]),
        Group(
            title: "Casa e vida",
            symbols: [
                Symbol(name: "house.fill", title: "Casa"), Symbol(name: "cart.fill", title: "Carrinho"),
                Symbol(name: "gift.fill", title: "Presente"), Symbol(name: "fork.knife", title: "Refeição"),
                Symbol(name: "leaf.fill", title: "Folha"), Symbol(name: "pawprint.fill", title: "Pata"),
                Symbol(name: "car.fill", title: "Carro"), Symbol(name: "airplane", title: "Avião"),
            ]),
        Group(
            title: "Criação e lazer",
            symbols: [
                Symbol(name: "paintbrush.fill", title: "Pincel"), Symbol(name: "camera.fill", title: "Câmera"),
                Symbol(name: "photo.fill", title: "Foto"), Symbol(name: "music.note", title: "Música"),
                Symbol(name: "film.fill", title: "Filme"), Symbol(name: "theatermasks.fill", title: "Teatro"),
                Symbol(name: "gamecontroller.fill", title: "Jogo"), Symbol(name: "lightbulb.fill", title: "Ideia"),
            ]),
        Group(
            title: "Tecnologia",
            symbols: [
                Symbol(name: "laptopcomputer", title: "Computador"), Symbol(name: "hammer.fill", title: "Martelo"),
                Symbol(name: "wrench.and.screwdriver.fill", title: "Ferramentas"), Symbol(name: "globe", title: "Mundo"),
                Symbol(name: "cloud.fill", title: "Nuvem"), Symbol(name: "sparkles", title: "Brilho"),
                Symbol(name: "gearshape.fill", title: "Engrenagem"), Symbol(name: "lock.fill", title: "Cadeado"),
            ]),
    ]

    /// O nome em português de um símbolo da lista; fora dela (arquivo editado à mão) cai no próprio nome.
    static func title(of name: String) -> String {
        groups.lazy.flatMap(\.symbols).first { $0.name == name }?.title ?? name
    }
}

extension Optional where Wrapped == TagColor {
    /// A cor da pasta na tela: a escolhida ou, em "Automática", a cor de destaque que a pessoa definiu nos Ajustes do Mac. Não
    /// usa `Color.accentColor` porque o app tem um `AccentColor` próprio no catálogo, que não acompanha os Ajustes;
    /// `controlAccentColor` é dinâmica e repinta quando a pessoa muda a cor de destaque.
    var folderColor: Color { self?.color ?? Color(nsColor: .controlAccentColor) }
}

/// O nome a desenhar: o próprio símbolo ou, se ele não existe no sistema (passou na validação de caracteres, mas o arquivo foi
/// editado à mão), `folder.fill`, para não aparecer um espaço vazio.
func folderSymbolName(_ name: String) -> String {
    NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? "folder.fill" : name
}

extension View {
    /// Não há garantia documentada de que uma `Color` feita de `controlAccentColor` repinta sozinha quando a pessoa muda a cor
    /// de destaque nos Ajustes; ao receber o aviso do sistema, a view é refeita (barata: ícone pequeno).
    func repaintsOnAccentChange() -> some View { modifier(AccentRepaint()) }
}

private struct AccentRepaint: ViewModifier {
    @State private var token = 0

    func body(content: Content) -> some View {
        content
            .id(token)
            .onReceive(NotificationCenter.default.publisher(for: NSColor.systemColorsDidChangeNotification)) { _ in
                token += 1
            }
    }
}

extension BoardFolder {
    /// Cor e ícone em palavras, para o rótulo de acessibilidade da pasta (e para o teste de interface ler o estado); `nil` na
    /// pasta comum e automática.
    var appearanceDescription: String? {
        var parts: [String] = []
        if let color { parts.append("cor \(color.displayName)") }
        switch icon {
        case .symbol(let name): parts.append("ícone \(FolderSymbolCatalog.title(of: name))")
        case .emoji(let text): parts.append("ícone \(text)")
        case nil: break
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
