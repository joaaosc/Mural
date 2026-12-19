import Foundation
import Testing

@testable import Mural

@MainActor
struct SupportStorefrontTests {
    private let profile = URL(filePath: "/")

    @Test("Sem endereço confirmado nem a loja americana apresenta o apoio")
    func noProfile() async {
        let support = SupportStorefront(profile: nil)
        await support.refresh { "USA" }
        #expect(!support.isAvailable)
        #expect(await support.destination { "USA" } == nil)
    }

    @Test("Só o código de três letras dos EUA habilita o apoio", arguments: ["BRA", "US", "usa", "CAN", "", nil])
    func blocked(country: String?) async {
        let support = SupportStorefront(profile: profile)
        await support.refresh { "USA" }
        #expect(support.isAvailable)
        #expect(await support.destination { "USA" } == profile)
        await support.refresh { country }
        #expect(!support.isAvailable)
        #expect(await support.destination { "USA" } == nil)
    }

    @Test("A conta pode mudar antes do clique", arguments: ["BRA", nil])
    func changedBeforeClick(country: String?) async {
        let support = SupportStorefront(profile: profile)
        await support.refresh { "USA" }
        #expect(await support.destination { country } == nil)
        #expect(!support.isAvailable)
    }

    @Test("Uma consulta atrasada não restaura o botão nem abre o navegador")
    func staleResults() async {
        let support = SupportStorefront(profile: profile)
        await support.refresh {
            await support.refresh { "BRA" }
            return "USA"
        }
        #expect(!support.isAvailable)
        await support.refresh { "USA" }
        let url = await support.destination {
            support.hide()
            return "USA"
        }
        #expect(url == nil)
    }

    @Test("O destino confirmado é avulso e não recebe parâmetros da conta")
    func confirmedProfile() async throws {
        let support = SupportStorefront()
        await support.refresh { "USA" }
        let destination = await support.destination { "USA" }
        #expect(try #require(destination).absoluteString == "https://ko-fi.com/joaaosc")
    }

    @Test("Um clique não passa para outra conta americana nem para outra abertura dos Ajustes", arguments: [true, false])
    func changedDuringClick(reopen: Bool) async {
        let support = SupportStorefront(profile: profile)
        await support.refresh { "USA" }
        let stale = await support.destination {
            if reopen { support.hide() }
            await support.refresh { "USA" }
            return "USA"
        }
        #expect(stale == nil)
        #expect(await support.destination { "USA" } == profile)
    }

    @Test("Cancelamento durante a leitura não autoriza a exibição nem o clique")
    func cancellation() async {
        let support = SupportStorefront(profile: profile)
        let refresh = Task {
            await support.refresh {
                withUnsafeCurrentTask { $0?.cancel() }
                return "USA"
            }
        }
        await refresh.value
        #expect(!support.isAvailable)
        await support.refresh { "USA" }
        let click = Task {
            await support.destination {
                withUnsafeCurrentTask { $0?.cancel() }
                return "USA"
            }
        }
        #expect(await click.value == nil)
    }
}
