import Foundation
import MuralKit
import Observation
import SwiftUI
import Testing

@testable import Mural

/// A forma recém-desenhada nas alças, sem interface: o que a caixa de ferramentas guarda, quando ela vira traço e o que avisa.
@Suite("Forma nas alças")
@MainActor
struct InkPendingShapeTests {
    /// A caixa de ferramentas com preferências só deste teste e o que ela avisou à sessão.
    @MainActor
    private final class Harness {
        let ink: InkToolbox
        let defaults: UserDefaults
        let name: String
        var begun: [UUID] = []
        var committed: [InkStroke] = []
        var discarded: [UUID] = []

        init() throws {
            name = "MuralInkPendingTests-\(UUID().uuidString)"
            defaults = try #require(UserDefaults(suiteName: name))
            ink = InkToolbox(defaults: defaults)
            ink.onBeginShape = { [unowned self] in begun.append($0) }
            ink.onCommitShape = { [unowned self] in committed.append($0) }
            ink.onDiscardShape = { [unowned self] in discarded.append($0) }
        }

        isolated deinit {
            defaults.removePersistentDomain(forName: name)
        }
    }

    /// Conta os avisos de `hasPendingShape` a quem o observa. O `onChange` do Observation roda antes da mudança, no Main Actor, e
    /// aqui se arma de novo na hora para não perder o seguinte.
    @MainActor
    private final class PendingObserver {
        private(set) var changes = 0
        private let ink: InkToolbox

        init(_ ink: InkToolbox) {
            self.ink = ink
            watch()
        }

        private func watch() {
            withObservationTracking {
                _ = ink.hasPendingShape
            } onChange: { [self] in
                MainActor.assumeIsolated {
                    changes += 1
                    watch()
                }
            }
        }
    }

    private static func rectangle(_ x: Double = 0) -> InkShapes.Draft {
        InkShapes.Draft(.rectangle, from: BoardPoint(x: x, y: 0), to: BoardPoint(x: x + 120, y: 80))
    }

    @Test("Concluir grava uma vez só, com a cor, a espessura e o estilo de quando a forma foi solta")
    func commitsOnceWithTheStyleAtRelease() throws {
        let harness = try Harness()
        let ink = harness.ink
        ink.select(.marker)
        ink.choose(InkColor(red: 0xE5, green: 0x39, blue: 0x35))
        ink.setWidthLevel(.thick)
        ink.select(.rectangle)
        ink.beginPendingShape(Self.rectangle())
        let pending = try #require(ink.pendingShape)
        #expect(ink.hasPendingShape)
        #expect(harness.begun == [pending.id])

        // Mudar a cor e a espessura depois vale para a próxima forma.
        ink.choose(.black)
        ink.setWidthLevel(.fine)
        ink.commitPendingShape()
        ink.commitPendingShape()
        #expect(harness.committed.count == 1, "concluída uma vez só")
        let stroke = try #require(harness.committed.first)
        #expect(stroke.id == pending.id)
        #expect(stroke.color == InkColor(red: 0xE5, green: 0x39, blue: 0x35))
        #expect(stroke.width == InkWidthLevel.thick.width(for: .marker))
        #expect(stroke.tool == .marker)
        #expect(stroke.points.count > 4, "o retângulo inteiro, com os alfinetes das quinas")
        #expect(ink.pendingShape == nil && !ink.hasPendingShape)
        #expect(ink.mode == .shape(.rectangle), "concluir não desliga a forma escolhida")
    }

