import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Ações rápidas do contato")
struct ContactActionTests {
    @Test("tel: mantém só o que se disca e escapa o resto")
    func telURLs() {
        #expect(ContactDialing.telURL("+55 (21) 99999-0000")?.absoluteString == "tel:+5521999990000")
        #expect(ContactDialing.telURL("3333-4444 ramal 12")?.absoluteString == "tel:33334444")
        #expect(ContactDialing.telURL("*21#")?.absoluteString == "tel:*21%23")
        #expect(ContactDialing.telURL("ramal 12") == nil)
        #expect(ContactDialing.telURL("   ") == nil)
    }

    @Test("Número hostil nunca vira outro esquema, destino ou parâmetro")
    func hostilPhones() {
        // Texto depois da primeira letra é descartado: o esquema injetado não chega ao endereço.
        #expect(ContactDialing.telURL("123javascript:alert(1)")?.absoluteString == "tel:123")
        #expect(ContactDialing.telURL("1234/../../etc?x=1&y=2")?.absoluteString == "tel:1234", "para na primeira letra")
        #expect(ContactDialing.telURL("/../?=1&=2")?.absoluteString == "tel:12", "só dígitos sobrevivem; / . ? & = ficam de fora")
        #expect(ContactDialing.telURL("\n+5511\r\n99999")?.absoluteString == "tel:+551199999")
        #expect(ContactDialing.telURL(String(repeating: "9", count: 65)) == nil, "passou do teto de 64 caracteres")
        #expect(ContactDialing.telURL(String(repeating: "9", count: 64)) != nil)
    }

    @Test("sms: leva só dígitos e o + do começo")
    func smsURLs() {
        #expect(ContactDialing.smsURL("+55 (21) 99999-0000")?.absoluteString == "sms:+5521999990000")
        #expect(ContactDialing.smsURL("*21#,1;2")?.absoluteString == "sms:2112")
        #expect(ContactDialing.smsURL("#,;") == nil)
        #expect(ContactDialing.smsURL("ramal") == nil)
    }

    @Test("mailto: só aceita nome@domínio simples")
    func mailURLs() {
        #expect(ContactDialing.mailURL(" ana.silva+mural@example.com.br ")?.absoluteString == "mailto:ana.silva+mural@example.com.br")
        #expect(ContactDialing.mailURL("josé@exemplo.com")?.absoluteString.hasPrefix("mailto:jos") == true)
        #expect(ContactDialing.mailURL("  ") == nil)
        #expect(ContactDialing.mailURL("sem-arroba.example.com") == nil)
        #expect(ContactDialing.mailURL("a@b") == nil, "domínio sem ponto")
        #expect(ContactDialing.mailURL("@example.com") == nil)
        #expect(ContactDialing.mailURL("a@@example.com") == nil)
    }

    @Test("E-mail hostil não acrescenta destinatário, assunto, corpo nem espaço")
    func hostileEmails() {
        let hostile = [
            "a@example.com,b@evil.example",
            "a@example.com;b@evil.example",
            "a@example.com?subject=oi&body=x",
            "a@example.com&cc=b@evil.example",
            "a b@example.com",
            "a@exa mple.com",
            "<a@example.com>",
            "\"a\"@example.com",
            "a@example.com\nBcc: b@evil.example",
            "a%40evil.example@example.com",
            "a#b@example.com",
            "a@example.com/../x",
            String(repeating: "a", count: 250) + "@example.com",
        ]
        for address in hostile {
            #expect(ContactDialing.mailURL(address) == nil, "\(address.debugDescription) deveria ser recusado")
        }
    }

    @Test("quickActions: só o que o contato tem, na ordem ligar, mensagem, e-mail")
    func quickActions() {
        let full = ContactSnapshot(
            givenName: "Ana", phones: [LabeledValue(value: "ramal"), LabeledValue(value: "+55 21 99999-0000")],
            emails: [LabeledValue(value: "isso não é e-mail"), LabeledValue(value: "ana@example.com")])
        #expect(full.quickActions.map(\.action) == [.call, .message, .email])
        #expect(full.quickActions.map(\.url.absoluteString) == ["tel:+5521999990000", "sms:+5521999990000", "mailto:ana@example.com"])
        #expect(full.quickActions[0].value == "+55 21 99999-0000", "a dica mostra o valor como o contato o guarda")

        let phoneOnly = ContactSnapshot(givenName: "Bia", phones: [LabeledValue(value: "3333-4444")])
        #expect(phoneOnly.quickActions.map(\.action) == [.call, .message])
        let mailOnly = ContactSnapshot(givenName: "Caio", emails: [LabeledValue(value: "caio@example.com")])
        #expect(mailOnly.quickActions.map(\.action) == [.email])
        #expect(ContactSnapshot(organization: "Marcenaria").quickActions.isEmpty)
        #expect(ContactSnapshot(givenName: "Dani", phones: [LabeledValue(value: "sem número")]).quickActions.isEmpty)
    }

    @Test("O rótulo falado leva o nome da pessoa e o id é estável")
    func labelsAndIdentifiers() {
        #expect(ContactAction.call.spokenTitle(for: "Ana") == "Ligar para Ana")
        #expect(ContactAction.message.spokenTitle(for: "Ana") == "Enviar mensagem para Ana")
        #expect(ContactAction.email.spokenTitle(for: "Ana") == "Escrever para Ana")
        #expect(ContactAction.allCases.map(\.identifier) == ["contact-action-call", "contact-action-message", "contact-action-email"])
    }

    @MainActor
    @Test("O abridor entrega o endereço e devolve o aviso quando o sistema não abre")
    func opener() throws {
        let link = try #require(ContactActionLink.make(.email, value: "ana@example.com"))
        var opened: [URL] = []
        let outcome = ContactActionOpener.open(
            link,
            opener: {
                opened.append($0)
                return true
            })
        #expect(outcome == nil)
        #expect(opened.map(\.absoluteString) == ["mailto:ana@example.com"])
        #expect(ContactActionOpener.open(link, opener: { _ in false }) == "O Mac não conseguiu abrir um app de e-mail.")
    }
}
