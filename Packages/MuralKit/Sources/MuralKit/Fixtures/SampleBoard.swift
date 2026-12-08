import Foundation

/// Mural inicial, usado na primeira abertura e nos previews.
public enum SampleBoard {
    public static let thingsINeed = ChecklistDocument(
        title: "Things I need",
        intro:
            "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.",
        sections: [
            ChecklistSection(
                title: "Living Room",
                entries: [
                    "Sofa / sectional", "Accent chairs", "Coffee table", "Side tables", "Media console / TV stand",
                    "Area rug", "Floor lamp(s)", "Table lamps", "Shelving units / built-ins", "Wall art / framed prints",
                    "Decorative pillows & throws", "Curtains / blinds", "Plant stands / indoor plants", "Storage baskets",
                ].map { ChecklistEntry(text: $0) }),
            ChecklistSection(
                title: "Dining Room",
                entries: [
                    "Dining table", "Dining chairs / bench seating", "Sideboard / buffet", "Pendant or chandelier lighting",
                    "Table linens (tablecloth, placemats, napkins)", "Centerpiece décor (vase, bowl, candles)", "Rug (if appropriate)",
                ].map { ChecklistEntry(text: $0) }),
            ChecklistSection(
                title: "Kitchen",
                entries: [
                    "Bar stools (for island/peninsula)", "New cabinet hardware (pulls, knobs)", "Pendant lights",
                    "Open shelving or display racks", "Countertop accessories (cutting boards, canisters, spice rack)",
                    "Stylish dishware + glassware", "Cookware upgrades (matching set, quality pots & pans)",
                ].map { ChecklistEntry(text: $0) }),
        ]
    )

    public static func make(now: Date = .now) -> Board {
        let cottage = BoardItem(kind: .folder, title: "The Cottage", createdAt: now, position: BoardPoint(x: 608, y: 80), tag: "CLIENT 001")
        let street = BoardItem(kind: .folder, title: "44th Street", createdAt: now, position: BoardPoint(x: 800, y: 80), tag: "CLIENT 002")
        let acme = BoardItem(kind: .folder, title: "ACME Premises", createdAt: now, position: BoardPoint(x: 992, y: 80), tag: "CLIENT 003")

        var items: [BoardItem] = [
            BoardItem(
                kind: .text, title: "Design Philosophy", createdAt: now, position: BoardPoint(x: 80, y: 80),
                text:
                    "A design philosophy is a set of values that guides choices. Clarity before ornament. Light before furniture. Every object earns its place."
            ),
            BoardItem(
                kind: .text, title: "Alpha", createdAt: now, position: BoardPoint(x: 344, y: 80),
                text: "Site visit on Monday. Measure the north wall. Check the sun path at 16h. Bring the fabric samples and the paint fan."
            ),
            BoardItem(
                kind: .text, title: "Today", createdAt: now, position: BoardPoint(x: 80, y: 344),
                text: "Call the carpenter. Order the pendant lights. Review the floor plan with the client. Reply to the tile supplier."),
            BoardItem(
                kind: .text, title: "Running list of stuff", createdAt: now, position: BoardPoint(x: 344, y: 344),
                text: "Running list of stuff that needs doing: fix the latch, repaint the hallway, replace the door handle, find a rug."),
            BoardItem(
                kind: .checklist, title: thingsINeed.title, createdAt: now, position: BoardPoint(x: 608, y: 344), checklist: thingsINeed),
            cottage, street, acme,
            // Post-its por último, em vagas livres: nenhum cartão cobre outro.
            BoardItem(
                kind: .sticky, title: "The idea is this", createdAt: now, position: BoardPoint(x: 872, y: 344),
                text: "The idea is this: make every room feel like the garden is inside it.", stickyColor: .pink),
            BoardItem(
                kind: .sticky, title: "Don't forget", createdAt: now, position: BoardPoint(x: 1016, y: 344),
                text: "Don't forget: the client prefers warm light, nothing above 3000K.", stickyColor: .orange),
        ]

        // Conteúdo da pasta "The Cottage", para a coleção já ter cartões.
        items += [
            BoardItem(
                kind: .text, title: "The Cottage", createdAt: now, parentID: cottage.id,
                text: "A small house by the water. Keep the timber visible, soften the floors, open the kitchen to the garden."),
            BoardItem(
                kind: .text, title: "Meeting Notes – Andrea and Jasmine", createdAt: now.addingTimeInterval(1), parentID: cottage.id,
                text: "Budget approved. They want a reading nook and a bigger dining table. Deliver the mood board by Friday."),
            BoardItem(
                kind: .text, title: "Thoughts", createdAt: now.addingTimeInterval(2), parentID: cottage.id,
                text: "Terracotta and oak. One strong colour per room. Keep the ceilings white."),
            BoardItem(
                kind: .text, title: "Chairs and their Surroundings", createdAt: now.addingTimeInterval(3), parentID: cottage.id,
                text: "A chair is never alone: it needs a lamp, a table, and something to look at."),
            BoardItem(
                kind: .sticky, title: "Things I still need to decide on", createdAt: now.addingTimeInterval(4), parentID: cottage.id,
                text: "Things I still need to decide on: style of chairs, bathroom tiles, lamps for the living room.", stickyColor: .yellow),
            BoardItem(
                kind: .sticky, title: "This week", createdAt: now.addingTimeInterval(5), parentID: cottage.id,
                text: "This week: finish bathroom detailing, find chairs for the living room.", stickyColor: .blue),
            BoardItem(
                kind: .checklist, title: thingsINeed.title, createdAt: now.addingTimeInterval(6), parentID: cottage.id,
                checklist: thingsINeed),
        ]
        return Board(items: items)
    }

