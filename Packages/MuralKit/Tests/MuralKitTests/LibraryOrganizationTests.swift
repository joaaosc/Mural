import Foundation
import Testing

@testable import MuralKit

@Suite("Organização da biblioteca: favoritos e pastas")
struct LibraryOrganizationTests {
    private let a = BoardID()
    private let b = BoardID()
    private let c = BoardID()

    @Test("Ida e volta pelo JSON")
    func roundTrip() throws {
        var organization = LibraryOrganization.empty.settingFavorite(a, true)
        let (withFolder, folder) = organization.addingFolder(named: "Viagens", color: .blue)
        organization = withFolder.moving(b, to: folder.id).settingSection("folders", collapsed: true)
        let data = try JSONEncoder().encode(organization)
        #expect(try JSONDecoder().decode(LibraryOrganization.self, from: data) == organization)
    }

    @Test("Favoritar e desfavoritar não repete")
    func favorites() {
        let once = LibraryOrganization.empty.settingFavorite(a, true).settingFavorite(a, true)
        #expect(once.favorites == [a])
        #expect(once.isFavorite(a))
        let none = once.settingFavorite(a, false).settingFavorite(a, false)
        #expect(none.favorites.isEmpty)
    }

    @Test("Mover para outra pasta tira da anterior; nil deixa sem pasta")
    func moving() {
        let (first, one) = LibraryOrganization.empty.addingFolder(named: "Um", color: .red)
        let (both, two) = first.addingFolder(named: "Dois", color: .green)
        let inOne = both.moving(a, to: one.id)
        #expect(inOne.folderID(of: a) == one.id)
        let inTwo = inOne.moving(a, to: two.id)
        #expect(inTwo.folderID(of: a) == two.id)
        #expect(inTwo.folder(withID: one.id)?.boardIDs == [])
        #expect(inTwo.moving(a, to: nil).folderID(of: a) == nil)
        #expect(inTwo.moving(a, to: UUID()).folderID(of: a) == nil, "pasta inexistente não duplica nem perde")
    }

    @Test("Apagar a pasta devolve os murais a sem pasta e mantém favoritos")
    func deletingFolder() {
        let (made, folder) = LibraryOrganization.empty.settingFavorite(a, true).addingFolder(named: "X", color: .gray)
        let result = made.moving(a, to: folder.id).deletingFolder(folder.id)
        #expect(result.folders.isEmpty)
        #expect(result.folderID(of: a) == nil)
        #expect(result.favorites == [a])
    }

    @Test("Apagar a pasta também limpa o recolhimento da seção dela")
    func deletingFolderClearsItsCollapsedSection() {
        let (made, folder) = LibraryOrganization.empty.addingFolder(named: "X", color: .gray)
        let (withOther, other) = made.addingFolder(named: "Y", color: .blue)
        let collapsed =
            withOther
            .settingSection(LibraryOrganization.sectionID(forFolder: folder.id), collapsed: true)
            .settingSection(LibraryOrganization.sectionID(forFolder: other.id), collapsed: true)
            .settingSection("favorites", collapsed: true)
        let result = collapsed.deletingFolder(folder.id)
        #expect(!result.collapsedSections.contains(LibraryOrganization.sectionID(forFolder: folder.id)))
        #expect(result.isCollapsed(LibraryOrganization.sectionID(forFolder: other.id)))
        #expect(result.isCollapsed("favorites"))
    }

    @Test("Nome da pasta: apara espaços e vazio vira o padrão; renomear e recolorir")
    func folderNames() {
        let (made, folder) = LibraryOrganization.empty.addingFolder(named: "  Casa  ", color: .orange)
        #expect(folder.name == "Casa")
        #expect(made.renamingFolder(folder.id, to: "   ").folder(withID: folder.id)?.name == "Pasta sem nome")
        #expect(made.renamingFolder(folder.id, to: "Obra").folder(withID: folder.id)?.name == "Obra")
        #expect(made.recoloringFolder(folder.id, to: .purple).folder(withID: folder.id)?.color == .purple)
        #expect(made.renamingFolder(UUID(), to: "Z") == made)
    }

    @Test("Poda remove ids mortos e mantém pastas, inclusive vazias")
    func pruning() {
        let (made, folder) = LibraryOrganization.empty.addingFolder(named: "P", color: .red)
        let full = made.moving(a, to: folder.id).moving(b, to: folder.id).settingFavorite(b, true).settingFavorite(c, true)
        let pruned = full.pruned(keeping: [a])
        #expect(pruned.favorites.isEmpty)
        #expect(pruned.folder(withID: folder.id)?.boardIDs == [a])
        let empty = full.pruned(keeping: [])
        #expect(empty.folders.count == 1)
        #expect(empty.folders[0].boardIDs.isEmpty)
    }

    @Test("Seções recolhidas sem repetição")
    func sections() {
        let collapsed = LibraryOrganization.empty.settingSection("favorites", collapsed: true)
            .settingSection("favorites", collapsed: true)
        #expect(collapsed.collapsedSections == ["favorites"])
        #expect(collapsed.isCollapsed("favorites"))
        #expect(collapsed.settingSection("favorites", collapsed: false).collapsedSections.isEmpty)
    }
}
