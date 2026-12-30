import AppKit
import Testing
import VisionKit

@testable import Mural

@MainActor
struct ImageAnalysisGeometryTests {
    @Test func fitZoomAndRotation() {
        let landscape = CGSize(width: 400, height: 200)
        let square = CGSize(width: 300, height: 300)
        #expect(ImageAnalysisOverlay.contentsRect(image: landscape, bounds: landscape) == CGRect(x: 0, y: 0, width: 1, height: 1))
        for side in [300, 600] {
            let rect = ImageAnalysisOverlay.contentsRect(image: landscape, bounds: CGSize(width: side, height: side))
            #expect(rect == CGRect(x: 0, y: 0.25, width: 1, height: 0.5))
        }
        let rotated = ImageAnalysisOverlay.contentsRect(image: CGSize(width: 200, height: 400), bounds: square)
        #expect(rotated == CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
        #expect(ImageAnalysisOverlay.contentsRect(image: landscape, bounds: .zero) == .zero)
    }
}

@MainActor
struct ImageDetailAnalysisTests {
    @Test func explicitAndUnsupported() async {
        let state = ImageDetailAnalysis()
        #expect(!state.isActive)
        let url = URL(filePath: "/A.png")
        #expect(state.start(url: url, supported: false, isCurrent: { true }) == nil)
        #expect(!state.isActive)
        let cache = ThumbnailCache(loader: { _ in nil })
        await state.start(url: url, supported: true, isCurrent: { true }, cache: cache)?.value
        #expect(!state.isActive && state.message != nil)
    }

    @Test func obsoleteAnalysis() async throws {
        let state = ImageDetailAnalysis()
        let image = try #require(
            CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let cache = ThumbnailCache(
            loader: { _ in image },
            requestObserver: { request in
                #expect(request.maxPixelSize == 2400)
            })
        let gate = StubbornGate()
        var tasks: [Task<Void, Never>] = []
        for (index, name) in ["A", "B", "A"].enumerated() {
            let task = state.start(
                url: URL(filePath: "/\(name).png"), supported: true, isCurrent: { true }, cache: cache,
                analyze: { _ in
                    await withCheckedContinuation { gate.waiters.append($0) }
                    throw CocoaError(.fileReadUnknown)
                })
            tasks.append(try #require(task))
            for _ in 0..<200 where gate.waiters.count <= index { try await Task.sleep(for: .milliseconds(5)) }
            #expect(gate.waiters.count == index + 1)
        }
        #expect(state.escape())
        #expect(!state.escape())
        gate.open()
        for task in tasks { await task.value }
        #expect(state.message == nil && state.result == nil && !state.isActive)
    }

    @Test func createCardClearsIsCreatingWhenContextBecomesStale() async {
        let state = ImageDetailAnalysis()
        let overlay = ImageAnalysisOverlayView()
        var checks = 0
        _ = state.start(
            url: URL(filePath: "/A.png"), supported: true,
            isCurrent: {
                checks += 1
                // Primeira chamada no `start` e segunda no guard síncrono de `createCard`; ao rodar a Task, o contexto já mudou.
                return checks <= 2
            },
            cache: ThumbnailCache(loader: { _ in nil }))
        state.overlay = overlay
        state.create = { _ in .created }
        let task = state.createCard()
        #expect(task != nil)
        await task?.value
        #expect(!state.isCreating)
    }

    @Test func busyImportDoesNotOverwriteWithGenericErrorMessage() async throws {
        let state = ImageDetailAnalysis()
        let image = try #require(
            CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let gate = StubbornGate()
        let started = state.start(
            url: URL(filePath: "/A.png"), supported: true, isCurrent: { true },
            cache: ThumbnailCache(loader: { _ in image }),
            analyze: { _ in
                await withCheckedContinuation { gate.waiters.append($0) }
                throw CancellationError()
            })
        let task = try #require(started)
        for _ in 0..<200 where gate.waiters.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        gate.open()
        await task.value
        #expect(state.isActive && state.message == nil)

        await state.commitSubjectPixels(image) { _ in .busy }
        #expect(state.message == nil)

        await state.commitSubjectPixels(image) { _ in .failed }
        #expect(state.message == String(localized: "Não foi possível adicionar o recorte."))

        await state.commitSubjectPixels(image) { _ in .created }
        #expect(state.message == String(localized: "Recorte adicionado ao mural."))
    }
}