    /// Mural inicial localizado para bibliotecas sem um rascunho anterior.
    public static func makeLocalized(now: Date = .now) -> Board {
        let homeTag = String(localized: "Casa", bundle: #bundle, comment: "Etiqueta de exemplo no mural de boas-vindas.")
        let projectTag = String(localized: "Projeto", bundle: #bundle, comment: "Etiqueta de exemplo no mural de boas-vindas.")
        let ideasTag = String(localized: "Ideias", bundle: #bundle, comment: "Etiqueta de exemplo no mural de boas-vindas.")
        let planningTag = String(localized: "Planejamento", bundle: #bundle, comment: "Etiqueta de exemplo no mural de boas-vindas.")
        let plantsTag = String(localized: "Plantas", bundle: #bundle, comment: "Etiqueta de exemplo no mural de boas-vindas.")
        let routineTag = String(
            localized: "Rotina", bundle: #bundle, comment: "Etiqueta e título de seção de exemplo no mural de boas-vindas.")

        let folder = BoardItem(
            kind: .folder,
            title: String(localized: "Casa e jardim", bundle: #bundle, comment: "Título da pasta de exemplo no mural de boas-vindas."),
            createdAt: now, position: BoardPoint(x: 608, y: 80), tags: [homeTag, projectTag])
        let checklist = ChecklistDocument(
            title: String(localized: "Preparar a varanda", bundle: #bundle, comment: "Título da lista de exemplo no mural de boas-vindas."),
            intro: String(
                localized: "Pequenos passos para deixar a varanda pronta para o dia a dia.", bundle: #bundle,
                comment: "Introdução da lista de exemplo no mural de boas-vindas."),
            sections: [
                ChecklistSection(
                    title: String(
                        localized: "Antes de começar", bundle: #bundle,
                        comment: "Título de seção da lista de exemplo no mural de boas-vindas."),
                    entries: [
                        String(
                            localized: "Medir o espaço livre", bundle: #bundle,
                            comment: "Item de lista de exemplo no mural de boas-vindas."),
                        String(
                            localized: "Observar a luz ao longo do dia", bundle: #bundle,
                            comment: "Item de lista de exemplo no mural de boas-vindas."),
                        String(
                            localized: "Separar vasos e ferramentas", bundle: #bundle,
                            comment: "Item de lista de exemplo no mural de boas-vindas."),
                    ].map { ChecklistEntry(text: $0) })
            ])
        let nestedChecklist = ChecklistDocument(
            title: String(
                localized: "Cuidar das plantas", bundle: #bundle,
                comment: "Título da lista dentro da pasta no mural de boas-vindas."),
            intro: String(
                localized: "Acompanhar as plantas ajuda a manter o jardim saudável.", bundle: #bundle,
                comment: "Introdução da lista dentro da pasta no mural de boas-vindas."),
            sections: [
                ChecklistSection(
                    title: routineTag,
                    entries: [
                        String(
                            localized: "Regar quando a terra estiver seca", bundle: #bundle,
                            comment: "Item de lista dentro da pasta no mural de boas-vindas."),
                        String(
                            localized: "Retirar folhas secas", bundle: #bundle,
                            comment: "Item de lista dentro da pasta no mural de boas-vindas."),
                        String(
                            localized: "Girar os vasos para receber luz por igual", bundle: #bundle,
                            comment: "Item de lista dentro da pasta no mural de boas-vindas."),
                    ].map { ChecklistEntry(text: $0) })
            ])

        return Board(items: [
            BoardItem(
                kind: .text,
                title: String(
                    localized: "Ideias para o jardim", bundle: #bundle,
                    comment: "Título da nota de exemplo no mural de boas-vindas."),
                createdAt: now, position: BoardPoint(x: 80, y: 80),
                text: String(
                    localized: "Reservar espaço para as ervas, aproveitar a luz da manhã e escolher plantas que precisem de pouca água.",
                    bundle: #bundle, comment: "Texto da nota de exemplo no mural de boas-vindas."),
                tags: [homeTag, ideasTag]),
            BoardItem(
                kind: .checklist, title: checklist.title, createdAt: now, position: BoardPoint(x: 344, y: 80),
                checklist: checklist, tags: [planningTag]),
            folder,
            BoardItem(
                kind: .text,
                title: String(
                    localized: "Plantas para a varanda", bundle: #bundle,
                    comment: "Título da nota dentro da pasta no mural de boas-vindas."),
                createdAt: now.addingTimeInterval(1), parentID: folder.id,
                text: String(
                    localized: "Combinar ervas aromáticas com flores que atraiam polinizadores.", bundle: #bundle,
                    comment: "Texto da nota dentro da pasta no mural de boas-vindas."),
                tags: [homeTag, plantsTag]),
            BoardItem(
                kind: .checklist, title: nestedChecklist.title, createdAt: now.addingTimeInterval(2), parentID: folder.id,
                checklist: nestedChecklist, tags: [routineTag]),
        ])
    }
}