    @Test("⌫ apaga a forma sem gravar nada e avisa a sessão para tirar a entrada dela")
    func discardDropsTheShape() throws {
        let harness = try Harness()
        harness.ink.select(.ellipse)
        harness.ink.beginPendingShape(InkShapes.Draft(.ellipse, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 90, y: 60)))
        let id = try #require(harness.ink.pendingShape?.id)
        harness.ink.discardPendingShape()
        #expect(harness.committed.isEmpty)
        #expect(harness.discarded == [id])
        #expect(!harness.ink.hasPendingShape)
        harness.ink.commitPendingShape()
        #expect(harness.committed.isEmpty, "depois de apagada não há o que concluir")
    }

    @Test("Uma forma nova conclui a anterior")
    func secondShapeCommitsTheFirst() throws {
        let harness = try Harness()
        harness.ink.select(.rectangle)
        harness.ink.beginPendingShape(Self.rectangle())
        let first = try #require(harness.ink.pendingShape?.id)
        harness.ink.beginPendingShape(Self.rectangle(400))
        #expect(harness.committed.map(\.id) == [first])
        #expect(harness.ink.pendingShape?.id != first)
        #expect(harness.begun.count == 2)
    }

    @Test(
        "Escolher outra ferramenta, o apagador, ligar cartões ou desligar concluem a forma",
        arguments: ["lápis", "forma", "apagador", "ligar", "desligar"])
    func switchingToolsCommits(action: String) throws {
        let harness = try Harness()
        let ink = harness.ink
        ink.select(.arrow)
        ink.beginPendingShape(InkShapes.Draft(.arrow, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 200, y: 0)))
        switch action {
        case "lápis": ink.select(.pen)
        case "forma": ink.select(.arrow)
        case "apagador": ink.selectEraser()
        case "ligar": ink.selectConnect()
        default: ink.deactivate()
        }
        #expect(harness.committed.count == 1, "\(action) conclui a forma")
        #expect(!ink.hasPendingShape)
    }

    @Test("Ajustar só vale para a mesma forma: um arrasto que sobrou não mexe na próxima")
    func updateNeedsTheSameShape() throws {
        let harness = try Harness()
        harness.ink.select(.rectangle)
        harness.ink.beginPendingShape(Self.rectangle())
        let id = try #require(harness.ink.pendingShape?.id)
        let moved = Self.rectangle().moving(.end, to: BoardPoint(x: 300, y: 200), constrained: false)
        harness.ink.updatePendingShape(UUID(), to: moved)
        #expect(harness.ink.pendingShape?.draft == Self.rectangle())
        harness.ink.updatePendingShape(id, to: moved)
        #expect(harness.ink.pendingShape?.draft == moved)
    }

    @Test("Só o começo e o fim da forma avisam quem observa haver forma; mover as alças, não")
    func hasPendingShapeChangesOnlyAtTheEnds() throws {
        let harness = try Harness()
        let ink = harness.ink
        ink.select(.curve)
        let observer = PendingObserver(ink)
        let draft = InkShapes.Draft(.curve, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 300, y: 0))
        ink.beginPendingShape(draft)
        #expect(observer.changes == 1, "o começo avisa")
        let id = try #require(ink.pendingShape?.id)
        for step in 1...5 {
            let height = Double(step) * -10
            ink.updatePendingShape(id, to: draft.moving(.firstThrough, to: BoardPoint(x: 100, y: height), constrained: false))
        }
        #expect(observer.changes == 1, "mover as alças não avisa")
        #expect(ink.pendingShape?.draft.point(of: .firstThrough) == BoardPoint(x: 100, y: -50), "mas a forma muda")
        ink.commitPendingShape()
        #expect(observer.changes == 2, "o fim avisa")
    }

    @Test("O alcance da pegada de uma alça é o mesmo na tela em qualquer zoom")
    func handleReachFollowsZoom() {
        #expect(InkInputLayer.handleRadius(zoom: 1) == 12)
        #expect(InkInputLayer.handleRadius(zoom: 2) == 6)
        #expect(InkInputLayer.handleRadius(zoom: 0.5) == 24)
        // Na tela, sempre 12 pt.
        for zoom: CGFloat in [0.1, 0.25, 1, 3, 8] {
            #expect(abs(InkInputLayer.handleRadius(zoom: zoom) * zoom - InkInputLayer.handleReach) < 1e-9)
        }
    }

    @Test("O aviso no mural e a instrução do painel dizem como ajustar e concluir a forma nas alças; na curva, Return continua")
    func pendingTexts() {
        #expect(
            InkWording.statusHint(for: .shape(.rectangle), showsHowTo: false, pending: InkWording.pendingShapeHint)
                == "Retângulo · desliga ao soltar · ⇧ mantém · Arraste as alças · Return conclui · ⌫ apaga")
        #expect(
            InkWording.statusHint(for: .shape(.curve), showsHowTo: false, pending: InkWording.pendingCurveHint)
                == "Curva · Arraste as alças · Return continua · Esc conclui · ⌫ apaga")
        #expect(InkWording.instruction(for: .shape(.curve), pendingShape: true) == InkWording.pendingCurveInstruction)
        #expect(InkWording.instruction(for: .shape(.rectangle), pendingShape: true) == InkWording.pendingShapeInstruction)
        // No teto de trechos Return conclui, e o texto diz isso.
        #expect(
            InkWording.instruction(for: .shape(.curve), pendingShape: true, canContinueCurve: false)
                == InkWording.pendingShapeInstruction)
        #expect(InkWording.instruction(for: .shape(.curve), pendingShape: false).hasPrefix(InkShapes.Kind.curve.hint))
        #expect(InkWording.instruction(for: .draw(.pen), pendingShape: true) == InkWording.instruction(for: .draw(.pen)))
    }

    // MARK: Curva continuada (Return)

    private static func straightCurve(length: Double = 300) -> InkShapes.Draft {
        InkShapes.Draft(.curve, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: length, y: 0))
    }

    @Test("Continuar a curva é a mesma forma: mesmo id e estilo, sem entrada nova no desfazer nem aviso a quem observa haver forma")
    func continuingTheCurveKeepsTheSameShape() throws {
        let harness = try Harness()
        let ink = harness.ink
        ink.select(.curve)
        let observer = PendingObserver(ink)
        ink.beginPendingShape(Self.straightCurve())
        let pending = try #require(ink.pendingShape)
        #expect(ink.continuePendingCurve(minimumLength: 40, visible: nil))
        let continued = try #require(ink.pendingShape)
        #expect(continued.id == pending.id)
        #expect(continued.color == pending.color && continued.width == pending.width && continued.tool == pending.tool)
        #expect(continued.draft.pieceCount == 2)
        #expect(observer.changes == 1, "só o começo avisou")
        #expect(harness.begun == [pending.id], "a sessão não registra outra entrada")
        #expect(harness.committed.isEmpty, "continuar não conclui")

        // Esc conclui (o `RootView` chama esta conclusão): a curva inteira num traço só.
        ink.commitPendingShape()
        #expect(harness.committed.map(\.id) == [pending.id])
        let stroke = try #require(harness.committed.first)
        #expect(stroke.points.first == BoardPoint(x: 0, y: 0))
        #expect(stroke.points.last == BoardPoint(x: 600, y: 0), "com o trecho novo, do tamanho da corda de antes")
        #expect(observer.changes == 2, "o fim avisa")
    }

    @Test("Só a curva continua: o retângulo não muda, e a curva para no teto de trechos")
    func onlyTheCurveContinuesUpToTheCeiling() throws {
        let harness = try Harness()
        let ink = harness.ink
        ink.select(.rectangle)
        ink.beginPendingShape(Self.rectangle())
        let rectangle = try #require(ink.pendingShape)
        #expect(!ink.continuePendingCurve(minimumLength: 40, visible: nil))
        #expect(ink.pendingShape == rectangle, "nada muda: quem chamou conclui")

        ink.select(.curve)
        ink.beginPendingShape(Self.straightCurve(length: 100))
        var continuations = 0
        for _ in 0..<(2 * InkShapes.maximumCurvePieces) where ink.continuePendingCurve(minimumLength: 40, visible: nil) {
            continuations += 1
        }
        #expect(continuations == InkShapes.maximumCurvePieces - 1)
        #expect(ink.pendingShape?.draft.pieceCount == InkShapes.maximumCurvePieces)
        #expect(ink.hasPendingShape, "no teto a curva continua nas alças, para Return concluí-la")
    }

    @Test("Um arrasto de alça que começou antes de Return não desfaz o trecho novo")
    func staleDragDoesNotUndoTheContinuation() throws {
        let harness = try Harness()
        let ink = harness.ink
        ink.select(.curve)
        let origin = Self.straightCurve()
        ink.beginPendingShape(origin)
        let id = try #require(ink.pendingShape?.id)
        #expect(ink.continuePendingCurve(minimumLength: 40, visible: nil))
        // O arrasto parte da forma de antes de Return: os movimentos que sobraram, e a volta do arrasto cancelado, não valem.
        ink.updatePendingShape(id, to: origin.moving(.firstThrough, to: BoardPoint(x: 100, y: -60), constrained: false))
        ink.updatePendingShape(id, to: origin)
        #expect(ink.pendingShape?.draft.pieceCount == 2)
        // Um arrasto novo, a partir da curva continuada, vale.
        let continued = try #require(ink.pendingShape?.draft)
        let bent = continued.moving(.through(piece: 1, second: false), to: BoardPoint(x: 400, y: 50), constrained: false)
        ink.updatePendingShape(id, to: bent)
        #expect(ink.pendingShape?.draft == bent)
    }

    @Test("A ponta nova nasce na parte do mural à vista e longe o bastante para as alças darem para pegar")
    func continuationStaysInTheVisibleArea() throws {
        let harness = try Harness()
        let ink = harness.ink
        ink.select(.curve)
        ink.beginPendingShape(Self.straightCurve())
        let visible = BoardRect(x: -50, y: -200, width: 450, height: 400)
        #expect(ink.continuePendingCurve(minimumLength: 72, visible: visible))
        #expect(ink.pendingShape?.draft.point(of: .end) == BoardPoint(x: 400, y: 0), "encurta até a borda da vista")
    }

    @Test("Uma forma que ficou pequena demais nas alças não vira traço: é apagada")
    func degenerateShapeIsDiscarded() throws {
        let harness = try Harness()
        harness.ink.select(.line)
        let draft = InkShapes.Draft(.line, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 100, y: 0))
        harness.ink.beginPendingShape(draft)
        let id = try #require(harness.ink.pendingShape?.id)
        // A ponta levada até a outra: uma linha de comprimento zero.
        harness.ink.updatePendingShape(id, to: draft.moving(.end, to: BoardPoint(x: 0.5, y: 0), constrained: false))
        harness.ink.commitPendingShape()
        #expect(harness.committed.isEmpty)
        #expect(harness.discarded == [id])
    }

    // MARK: A ferramenta volta ao ponteiro

    private static func draft() -> InkShapes.Draft {
        InkShapes.Draft(.rectangle, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 100, y: 80), constrained: false)
    }

    @Test("Fim de um gesto sem Shift desliga a ferramenta; com Shift ela continua")
    func gestureEndTurnsToolOffUnlessShift() throws {
        let harness = try Harness()
        harness.ink.select(.pen)
        harness.ink.finishGesture(keepingTool: true)
        #expect(harness.ink.tool == .pen)
        harness.ink.finishGesture(keepingTool: false)
        #expect(!harness.ink.isActive)
    }

    @Test("Forma nas alças só desliga a ferramenta ao ser concluída, e não se foi solta com Shift")
    func pendingShapeTurnsToolOffOnlyWhenConcluded() throws {
        let harness = try Harness()
        harness.ink.select(.rectangle)
        harness.ink.beginPendingShape(Self.draft())
        #expect(harness.ink.shape == .rectangle, "solta, a forma fica nas alças e a ferramenta continua")
        harness.ink.concludePendingShape()
        #expect(!harness.ink.isActive && harness.committed.count == 1)

        harness.ink.select(.rectangle)
        harness.ink.beginPendingShape(Self.draft(), keepsTool: true)
        harness.ink.concludePendingShape()
        #expect(harness.ink.shape == .rectangle && harness.committed.count == 2)
    }

    @Test("Trocar de ferramenta com forma nas alças conclui a forma sem desligar nada nem contar ativação")
    func switchingToolDoesNotTurnOff() throws {
        let harness = try Harness()
        harness.ink.select(.rectangle)
        harness.ink.beginPendingShape(Self.draft())
        harness.ink.select(.pen)
        #expect(harness.ink.tool == .pen && harness.committed.count == 1)
    }

    @Test("Concluir sem forma nas alças não desliga a ferramenta")
    func concludeWithoutShapeKeepsTool() throws {
        let harness = try Harness()
        harness.ink.select(.pen)
        harness.ink.concludePendingShape()
        #expect(harness.ink.tool == .pen)
    }
}
